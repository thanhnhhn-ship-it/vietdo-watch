import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import express from 'express';
import sharp from 'sharp';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
try {
  process.loadEnvFile?.(path.join(__dirname, '.env'));
} catch (err) {
  if (err?.code !== 'ENOENT') throw err;
}

const app = express();
app.use(express.json({ limit: '20kb' }));

const SOLUTION_ID = 'gmp_git_agentskills_v1';
const TRAVEL_MODES = new Set(['DRIVE', 'WALK', 'BICYCLE', 'TRANSIT', 'TWO_WHEELER']);
const PLACE_ID_RE = /^[A-Za-z0-9_-]{1,256}$/;

function resolveMapsKey(req) {
  const headerKey = typeof req.headers['x-user-maps-key'] === 'string' ? req.headers['x-user-maps-key'].trim() : '';
  if (headerKey) return headerKey;
  return (process.env.GOOGLE_MAPS_API_KEY || '').trim();
}

function toLatLng(c) {
  const latitude = Number(c?.latitude ?? c?.lat);
  const longitude = Number(c?.longitude ?? c?.lng);
  if (!Number.isFinite(latitude) || Math.abs(latitude) > 90) return null;
  if (!Number.isFinite(longitude) || Math.abs(longitude) > 180) return null;
  return { latitude, longitude };
}

async function forwardGoogleMaps(req, res, { url, fieldMask, body }) {
  const apiKey = resolveMapsKey(req);
  if (!apiKey) {
    return res.status(400).json({ error: 'Chưa cấu hình Google Maps API Key. Vào Cài đặt để nhập khóa API.' });
  }
  try {
    const resp = await fetch(url, {
      method: body ? 'POST' : 'GET',
      headers: {
        'X-Goog-Api-Key': apiKey,
        'X-Goog-Maps-Solution-ID': SOLUTION_ID,
        ...(body ? { 'Content-Type': 'application/json' } : {}),
        ...(fieldMask ? { 'X-Goog-FieldMask': fieldMask } : {}),
      },
      ...(body ? { body: JSON.stringify(body) } : {}),
    });
    const data = await resp.json().catch(() => ({}));
    if (!resp.ok) {
      return res.status(resp.status).json({
        error: data?.error?.message || `Google Maps API trả về lỗi HTTP ${resp.status}.`,
      });
    }
    return res.status(200).json(data);
  } catch {
    return res.status(502).json({ error: 'Không thể kết nối máy chủ Google Maps API.' });
  }
}

app.get('/api/health', (_req, res) => {
  res.json({ ok: true, hasServerMapsKey: Boolean(process.env.GOOGLE_MAPS_API_KEY) });
});

app.post('/api/places/autocomplete', (req, res) => {
  const input = typeof req.body?.input === 'string' ? req.body.input.trim() : '';
  if (input.length < 2 || input.length > 200) {
    return res.status(400).json({ error: 'Từ khóa tìm kiếm cần từ 2 đến 200 ký tự.' });
  }
  const sessionToken = typeof req.body?.sessionToken === 'string' && req.body.sessionToken.length <= 128
    ? req.body.sessionToken
    : undefined;
  const center = toLatLng(req.body?.center);
  const languageCode = req.body?.languageCode === 'en' ? 'en' : 'vi';

  return forwardGoogleMaps(req, res, {
    url: 'https://places.googleapis.com/v1/places:autocomplete',
    fieldMask: 'suggestions.placePrediction.placeId,suggestions.placePrediction.text.text,suggestions.placePrediction.structuredFormat,suggestions.placePrediction.distanceMeters',
    body: {
      input,
      languageCode,
      includedRegionCodes: ['vn'],
      ...(sessionToken ? { sessionToken } : {}),
      ...(center ? {
        origin: center,
        locationBias: { circle: { center, radius: 25000 } },
      } : {}),
    },
  });
});

app.get('/api/places/:placeId', (req, res) => {
  const placeId = String(req.params.placeId || '').replace(/^places\//, '');
  if (!PLACE_ID_RE.test(placeId)) {
    return res.status(400).json({ error: 'Place ID không hợp lệ.' });
  }
  const u = new URL(`https://places.googleapis.com/v1/places/${encodeURIComponent(placeId)}`);
  u.searchParams.set('languageCode', req.query.languageCode === 'en' ? 'en' : 'vi');
  if (typeof req.query.sessionToken === 'string' && req.query.sessionToken.length <= 128) {
    u.searchParams.set('sessionToken', req.query.sessionToken);
  }
  return forwardGoogleMaps(req, res, {
    url: u.toString(),
    fieldMask: 'id,displayName,formattedAddress,location,primaryTypeDisplayName',
  });
});

app.post('/api/places/search', (req, res) => {
  const textQuery = typeof req.body?.query === 'string' ? req.body.query.trim() : '';
  if (!textQuery || textQuery.length > 200) {
    return res.status(400).json({ error: 'Vui lòng nhập từ khóa tìm kiếm hợp lệ.' });
  }
  const center = toLatLng(req.body?.center);
  const languageCode = req.body?.languageCode === 'en' ? 'en' : 'vi';
  const radius = Math.min(Math.max(Number(req.body?.radiusMeters) || 20000, 500), 50000);

  return forwardGoogleMaps(req, res, {
    url: 'https://places.googleapis.com/v1/places:searchText',
    fieldMask: 'places.id,places.displayName,places.formattedAddress,places.location,places.primaryTypeDisplayName',
    body: {
      textQuery,
      languageCode,
      maxResultCount: 12,
      ...(center ? { locationBias: { circle: { center, radius } } } : {}),
    },
  });
});

app.post('/api/places/nearby', (req, res) => {
  const center = toLatLng(req.body?.center);
  const includedTypes = Array.isArray(req.body?.includedTypes)
    ? req.body.includedTypes.filter((t) => typeof t === 'string' && t.length <= 64).slice(0, 5)
    : [];
  if (!center || includedTypes.length === 0) {
    return res.status(400).json({ error: 'Cần tọa độ trung tâm và danh mục tiện ích hợp lệ.' });
  }
  const radius = Math.min(Math.max(Number(req.body?.radiusMeters) || 5000, 500), 50000);
  const languageCode = req.body?.languageCode === 'en' ? 'en' : 'vi';

  return forwardGoogleMaps(req, res, {
    url: 'https://places.googleapis.com/v1/places:searchNearby',
    fieldMask: 'places.id,places.displayName,places.formattedAddress,places.location,places.primaryTypeDisplayName',
    body: {
      includedTypes,
      maxResultCount: 12,
      rankPreference: 'DISTANCE',
      languageCode,
      locationRestriction: { circle: { center, radius } },
    },
  });
});

app.post('/api/routes', (req, res) => {
  const origin = toLatLng(req.body?.origin);
  const destination = toLatLng(req.body?.destination);
  const travelMode = typeof req.body?.travelMode === 'string' ? req.body.travelMode.toUpperCase() : 'TWO_WHEELER';
  if (!origin || !destination || !TRAVEL_MODES.has(travelMode)) {
    return res.status(400).json({ error: 'Điểm xuất phát, điểm đến hoặc phương tiện không hợp lệ.' });
  }

  const languageCode = req.body?.languageCode === 'en-US' ? 'en-US' : 'vi-VN';
  const units = req.body?.units === 'IMPERIAL' ? 'IMPERIAL' : 'METRIC';

  const body = {
    origin: { location: { latLng: origin } },
    destination: { location: { latLng: destination } },
    travelMode,
    computeAlternativeRoutes: false,
    languageCode,
    units,
  };

  if (travelMode === 'DRIVE' || travelMode === 'TWO_WHEELER') {
    body.routingPreference = req.body?.trafficAware !== false ? 'TRAFFIC_AWARE' : 'TRAFFIC_UNAWARE';
    body.routeModifiers = {
      avoidTolls: Boolean(req.body?.avoidTolls),
      avoidHighways: Boolean(req.body?.avoidHighways),
      avoidFerries: Boolean(req.body?.avoidFerries),
    };
  }

  return forwardGoogleMaps(req, res, {
    url: 'https://routes.googleapis.com/directions/v2:computeRoutes',
    fieldMask: 'routes.duration,routes.distanceMeters,routes.polyline.encodedPolyline,routes.legs.steps.navigationInstruction,routes.legs.steps.distanceMeters,routes.legs.steps.staticDuration,routes.legs.steps.startLocation',
    body,
  });
});

// Định tuyến miễn phí 2 tầng cho đủ 4 phương tiện (Xe máy, Ô tô, Xe đạp, Đi bộ): Valhalla Việt Nam + OSRM dự phòng xuyên Việt
app.post('/api/valhalla-route', async (req, res) => {
  const origin = toLatLng(req.body?.origin);
  const destination = toLatLng(req.body?.destination);
  if (!origin || !destination) {
    return res.status(400).json({ error: 'Thiếu tọa độ định tuyến.' });
  }

  const costing = ['motor_scooter', 'auto', 'bicycle', 'pedestrian'].includes(req.body?.costing)
    ? req.body.costing
    : 'motor_scooter';
  const avoidHighways = Boolean(req.body?.avoidHighways);
  const avoidTolls = Boolean(req.body?.avoidTolls);
  const avoidFerries = Boolean(req.body?.avoidFerries);
  const language = req.body?.language === 'en-US' ? 'en-US' : 'vi-VN';
  const units = req.body?.units === 'miles' ? 'miles' : 'kilometers';

  let baseUrl = 'https://valhalla1.openstreetmap.de';
  if (typeof req.body?.valhallaBaseUrl === 'string' && req.body.valhallaBaseUrl.startsWith('https://')) {
    try {
      const parsed = new URL(req.body.valhallaBaseUrl);
      baseUrl = parsed.origin + parsed.pathname.replace(/\/$/, '');
    } catch {
      baseUrl = 'https://valhalla1.openstreetmap.de';
    }
  }

  const costingOptions = {};
  if (costing === 'motor_scooter') {
    costingOptions.motor_scooter = {
      top_speed: 50,
      use_primary: avoidHighways ? 0.35 : 0.65,
      use_hills: 0.5,
      use_tolls: avoidTolls ? 0.0 : 0.5,
      use_ferry: avoidFerries ? 0.0 : 0.5,
      shortest: false,
    };
  } else if (costing === 'auto') {
    costingOptions.auto = {
      use_highways: avoidHighways ? 0.0 : 0.85,
      use_tolls: avoidTolls ? 0.0 : 0.5,
      use_ferry: avoidFerries ? 0.0 : 0.5,
      alley_factor: 5.0,
    };
  } else if (costing === 'bicycle') {
    costingOptions.bicycle = {
      bicycle_type: 'Hybrid',
      cycling_speed: 17,
      use_roads: 0.32,
      use_hills: 0.25,
      avoid_bad_surfaces: 0.65,
      use_ferry: avoidFerries ? 0.0 : 0.5,
    };
  } else {
    costingOptions.pedestrian = {
      walking_speed: 4.8,
      use_ferry: avoidFerries ? 0.0 : 0.5,
    };
  }

  try {
    const resp = await fetch(`${baseUrl}/route`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        locations: [
          { lat: origin.latitude, lon: origin.longitude },
          { lat: destination.latitude, lon: destination.longitude },
        ],
        costing,
        costing_options: costingOptions,
        directions_options: { units, language },
      }),
    });
    const data = await resp.json().catch(() => ({}));
    if (resp.ok && data?.trip?.legs?.[0]?.shape) {
      return res.status(200).json({ engine: 'valhalla', ...data });
    }
  } catch {
    // Fall through to OSRM
  }

  // Dự phòng tự động sang OSRM (hỗ trợ cả tuyến xuyên Việt > 500km hoàn toàn miễn phí)
  try {
    const profile = costing === 'pedestrian' ? 'foot' : costing === 'bicycle' ? 'bike' : 'driving';
    const osrmUrl = `https://router.project-osrm.org/route/v1/${profile}/${origin.longitude},${origin.latitude};${destination.longitude},${destination.latitude}?overview=full&geometries=polyline&steps=true`;
    const osrmResp = await fetch(osrmUrl, {
      headers: { 'User-Agent': 'VietDoGNav/7.0 (Vietnam Smart Map)' },
    });
    const osrmData = await osrmResp.json().catch(() => ({}));
    const r0 = osrmData?.routes?.[0];
    if (osrmResp.ok && r0?.geometry) {
      return res.status(200).json({
        engine: 'osrm',
        route: r0,
      });
    }
    return res.status(502).json({ error: 'Không tính được tuyến đường lúc này.' });
  } catch {
    return res.status(502).json({ error: 'Không thể kết nối máy chủ định tuyến.' });
  }
});

function describeWeatherVi(code, rainMm, visibilityMeters) {
  let label = 'Trời quang đãng';
  let advisory = 'Đường khô ráo, tầm nhìn tốt';
  let severity = 'good';

  if (code >= 95) {
    label = 'Giông bão';
    advisory = 'Có giông sét & gió lớn — hạn chế di chuyển xe máy, trú nơi an toàn';
    severity = 'danger';
  } else if (code >= 80 || rainMm >= 2.0) {
    label = 'Mưa rào';
    advisory = 'Mặt đường trơn trượt, có thể ngập cục bộ — giảm tốc độ';
    severity = 'warn';
  } else if (code >= 51 || rainMm > 0) {
    label = 'Mưa nhẹ / Phùn';
    advisory = 'Mặt đường ẩm ướt — giữ khoảng cách phanh an toàn';
    severity = 'warn';
  } else if (code === 45 || code === 48 || visibilityMeters < 2000) {
    label = 'Sương mù';
    advisory = 'Tầm nhìn hạn chế — bật đèn chiếu gần khi lái xe';
    severity = 'warn';
  } else if (code >= 1 && code <= 3) {
    label = 'Có mây';
    advisory = 'Thời tiết thuận lợi cho di chuyển';
    severity = 'good';
  }
  return { label, advisory, severity };
}

// Động cơ ảnh vệ tinh thực tế mới nhất 2026 (Copernicus Sentinel-2 L2A — tải trực tiếp từng mảnh COG, sắc nét Unsharp Mask WebP 512px + pre-warm theo GPS)
const SAT_CACHE_TTL_MS = 6 * 60 * 60 * 1000;
const SENTINEL_TILE_CACHE_MAX = 450;
const sentinelItemByCell = new Map();
const sentinelItemInFlight = new Map();
const sentinelTileLru = new Map();
const sentinelTileInFlight = new Map();

function putSentinelTileCache(key, entry) {
  if (sentinelTileLru.has(key)) sentinelTileLru.delete(key);
  sentinelTileLru.set(key, entry);
  if (sentinelTileLru.size > SENTINEL_TILE_CACHE_MAX) {
    const oldestKey = sentinelTileLru.keys().next().value;
    if (oldestKey !== undefined) sentinelTileLru.delete(oldestKey);
  }
}

function tileCenterToLatLng(z, x, y) {
  const n = Math.pow(2, z);
  const lng = ((x + 0.5) / n) * 360 - 180;
  const latRad = Math.atan(Math.sinh(Math.PI * (1 - (2 * (y + 0.5)) / n)));
  const lat = (latRad * 180) / Math.PI;
  return { lat, lng };
}

function latLngToTile(lat, lng, z) {
  const rad = (lat * Math.PI) / 180;
  const n = Math.pow(2, z);
  const x = Math.floor(((lng + 180) / 360) * n);
  const y = Math.floor(((1 - Math.log(Math.tan(rad) + 1 / Math.cos(rad)) / Math.PI) / 2) * n);
  return { x, y };
}

async function resolveSentinelItemForLatLng(lat, lng, forceRefresh = false) {
  const cellKey = `${(Math.round(lat * 4) / 4).toFixed(2)},${(Math.round(lng * 4) / 4).toFixed(2)}`;
  const cached = sentinelItemByCell.get(cellKey);
  if (!forceRefresh && cached && Date.now() - cached.fetchedAt < SAT_CACHE_TTL_MS) {
    return cached;
  }
  if (!forceRefresh && sentinelItemInFlight.has(cellKey)) {
    return sentinelItemInFlight.get(cellKey);
  }

  const job = (async () => {
    for (const maxCloud of [15, 35]) {
      try {
        const resp = await fetch('https://planetarycomputer.microsoft.com/api/stac/v1/search', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'User-Agent': 'VietDoGNav/3.1' },
          body: JSON.stringify({
            collections: ['sentinel-2-l2a'],
            intersects: { type: 'Point', coordinates: [lng, lat] },
            query: { 'eo:cloud_cover': { lt: maxCloud } },
            sortby: [{ field: 'properties.datetime', direction: 'desc' }],
            limit: 1,
          }),
          signal: AbortSignal.timeout(5500),
        });
        const data = await resp.json().catch(() => ({}));
        const feat = data?.features?.[0];
        if (feat?.id && feat?.properties?.datetime) {
          const entry = {
            fetchedAt: Date.now(),
            itemId: String(feat.id),
            captureDate: String(feat.properties.datetime).slice(0, 10),
            cloudPct: Math.round(Number(feat.properties['eo:cloud_cover'] ?? 0) * 10) / 10,
          };
          if (forceRefresh && cached && cached.itemId !== entry.itemId) {
            sentinelTileLru.clear();
          }
          sentinelItemByCell.set(cellKey, entry);
          return entry;
        }
      } catch {
        // Thử ngưỡng mây cao hơn hoặc giữ cache cũ
      }
    }
    return cached || null;
  })().finally(() => {
    sentinelItemInFlight.delete(cellKey);
  });

  sentinelItemInFlight.set(cellKey, job);
  return job;
}

async function fetchAndSharpenSentinelTile(z, x, y) {
  const { lat, lng } = tileCenterToLatLng(z, x, y);
  const item = await resolveSentinelItemForLatLng(lat, lng, false);
  if (!item?.itemId) return null;

  const cacheKey = `fuse:${item.itemId}:${z}/${x}/${y}`;
  const hit = sentinelTileLru.get(cacheKey);
  if (hit) {
    sentinelTileLru.delete(cacheKey);
    sentinelTileLru.set(cacheKey, hit);
    return { ...hit, cacheStatus: 'HIT' };
  }

  if (sentinelTileInFlight.has(cacheKey)) {
    return sentinelTileInFlight.get(cacheKey);
  }

  const job = (async () => {
    // 1. Tải song song: 1 mảnh Sentinel-2 2026 @1x (15KB, nhanh gấp 3-4x @2x) + 4 mảnh Esri 30cm z+1 (512x512 siêu nét, ~50ms)
    const s2Url = `https://planetarycomputer.microsoft.com/api/data/v1/collections/sentinel-2-l2a/items/${encodeURIComponent(item.itemId)}/tiles/WebMercatorQuad/${z}/${x}/${y}@1x.jpg?assets=visual&asset_bidx=visual%7C1,2,3&resampling=cubic`;
    const esriSpecs = [
      [0, 0, `https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/${z + 1}/${y * 2}/${x * 2}`],
      [256, 0, `https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/${z + 1}/${y * 2}/${x * 2 + 1}`],
      [0, 256, `https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/${z + 1}/${y * 2 + 1}/${x * 2}`],
      [256, 256, `https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/${z + 1}/${y * 2 + 1}/${x * 2 + 1}`],
    ];

    const fetchS2 = async () => {
      for (let attempt = 0; attempt < 2; attempt++) {
        try {
          const resp = await fetch(s2Url, {
            headers: { 'User-Agent': 'VietDoGNav/3.2' },
            signal: AbortSignal.timeout(9500),
          });
          if (!resp.ok) continue;
          const b = Buffer.from(await resp.arrayBuffer());
          if (b.length >= 400) return b;
        } catch {
          // Thử lại 1 lần
        }
      }
      return null;
    };

    const fetchEsriQuad = async ([left, top, u]) => {
      try {
        const resp = await fetch(u, {
          headers: { 'User-Agent': 'Mozilla/5.0' },
          signal: AbortSignal.timeout(4500),
        });
        if (!resp.ok) return null;
        const b = Buffer.from(await resp.arrayBuffer());
        if (b.length < 200) return null;
        const resized = await sharp(b).resize(256, 256).toBuffer();
        return { input: resized, left, top };
      } catch {
        return null;
      }
    };

    const [s2Buf, ...esriQuads] = await Promise.all([fetchS2(), ...esriSpecs.map(fetchEsriQuad)]);
    if (!s2Buf) return null;

    const validQuads = esriQuads.filter(Boolean);

    try {
      // Nếu thiếu toàn bộ mảnh Esri, trả ảnh Sentinel-2 làm nét dự phòng
      if (validQuads.length < 4) {
        const fallbackBuf = await sharp(s2Buf)
          .resize(512, 512, { kernel: sharp.kernel.lanczos3 })
          .sharpen({ sigma: 1.15, m1: 0.5, m2: 2.0 })
          .webp({ quality: 82, effort: 2 })
          .toBuffer();
        const entry = { buf: fallbackBuf, contentType: 'image/webp' };
        putSentinelTileCache(cacheKey, entry);
        return { ...entry, cacheStatus: 'MISS' };
      }

      // 2. Ghép 4 mảnh Esri 30cm (512x512 siêu nét) & phóng mảnh Sentinel-2 2026 (512x512 làm nét)
      const [esri512, s2_512] = await Promise.all([
        sharp({ create: { width: 512, height: 512, channels: 3, background: { r: 30, g: 40, b: 30 } } })
          .composite(validQuads)
          .removeAlpha()
          .raw()
          .toBuffer(),
        sharp(s2Buf)
          .resize(512, 512, { kernel: sharp.kernel.lanczos3 })
          .sharpen({ sigma: 1.15, m1: 0.5, m2: 2.0 })
          .modulate({ saturation: 1.12, brightness: 1.03 })
          .removeAlpha()
          .raw()
          .toBuffer(),
      ]);

      // 3. Phát hiện vùng biến động thực tế 2026 (công trình mới, đường mới mở, đất san lấp) ở tỷ lệ 128x128
      const [e128, s128] = await Promise.all([
        sharp(esri512, { raw: { width: 512, height: 512, channels: 3 } })
          .resize(128, 128, { kernel: sharp.kernel.cubic })
          .blur(0.9)
          .raw()
          .toBuffer(),
        sharp(s2_512, { raw: { width: 512, height: 512, channels: 3 } })
          .resize(128, 128, { kernel: sharp.kernel.cubic })
          .blur(0.9)
          .raw()
          .toBuffer(),
      ]);

      const N = 128 * 128;
      const mask128 = Buffer.alloc(N);
      for (let p = 0; p < N; p++) {
        const i = p * 3;
        const er = e128[i];
        const eg = e128[i + 1];
        const eb = e128[i + 2];
        const sr = s128[i];
        const sg = s128[i + 1];
        const sb = s128[i + 2];

        const lumaE = 0.299 * er + 0.587 * eg + 0.114 * eb;
        const lumaS = 0.299 * sr + 0.587 * sg + 0.114 * sb;
        const dLuma = Math.abs(lumaS - lumaE);
        const dRG = Math.abs(sr - sg - (er - eg));
        const dRB = Math.abs(sr - sb - (er - eb));
        const dGB = Math.abs(sg - sb - (eg - eb));
        const chromaDiff = (dRG + dRB + dGB) / 3;
        const score = dLuma * 0.9 + chromaDiff * 1.6;
        // Vùng giữ nguyên -> giữ 100% ảnh 30cm siêu nét; vùng biến động 2026 -> hòa trộn mượt ảnh Sentinel-2 2026
        mask128[p] = Math.max(0, Math.min(255, Math.round(((score - 26) / 20) * 255)));
      }

      // Phóng mặt nạ 1 kênh (extractChannel(0) đảm bảo đúng 1 byte/pixel) kèm làm mềm viền
      const mask512 = await sharp(mask128, { raw: { width: 128, height: 128, channels: 1 } })
        .blur(1.5)
        .resize(512, 512, { kernel: sharp.kernel.cubic })
        .extractChannel(0)
        .raw()
        .toBuffer();

      const out512 = Buffer.alloc(512 * 512 * 3);
      for (let p = 0; p < 512 * 512; p++) {
        const a = mask512[p] / 255;
        const inv = 1 - a;
        const i = p * 3;
        out512[i] = Math.round(esri512[i] * inv + s2_512[i] * a);
        out512[i + 1] = Math.round(esri512[i + 1] * inv + s2_512[i + 1] * a);
        out512[i + 2] = Math.round(esri512[i + 2] * inv + s2_512[i + 2] * a);
      }

      const webpBuf = await sharp(out512, { raw: { width: 512, height: 512, channels: 3 } })
        .webp({ quality: 84, effort: 2 })
        .toBuffer();

      const entry = { buf: webpBuf, contentType: 'image/webp' };
      putSentinelTileCache(cacheKey, entry);
      return { ...entry, cacheStatus: 'MISS' };
    } catch {
      return null;
    }
  })().finally(() => {
    sentinelTileInFlight.delete(cacheKey);
  });

  sentinelTileInFlight.set(cacheKey, job);
  return job;
}

// Làm nóng sẵn các mảnh Fusion 30cm+2026 quanh đúng tọa độ GPS người dùng (ở z14 & z15)
function prewarmSentinelAround(lat, lng) {
  for (const z of [14, 15]) {
    const { x, y } = latLngToTile(lat, lng, z);
    const coords = [
      [x, y],
      [x - 1, y],
      [x, y - 1],
      [x + 1, y],
    ];
    for (const [tx, ty] of coords) {
      if (tx >= 0 && ty >= 0) {
        void fetchAndSharpenSentinelTile(z, tx, ty).catch(() => {});
      }
    }
  }
}

app.get('/api/sentinel-tile/:z/:x/:y.webp', async (req, res) => {
  const z = Number(req.params.z);
  const x = Number(req.params.x);
  const y = Number(req.params.y);
  if (!Number.isInteger(z) || !Number.isInteger(x) || !Number.isInteger(y) || z < 11 || z > 16 || x < 0 || y < 0) {
    return res.status(204).end();
  }

  const result = await fetchAndSharpenSentinelTile(z, x, y);
  if (!result) {
    return res.status(204).end();
  }
  res.set('Content-Type', result.contentType);
  res.set('Cache-Control', 'public, max-age=86400, stale-while-revalidate=604800');
  res.set('X-Tile-Cache', result.cacheStatus);
  return res.status(200).send(result.buf);
});

async function resolveSatelliteMetadata(lat, lng, forceRefresh = false) {
  const item = await resolveSentinelItemForLatLng(lat, lng, forceRefresh);
  if (item?.itemId) {
    prewarmSentinelAround(lat, lng);
  }
  return {
    sentinelReady: Boolean(item?.itemId),
    sentinelCaptureDate: item?.captureDate || null,
    sentinelCloudPct: item?.cloudPct ?? null,
    sentinelItemId: item?.itemId || null,
  };
}

app.get('/api/satellite-meta', async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  const forceRefresh = req.query.refresh === '1';
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
    return res.status(400).json({ error: 'Tọa độ không hợp lệ.' });
  }
  const meta = await resolveSatelliteMetadata(lat, lng, forceRefresh);
  return res.status(200).json(meta);
});

// Đồng bộ dữ liệu thời gian thực quanh vị trí hiện tại (Thời tiết mặt đường + Địa chỉ chính xác + Công trình & Camera OSM + Vệ tinh mới nhất)
app.get('/api/live-sync', async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  const forceRefresh = req.query.refresh === '1';
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
    return res.status(400).json({ error: 'Tọa độ không hợp lệ.' });
  }

  const syncedAt = new Date().toISOString();

  const weatherPromise = (async () => {
    try {
      const u = `https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lng}&current=temperature_2m,precipitation,rain,weather_code,wind_speed_10m,visibility&timezone=Asia/Ho_Chi_Minh`;
      const resp = await fetch(u, { signal: AbortSignal.timeout(6000) });
      const data = await resp.json().catch(() => ({}));
      const cur = data?.current;
      if (!cur) return null;
      const tempC = Number(cur.temperature_2m ?? 0);
      const rainMm = Number(cur.rain ?? cur.precipitation ?? 0);
      const windKmh = Number(cur.wind_speed_10m ?? 0);
      const visibilityM = Number(cur.visibility ?? 10000);
      const code = Number(cur.weather_code ?? 0);
      const desc = describeWeatherVi(code, rainMm, visibilityM);
      return {
        tempC: Math.round(tempC * 10) / 10,
        rainMm: Math.round(rainMm * 10) / 10,
        windKmh: Math.round(windKmh),
        visibilityKm: Math.round((visibilityM / 1000) * 10) / 10,
        ...desc,
      };
    } catch {
      return null;
    }
  })();

  const addressPromise = (async () => {
    try {
      const u = new URL('https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/reverseGeocode');
      u.searchParams.set('f', 'json');
      u.searchParams.set('location', `${lng},${lat}`);
      u.searchParams.set('langCode', 'VI');
      const resp = await fetch(u.toString(), {
        headers: { 'User-Agent': 'VietDoGNav/2.5' },
        signal: AbortSignal.timeout(5000),
      });
      const data = await resp.json().catch(() => ({}));
      const a = data?.address;
      if (!a) return null;
      return cleanArcgisLabel(a.LongLabel || a.Match_addr || a.Address || '');
    } catch {
      return null;
    }
  })();

  const roadDataPromise = fetchRoadIntelAndSigns(lat, lng, forceRefresh);

  const [weather, currentAddress, roadData, satellite] = await Promise.all([
    weatherPromise,
    addressPromise,
    roadDataPromise,
    resolveSatelliteMetadata(lat, lng, forceRefresh),
  ]);

  const roadIntel = roadData.roadIntel || inferFallbackRoadIntel(currentAddress);

  return res.status(200).json({
    syncedAt,
    tileVersion: Date.now(),
    currentAddress,
    weather,
    roadAlerts: roadData.roadAlerts,
    roadIntel,
    satellite,
  });
});

// Bộ máy phân tích tốc độ & biển báo giao thông chuẩn Việt Nam (QCVN 41:2019/BGTVT & Thông tư 38/2019/TT-BGTVT)
const ROAD_INTEL_TTL_MS = 3 * 60 * 1000;
const roadIntelCache = new Map();

function distSqApprox(lat1, lng1, lat2, lng2) {
  const dLat = lat1 - lat2;
  const dLng = (lng1 - lng2) * Math.cos((lat1 * Math.PI) / 180);
  return dLat * dLat + dLng * dLng;
}

function parseMaxSpeedKmh(raw) {
  if (!raw) return null;
  const m = String(raw).match(/(\d{2,3})/);
  if (!m) return null;
  const v = Number(m[1]);
  if (!Number.isFinite(v) || v < 10 || v > 140) return null;
  return v;
}

function inferVietnamSpeedFromClass(hw, tags = {}) {
  const lanes = Number(tags.lanes) || null;
  const isDual = tags.oneway === 'yes' || tags.dual_carriageway === 'yes' || (lanes !== null && lanes >= 4);
  const explicit = parseMaxSpeedKmh(tags.maxspeed);

  let roadClassLabel = 'Đường khu dân cư';
  let carDefault = 50;
  let motoDefault = 50;
  let isExpressway = false;
  let isUrbanArea = true;

  switch (hw) {
    case 'motorway':
    case 'motorway_link':
      roadClassLabel = 'Đường Cao tốc';
      carDefault = 100;
      motoDefault = 0; // Xe máy cấm vào cao tốc
      isExpressway = true;
      isUrbanArea = false;
      break;
    case 'trunk':
    case 'trunk_link':
      roadClassLabel = 'Quốc lộ / Trục chính';
      carDefault = isDual ? 60 : 50;
      motoDefault = 50;
      break;
    case 'primary':
    case 'primary_link':
      roadClassLabel = 'Đường chính đô thị';
      carDefault = isDual ? 60 : 50;
      motoDefault = 50;
      break;
    case 'secondary':
    case 'secondary_link':
      roadClassLabel = 'Đường liên quận / huyện';
      carDefault = isDual ? 60 : 50;
      motoDefault = 50;
      break;
    case 'tertiary':
    case 'tertiary_link':
      roadClassLabel = 'Đường nội đô';
      carDefault = 50;
      motoDefault = 40;
      break;
    case 'residential':
    case 'unclassified':
      roadClassLabel = 'Đường khu dân cư';
      carDefault = 40;
      motoDefault = 40;
      break;
    case 'living_street':
    case 'service':
      roadClassLabel = 'Ngõ / Đường nội bộ';
      carDefault = 30;
      motoDefault = 30;
      break;
    default:
      roadClassLabel = 'Đường giao thông';
      carDefault = 50;
      motoDefault = 40;
  }

  const carLimitKmh = explicit ?? carDefault;
  const motorbikeLimitKmh = isExpressway
    ? 0
    : explicit
      ? Math.min(explicit, 60)
      : motoDefault;

  return {
    roadName: tags.name || tags['name:vi'] || tags.ref || roadClassLabel,
    roadClass: hw || 'residential',
    roadClassLabel,
    speedLimitKmh: carLimitKmh,
    motorbikeLimitKmh,
    carLimitKmh,
    isExplicitTag: Boolean(explicit),
    isExpressway,
    isUrbanArea,
    oneway: tags.oneway === 'yes',
    lanes,
    source: explicit ? 'osm_tag' : 'osm_class',
  };
}

function inferFallbackRoadIntel(addressHint) {
  const txt = String(addressHint || '').toLowerCase();
  let hw = 'secondary';
  if (/cao\s*tốc|ct\d{2}/i.test(txt)) hw = 'motorway';
  else if (/quốc\s*lộ|ql\d|đại\s*lộ|vành\s*đai/i.test(txt)) hw = 'trunk';
  else if (/ngõ|hẻm|kiệt|ngách/i.test(txt)) hw = 'living_street';
  else if (/đường|phố/i.test(txt)) hw = 'secondary';
  const base = inferVietnamSpeedFromClass(hw, {});
  const firstSegment = String(addressHint || '').split(',')[0]?.trim();
  return {
    ...base,
    roadName: firstSegment || 'Đường nội đô Việt Nam',
    source: 'vn_rule',
  };
}

async function queryOverpassResilient(query) {
  const endpoints = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
  ];
  for (const endpoint of endpoints) {
    try {
      const resp = await fetch(endpoint, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'User-Agent': 'VietDoGNav/4.0 (Vietnam Smart Map)',
        },
        body: `data=${encodeURIComponent(query)}`,
        signal: AbortSignal.timeout(5200),
      });
      if (!resp.ok) continue;
      const data = await resp.json().catch(() => null);
      if (data && Array.isArray(data.elements)) return data.elements;
    } catch {
      // Thử mirror tiếp theo
    }
  }
  return [];
}

async function fetchRoadIntelAndSigns(lat, lng, forceRefresh = false) {
  const cellKey = `${(Math.round(lat * 300) / 300).toFixed(4)},${(Math.round(lng * 300) / 300).toFixed(4)}`;
  const cached = roadIntelCache.get(cellKey);
  if (!forceRefresh && cached && Date.now() - cached.fetchedAt < ROAD_INTEL_TTL_MS) {
    return {
      roadIntel: cached.data.roadIntel,
      roadAlerts: mergeCommunityAlertsNear(lat, lng, cached.data.roadAlerts),
    };
  }

  // Một truy vấn gộp duy nhất lấy đường gần nhất + camera AI/tốc độ + công trường + trường học + đèn tín hiệu + đường sắt + trạm BOT + rào chắn
  const query = `[out:json][timeout:5];(way["highway"~"motorway|trunk|primary|secondary|tertiary|residential|unclassified|living_street|service"](around:85,${lat},${lng});node["highway"="speed_camera"](around:4500,${lat},${lng});node["enforcement"~"maxspeed|traffic_signals"](around:4500,${lat},${lng});way["highway"="construction"](around:2500,${lat},${lng});node["highway"="traffic_signals"](around:900,${lat},${lng});node["amenity"="school"](around:850,${lat},${lng});way["amenity"="school"](around:850,${lat},${lng});node["railway"="level_crossing"](around:2500,${lat},${lng});node["barrier"="toll_booth"](around:4500,${lat},${lng});node["barrier"~"block|gate"](around:900,${lat},${lng}););out center 60;`;

  const elements = await queryOverpassResilient(query);
  let bestRoad = null;
  let bestRoadScore = Infinity;
  const rawAlerts = [];

  const ROAD_PRIORITY = {
    motorway: 0.7,
    trunk: 0.75,
    primary: 0.8,
    secondary: 0.85,
    tertiary: 0.9,
    residential: 1.0,
    unclassified: 1.05,
    living_street: 1.15,
    service: 1.35,
  };

  for (const el of elements) {
    const tags = el.tags || {};
    const elLat = el.lat ?? el.center?.lat;
    const elLng = el.lon ?? el.center?.lon;
    if (!Number.isFinite(elLat) || !Number.isFinite(elLng)) continue;
    const d2 = distSqApprox(lat, lng, Number(elLat), Number(elLng));

    if (el.type === 'way' && tags.highway && tags.highway !== 'construction' && ROAD_PRIORITY[tags.highway]) {
      const score = d2 * ROAD_PRIORITY[tags.highway] * (tags.maxspeed ? 0.65 : 1);
      if (score < bestRoadScore) {
        bestRoadScore = score;
        bestRoad = inferVietnamSpeedFromClass(tags.highway, tags);
      }
      // Cảnh báo đoạn đường / cầu vượt / hầm chui / cao tốc cấm xe máy (Biển P.104)
      if (
        tags.highway === 'motorway' ||
        tags.highway === 'motorway_link' ||
        tags.motorcycle === 'no' ||
        tags.moped === 'no'
      ) {
        rawAlerts.push({
          id: `nomoto-${el.id}`,
          kind: 'no_motorbike',
          signCode: 'P.104',
          title: tags.name ? `Cấm xe máy: ${tags.name}` : 'Đoạn đường cấm mô tô / xe máy',
          subtitle: 'Không đi vào cao tốc, cầu vượt hoặc hầm cấm xe máy',
          lat: Number(elLat),
          lng: Number(elLng),
          _d2: d2,
        });
      }
      // Cảnh báo đoạn đường cấm xe đạp / xe thô sơ (Biển P.110a)
      if (
        tags.highway === 'motorway' ||
        tags.highway === 'motorway_link' ||
        tags.bicycle === 'no'
      ) {
        rawAlerts.push({
          id: `nobike-${el.id}`,
          kind: 'no_bicycle',
          signCode: 'P.110a',
          title: tags.name ? `Cấm xe đạp: ${tags.name}` : 'Đoạn đường cấm xe đạp / xe thô sơ',
          subtitle: 'Đi theo tuyến đường gom hoặc làn đường dành cho xe đạp',
          lat: Number(elLat),
          lng: Number(elLng),
          _d2: d2,
        });
      }
      // Nếu đoạn đường gần có gắn biển maxspeed rõ ràng, đánh dấu làm biển P.127
      const explicitSpd = parseMaxSpeedKmh(tags.maxspeed);
      if (explicitSpd && d2 > 0.0000002) {
        rawAlerts.push({
          id: `spd-${el.id}`,
          kind: 'speed_sign',
          signCode: 'P.127',
          title: `Biển giới hạn ${explicitSpd} km/h`,
          subtitle: tags.name || 'Tốc độ tối đa cho phép',
          speedLimitKmh: explicitSpd,
          lat: Number(elLat),
          lng: Number(elLng),
          _d2: d2,
        });
      }
      continue;
    }

    if (tags.highway === 'speed_camera' || tags.enforcement === 'maxspeed' || tags.enforcement === 'traffic_signals') {
      const camSpeed = parseMaxSpeedKmh(tags.maxspeed);
      const isRedLight = tags.enforcement === 'traffic_signals';
      rawAlerts.push({
        id: `cam-${el.id}`,
        kind: 'camera',
        signCode: 'CAM',
        title: isRedLight
          ? 'Camera AI phạt nguội đèn đỏ'
          : camSpeed
            ? `Camera bắn tốc độ (${camSpeed} km/h)`
            : 'Camera phạt nguội / Giám sát',
        subtitle: tags.name || 'Tuân thủ làn đường, đèn đỏ & tốc độ',
        speedLimitKmh: camSpeed,
        lat: Number(elLat),
        lng: Number(elLng),
        _d2: d2,
      });
    } else if (tags.highway === 'construction') {
      rawAlerts.push({
        id: `cons-${el.id}`,
        kind: 'construction',
        signCode: 'W.227',
        title: tags.name ? `Công trường: ${tags.name}` : 'Công trường đang thi công',
        subtitle: 'Giảm tốc độ, chú ý phương tiện thi công',
        lat: Number(elLat),
        lng: Number(elLng),
        _d2: d2,
      });
    } else if (tags.amenity === 'school') {
      rawAlerts.push({
        id: `sch-${el.id}`,
        kind: 'school_zone',
        signCode: 'W.225',
        title: tags.name ? `Trường học: ${tags.name}` : 'Khu vực trường học — Chú ý trẻ em',
        subtitle: 'Giảm tốc độ dưới 30–40 km/h',
        speedLimitKmh: 30,
        lat: Number(elLat),
        lng: Number(elLng),
        _d2: d2,
      });
    } else if (tags.highway === 'traffic_signals') {
      rawAlerts.push({
        id: `tl-${el.id}`,
        kind: 'traffic_light',
        signCode: 'W.209',
        title: tags.name ? `Nút đèn tín hiệu ${tags.name}` : 'Giao nhau có đèn tín hiệu',
        subtitle: 'Chú ý tín hiệu đèn & vạch dừng',
        lat: Number(elLat),
        lng: Number(elLng),
        _d2: d2,
      });
    } else if (tags.railway === 'level_crossing') {
      rawAlerts.push({
        id: `rw-${el.id}`,
        kind: 'railway',
        signCode: 'W.210',
        title: 'Giao nhau với đường sắt',
        subtitle: 'Dừng quan sát khi có chuông/rào chắn',
        lat: Number(elLat),
        lng: Number(elLng),
        _d2: d2,
      });
    } else if (tags.barrier === 'toll_booth') {
      rawAlerts.push({
        id: `toll-${el.id}`,
        kind: 'toll',
        signCode: 'BOT',
        title: tags.name ? `Trạm thu phí ${tags.name}` : 'Trạm thu phí BOT phía trước',
        subtitle: 'Chuẩn bị làn thu phí tự động ETC',
        lat: Number(elLat),
        lng: Number(elLng),
        _d2: d2,
      });
    } else if (tags.barrier) {
      rawAlerts.push({
        id: `bar-${el.id}`,
        kind: 'barrier',
        signCode: 'P.102',
        title: tags.name ? `Rào chắn: ${tags.name}` : 'Đường hạn chế / Rào chắn',
        subtitle: 'Chú ý biển cấm đi ngược chiều hoặc rào chắn',
        lat: Number(elLat),
        lng: Number(elLng),
        _d2: d2,
      });
    }
  }

  // Sắp xếp theo khoảng cách gần nhất & lọc trùng biển báo quá sát nhau (cùng loại trong ~70m)
  rawAlerts.sort((a, b) => a._d2 - b._d2);
  const deduped = [];
  const countByKind = {};
  for (const item of rawAlerts) {
    const kCount = countByKind[item.kind] || 0;
    const maxPerKind = item.kind === 'traffic_light' ? 4 : item.kind === 'school_zone' ? 4 : 6;
    if (kCount >= maxPerKind) continue;
    const tooClose = deduped.some(
      (existing) => existing.kind === item.kind && distSqApprox(existing.lat, existing.lng, item.lat, item.lng) < 0.0000005
    );
    if (tooClose) continue;
    countByKind[item.kind] = kCount + 1;
    const { _d2, ...clean } = item;
    deduped.push(clean);
    if (deduped.length >= 22) break;
  }

  const result = {
    roadIntel: bestRoad,
    roadAlerts: deduped,
  };
  if (roadIntelCache.size > 200) {
    const firstKey = roadIntelCache.keys().next().value;
    if (firstKey) roadIntelCache.delete(firstKey);
  }
  roadIntelCache.set(cellKey, { fetchedAt: Date.now(), data: result });
  return {
    roadIntel: result.roadIntel,
    roadAlerts: mergeCommunityAlertsNear(lat, lng, result.roadAlerts),
  };
}

// ============================================================================
// Hệ thống Báo cáo Giao thông Cộng đồng Thời gian thực (Camera, Biển tốc độ, Ngập úng, Ùn tắc, Công trường)
// ============================================================================
const COMMUNITY_REPORT_SPECS = {
  camera: {
    signCode: 'CAM',
    defaultTitle: 'Camera phạt nguội (Cộng đồng)',
    defaultSubtitle: 'Tài xế vừa cập nhật điểm camera giám sát',
    ttlMs: 7 * 24 * 60 * 60 * 1000,
  },
  speed_sign: {
    signCode: 'P.127',
    defaultTitle: 'Biển giới hạn tốc độ mới',
    defaultSubtitle: 'Cập nhật tốc độ thực tế trên tuyến đường',
    ttlMs: 7 * 24 * 60 * 60 * 1000,
  },
  flood: {
    signCode: 'W.222',
    defaultTitle: 'Điểm ngập úng / Đường trơn',
    defaultSubtitle: 'Tránh đi sâu vào vùng ngập, giảm tốc độ',
    ttlMs: 3 * 60 * 60 * 1000,
  },
  traffic_jam: {
    signCode: 'TẮC',
    defaultTitle: 'Ùn tắc giao thông cục bộ',
    defaultSubtitle: 'Lưu thông chậm — cân nhắc đổi hướng tránh kẹt xe',
    ttlMs: 2 * 60 * 60 * 1000,
  },
  construction: {
    signCode: 'W.227',
    defaultTitle: 'Công trường / Rào chắn mới',
    defaultSubtitle: 'Đoạn đường đang thi công hoặc phân luồng tạm',
    ttlMs: 24 * 60 * 60 * 1000,
  },
};

const communityReports = [];

function pruneExpiredReports() {
  const now = Date.now();
  for (let i = communityReports.length - 1; i >= 0; i--) {
    if (communityReports[i].expiresAt <= now) {
      communityReports.splice(i, 1);
    }
  }
}

function mergeCommunityAlertsNear(lat, lng, baseAlerts) {
  pruneExpiredReports();
  const radiusDegSq = 0.055 * 0.055; // ~6 km quanh vị trí hiện tại
  const nearby = communityReports
    .filter((r) => distSqApprox(lat, lng, r.lat, r.lng) <= radiusDegSq)
    .map((r) => ({
      id: r.id,
      kind: r.kind,
      signCode: r.signCode,
      title: r.title,
      subtitle: `${r.subtitle} • ${r.confirmations} xác nhận`,
      speedLimitKmh: r.speedLimitKmh ?? null,
      lat: r.lat,
      lng: r.lng,
      isCommunity: true,
      reportedAt: r.reportedAt,
      confirmations: r.confirmations,
    }));
  if (nearby.length === 0) return baseAlerts;
  const merged = [...nearby, ...baseAlerts];
  return merged.slice(0, 28);
}

app.get('/api/community-reports', (req, res) => {
  pruneExpiredReports();
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  if (Number.isFinite(lat) && Number.isFinite(lng)) {
    const filtered = communityReports.filter((r) => distSqApprox(lat, lng, r.lat, r.lng) <= 0.1 * 0.1);
    return res.status(200).json({ reports: filtered, totalActive: communityReports.length });
  }
  return res.status(200).json({ reports: communityReports.slice(0, 50), totalActive: communityReports.length });
});

app.post('/api/community-reports', (req, res) => {
  pruneExpiredReports();
  const kind = typeof req.body?.kind === 'string' ? req.body.kind : '';
  const spec = COMMUNITY_REPORT_SPECS[kind];
  const coord = toLatLng(req.body);
  if (!spec || !coord) {
    return res.status(400).json({ error: 'Loại báo cáo hoặc tọa độ không hợp lệ.' });
  }

  const rawSpeed = Number(req.body?.speedLimitKmh);
  const speedLimitKmh =
    Number.isFinite(rawSpeed) && rawSpeed >= 20 && rawSpeed <= 120 ? Math.round(rawSpeed) : null;
  const customNote =
    typeof req.body?.note === 'string' ? req.body.note.trim().slice(0, 90) : '';
  const now = Date.now();

  // Gộp trùng trong bán kính ~85m để tăng độ tin cậy xác nhận
  const existing = communityReports.find(
    (r) => r.kind === kind && distSqApprox(r.lat, r.lng, coord.latitude, coord.longitude) < 0.0000007
  );
  if (existing) {
    existing.confirmations += 1;
    existing.expiresAt = now + spec.ttlMs;
    existing.reportedAt = new Date(now).toISOString();
    if (speedLimitKmh) {
      existing.speedLimitKmh = speedLimitKmh;
      existing.title = `Biển giới hạn ${speedLimitKmh} km/h (Cộng đồng)`;
    }
    return res.status(200).json({ report: existing, merged: true });
  }

  const title =
    kind === 'speed_sign' && speedLimitKmh
      ? `Biển giới hạn ${speedLimitKmh} km/h (Cộng đồng)`
      : customNote || spec.defaultTitle;

  const entry = {
    id: `comm-${kind}-${now}-${Math.random().toString(36).slice(2, 6)}`,
    kind,
    signCode: spec.signCode,
    title,
    subtitle: customNote && kind !== 'speed_sign' ? customNote : spec.defaultSubtitle,
    speedLimitKmh,
    lat: coord.latitude,
    lng: coord.longitude,
    confirmations: 1,
    reportedAt: new Date(now).toISOString(),
    expiresAt: now + spec.ttlMs,
  };
  communityReports.unshift(entry);
  if (communityReports.length > 250) communityReports.length = 250;
  return res.status(201).json({ report: entry, merged: false });
});

// Quét nhanh toàn tuyến đường sắp đi: tổng hợp camera, trạm BOT, điểm cấm xe máy/xe đạp, công trường & báo cáo cộng đồng
app.post('/api/route-intel', async (req, res) => {
  const rawPoints = Array.isArray(req.body?.points) ? req.body.points : [];
  const validPts = rawPoints
    .map((p) => toLatLng(p))
    .filter(Boolean)
    .slice(0, 4);
  if (validPts.length === 0) {
    return res.status(400).json({ error: 'Thiếu tọa độ tuyến đường cần quét.' });
  }

  const snapshots = await Promise.all(
    validPts.map((pt) => fetchRoadIntelAndSigns(pt.latitude, pt.longitude, false).catch(() => null))
  );
  const byId = new Map();
  for (const snap of snapshots) {
    if (!snap?.roadAlerts) continue;
    for (const alert of snap.roadAlerts) {
      if (!byId.has(alert.id)) byId.set(alert.id, alert);
    }
  }
  const alerts = Array.from(byId.values());
  const summary = {
    totalAlerts: alerts.length,
    cameras: alerts.filter((a) => a.kind === 'camera').length,
    tolls: alerts.filter((a) => a.kind === 'toll').length,
    noMotorbike: alerts.filter((a) => a.kind === 'no_motorbike').length,
    noBicycle: alerts.filter((a) => a.kind === 'no_bicycle').length,
    hazards: alerts.filter((a) => ['construction', 'flood', 'traffic_jam', 'railway'].includes(a.kind)).length,
    communityCount: alerts.filter((a) => a.isCommunity).length,
    scannedAt: new Date().toISOString(),
  };
  return res.status(200).json({ summary, alerts: alerts.slice(0, 30) });
});

// Bộ đệm thời tiết mặt đường cho Apple Watch (10 phút theo ô 5km, miễn phí 100% qua Open-Meteo)
const MOTO_WEATHER_TTL_MS = 10 * 60 * 1000;
const motoWeatherCache = new Map();

async function fetchMotoWeatherCached(lat, lng, forceRefresh = false) {
  const key = `${(Math.round(lat * 20) / 20).toFixed(2)},${(Math.round(lng * 20) / 20).toFixed(2)}`;
  const hit = motoWeatherCache.get(key);
  if (!forceRefresh && hit && Date.now() - hit.fetchedAt < MOTO_WEATHER_TTL_MS) {
    return hit.data;
  }
  try {
    const u = `https://api.open-meteo.com/v1/forecast?latitude=${lat}&longitude=${lng}&current=temperature_2m,precipitation,rain,weather_code,wind_speed_10m,visibility&timezone=Asia/Ho_Chi_Minh`;
    const resp = await fetch(u, { signal: AbortSignal.timeout(4500) });
    const data = await resp.json().catch(() => ({}));
    const cur = data?.current;
    if (!cur) return hit?.data || null;
    const tempC = Number(cur.temperature_2m ?? 0);
    const rainMm = Number(cur.rain ?? cur.precipitation ?? 0);
    const windKmh = Number(cur.wind_speed_10m ?? 0);
    const visibilityM = Number(cur.visibility ?? 10000);
    const code = Number(cur.weather_code ?? 0);
    const desc = describeWeatherVi(code, rainMm, visibilityM);
    const weather = {
      tempC: Math.round(tempC * 10) / 10,
      rainMm: Math.round(rainMm * 10) / 10,
      windKmh: Math.round(windKmh),
      visibilityKm: Math.round((visibilityM / 1000) * 10) / 10,
      ...desc,
    };
    if (motoWeatherCache.size > 120) {
      const firstKey = motoWeatherCache.keys().next().value;
      if (firstKey) motoWeatherCache.delete(firstKey);
    }
    motoWeatherCache.set(key, { fetchedAt: Date.now(), data: weather });
    return weather;
  } catch {
    return hit?.data || null;
  }
}

app.get('/api/road-intel', async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  const forceRefresh = req.query.refresh === '1';
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
    return res.status(400).json({ error: 'Tọa độ không hợp lệ.' });
  }
  const [data, weather] = await Promise.all([
    fetchRoadIntelAndSigns(lat, lng, forceRefresh),
    fetchMotoWeatherCached(lat, lng, forceRefresh),
  ]);
  return res.status(200).json({
    roadIntel: data.roadIntel || inferFallbackRoadIntel(''),
    roadAlerts: data.roadAlerts,
    weather,
    updatedAt: new Date().toISOString(),
  });
});

// Chuẩn hóa địa chỉ Việt Nam giúp gợi ý chính xác số nhà & quận/thành phố
const HCM_DISTRICTS_RE = /\b(quận\s*(?:[1-9]|1[0-2])|q\.?\s*(?:[1-9]|1[0-2])|bình\s*thạnh|tân\s*bình|tân\s*phú|gò\s*vấp|phú\s*nhuận|thủ\s*đức|bình\s*tân|bình\s*chánh|nhà\s*bè|hóc\s*môn|củ\s*chi)\b/i;
const HN_DISTRICTS_RE = /\b(hoàn\s*kiếm|ba\s*đình|đống\s*đa|cầu\s*giấy|hai\s*bà\s*trưng|thanh\s*xuân|tây\s*hồ|hoàng\s*mai|long\s*biên|nam\s*từ\s*liêm|bắc\s*từ\s*liêm|hà\s*đông|đông\s*anh|gia\s*lâm|sóc\s*sơn)\b/i;
const EXPLICIT_CITY_RE = /\b(hà\s*nội|hanoi|hồ\s*chí\s*minh|tp\.?\s*hcm|sài\s*gòn|đà\s*nẵng|hải\s*phòng|cần\s*thơ|nha\s*trang|đà\s*lạt|huế|vũng\s*tàu|bình\s*dương|đồng\s*nai|bắc\s*ninh|quảng\s*ninh|nghệ\s*an|thanh\s*hóa)\b/i;

function normalizeVietnamQuery(raw) {
  let q = raw.trim().replace(/\s+/g, ' ');
  q = q.replace(/\bTP\.?\s*HCM\b/gi, 'Hồ Chí Minh');
  q = q.replace(/\bQ\.?\s*(\d{1,2})\b/gi, 'Quận $1');
  const hasExplicitCity = EXPLICIT_CITY_RE.test(q);
  let inferredCity = null;

  // Dữ liệu địa giới 2 cấp mới của Việt Nam bỏ cấp Quận -> quy đổi sạch Quận 1..12 sang Hồ Chí Minh
  if (/\bquận\s*(?:[1-9]|1[0-2])\b/i.test(q)) {
    q = q.replace(/,?\s*\bquận\s*(?:[1-9]|1[0-2])\b/gi, '').replace(/,\s*$/, '').trim();
    if (!hasExplicitCity) {
      q = `${q}, Hồ Chí Minh`;
      inferredCity = 'hcm';
    }
  } else if (!hasExplicitCity) {
    if (HCM_DISTRICTS_RE.test(q)) {
      q = `${q}, Hồ Chí Minh`;
      inferredCity = 'hcm';
    } else if (HN_DISTRICTS_RE.test(q)) {
      q = `${q}, Hà Nội`;
      inferredCity = 'hn';
    }
  }
  q = q.replace(/\bquận\s+/gi, '');
  return { query: q, hasExplicitLocation: hasExplicitCity || Boolean(inferredCity) };
}

function cleanArcgisLabel(text) {
  return String(text || '')
    .replace(/,\s*(VNM|VN|Vietnam|Việt Nam)\s*$/i, '')
    .trim();
}

function splitAddressLabel(fullText) {
  const cleaned = cleanArcgisLabel(fullText);
  const idx = cleaned.indexOf(',');
  if (idx === -1) return { primary: cleaned, secondary: '' };
  return {
    primary: cleaned.slice(0, idx).trim(),
    secondary: cleaned.slice(idx + 1).trim(),
  };
}

// Gợi ý tức thì địa chỉ Việt Nam chính xác đến từng số nhà (~120ms, miễn phí không cần API Key)
app.post('/api/address/suggest', async (req, res) => {
  const rawInput = typeof req.body?.input === 'string' ? req.body.input.trim() : '';
  if (rawInput.length < 2 || rawInput.length > 220) {
    return res.status(200).json({ suggestions: [] });
  }
  const center = toLatLng(req.body?.center);
  const { query, hasExplicitLocation } = normalizeVietnamQuery(rawInput);

  const u = new URL('https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/suggest');
  u.searchParams.set('f', 'json');
  u.searchParams.set('text', query);
  u.searchParams.set('countryCode', 'VNM');
  u.searchParams.set('maxSuggestions', '7');
  if (center && !hasExplicitLocation) {
    u.searchParams.set('location', `${center.longitude},${center.latitude}`);
  }

  try {
    const resp = await fetch(u.toString(), {
      headers: { 'User-Agent': 'VietDoGNav/2.2 (Vietnam Smart Map)' },
    });
    const data = await resp.json().catch(() => ({}));
    const rawSuggestions = Array.isArray(data?.suggestions) ? data.suggestions : [];

    const seen = new Set();
    const suggestions = [];
    for (const s of rawSuggestions) {
      const cleaned = cleanArcgisLabel(s?.text || '');
      if (!cleaned || seen.has(cleaned.toLowerCase())) continue;
      seen.add(cleaned.toLowerCase());
      const { primary, secondary } = splitAddressLabel(cleaned);
      suggestions.push({
        id: `arc-${s.magicKey || cleaned}`,
        provider: 'arcgis',
        magicKey: s.magicKey || '',
        fullText: cleaned,
        primaryText: primary,
        secondaryText: secondary,
        isCollection: Boolean(s.isCollection),
        isExactAddress: /^\d+/.test(primary) || /\bsố\s*\d+/i.test(primary),
      });
    }
    return res.status(200).json({ suggestions });
  } catch {
    return res.status(502).json({ error: 'Không thể tải gợi ý địa chỉ lúc này.', suggestions: [] });
  }
});

// Giải mã chính xác tọa độ PointAddress từ gợi ý đã chọn (magicKey + SingleLine)
app.post('/api/address/resolve', async (req, res) => {
  const singleLine = typeof req.body?.text === 'string' ? req.body.text.trim() : '';
  const magicKey = typeof req.body?.magicKey === 'string' ? req.body.magicKey.trim() : '';
  if (!singleLine || singleLine.length > 260) {
    return res.status(400).json({ error: 'Thiếu nội dung địa chỉ cần định vị.' });
  }
  const center = toLatLng(req.body?.center);
  const { query, hasExplicitLocation } = normalizeVietnamQuery(singleLine);

  const u = new URL('https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/findAddressCandidates');
  u.searchParams.set('f', 'json');
  u.searchParams.set('SingleLine', magicKey ? singleLine : query);
  u.searchParams.set('countryCode', 'VNM');
  u.searchParams.set('outFields', 'Match_addr,Addr_type,PlaceName,StAddr,City,District,Subregion');
  u.searchParams.set('maxLocations', '5');
  if (magicKey) {
    u.searchParams.set('magicKey', magicKey);
  } else if (center && !hasExplicitLocation) {
    u.searchParams.set('location', `${center.longitude},${center.latitude}`);
  }

  try {
    const resp = await fetch(u.toString(), {
      headers: { 'User-Agent': 'VietDoGNav/2.2 (Vietnam Smart Map)' },
    });
    const data = await resp.json().catch(() => ({}));
    const candidates = Array.isArray(data?.candidates) ? data.candidates : [];

    const places = candidates
      .filter((c) => Number.isFinite(c?.location?.y) && Number.isFinite(c?.location?.x))
      .map((c, idx) => {
        const addr = cleanArcgisLabel(c.attributes?.Match_addr || c.address || singleLine);
        const placeName = (c.attributes?.PlaceName || '').trim();
        const stAddr = (c.attributes?.StAddr || '').trim();
        const addrType = c.attributes?.Addr_type || 'Address';
        const { primary } = splitAddressLabel(addr);
        return {
          id: `arc-res-${idx}-${c.location.y.toFixed(5)}-${c.location.x.toFixed(5)}`,
          name: placeName || stAddr || primary,
          category: addrType === 'PointAddress' ? 'Số nhà chính xác' : addrType === 'POI' ? 'Địa điểm' : 'Địa chỉ',
          address: addr,
          lat: Number(c.location.y),
          lng: Number(c.location.x),
          score: Number(c.score || 0),
          matchType: addrType,
        };
      });

    return res.status(200).json({ places });
  } catch {
    return res.status(502).json({ error: 'Không thể định vị tọa độ địa chỉ này.', places: [] });
  }
});

// Tra cứu địa chỉ chính xác khi chạm vào bất kỳ điểm nào trên bản đồ (Reverse Geocode)
app.get('/api/address/reverse', async (req, res) => {
  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
    return res.status(400).json({ error: 'Tọa độ không hợp lệ.' });
  }

  const u = new URL('https://geocode.arcgis.com/arcgis/rest/services/World/GeocodeServer/reverseGeocode');
  u.searchParams.set('f', 'json');
  u.searchParams.set('location', `${lng},${lat}`);
  u.searchParams.set('langCode', 'VI');

  try {
    const resp = await fetch(u.toString(), {
      headers: { 'User-Agent': 'VietDoGNav/2.2 (Vietnam Smart Map)' },
    });
    const data = await resp.json().catch(() => ({}));
    const a = data?.address;
    if (a) {
      const full = cleanArcgisLabel(a.LongLabel || a.Match_addr || a.Address || '');
      const title = (a.ShortLabel || a.Address || splitAddressLabel(full).primary || 'Điểm trên bản đồ').trim();
      return res.status(200).json({ name: title, address: full || `${lat.toFixed(5)}, ${lng.toFixed(5)}` });
    }
    return res.status(200).json({ name: 'Điểm ghim trên bản đồ', address: `${lat.toFixed(5)}, ${lng.toFixed(5)}` });
  } catch {
    return res.status(200).json({ name: 'Điểm ghim trên bản đồ', address: `${lat.toFixed(5)}, ${lng.toFixed(5)}` });
  }
});

// Proxy tìm kiếm địa điểm Việt Nam miễn phí qua Nominatim OSM (dự phòng & tìm POI mở rộng)
app.get('/api/vietnam-search', async (req, res) => {
  const q = typeof req.query.q === 'string' ? req.query.q.trim() : '';
  if (!q || q.length > 200) {
    return res.status(400).json({ error: 'Vui lòng nhập từ khóa tìm kiếm.' });
  }
  const { query } = normalizeVietnamQuery(q);
  const u = new URL('https://nominatim.openstreetmap.org/search');
  u.searchParams.set('q', query);
  u.searchParams.set('format', 'jsonv2');
  u.searchParams.set('addressdetails', '1');
  u.searchParams.set('countrycodes', 'vn');
  u.searchParams.set('accept-language', 'vi');
  u.searchParams.set('limit', '10');

  const lat = Number(req.query.lat);
  const lng = Number(req.query.lng);
  if (Number.isFinite(lat) && Number.isFinite(lng)) {
    u.searchParams.set('viewbox', `${lng - 0.15},${lat + 0.15},${lng + 0.15},${lat - 0.15}`);
  }

  try {
    const resp = await fetch(u.toString(), {
      headers: { 'User-Agent': 'VietDoGNav/2.2 (Vietnam Smart Map)' },
    });
    const data = await resp.json().catch(() => []);
    return res.status(200).json(data);
  } catch {
    return res.status(502).json({ error: 'Không thể kết nối dịch vụ tìm kiếm Việt Nam.' });
  }
});

// Trang Chính sách Quyền riêng tư (/privacy) & Hỗ trợ (/support) chuẩn Apple App Store Review
function renderLegalHtml(title, subtitle, bodyHtml) {
  return `<!doctype html>
<html lang="vi">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>${title} — ViệtĐồ 3D</title>
<style>
  body { margin:0; font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif; background:#f7f2e8; color:#1c1917; line-height:1.65; }
  .wrap { max-width:740px; margin:0 auto; padding:24px 18px 48px; }
  .hero { background:linear-gradient(135deg,#7f1d1d,#b91c1c); color:#fffdf5; padding:22px 20px; border-radius:20px; border:1px solid rgba(244,196,48,.5); box-shadow:0 12px 28px rgba(127,29,29,.22); }
  .hero h1 { margin:0; font-size:22px; }
  .hero p { margin:6px 0 0; font-size:13.5px; color:#fde68a; }
  .card { background:#fffdf9; border:1px solid rgba(161,112,34,.2); border-radius:18px; padding:18px 20px; margin-top:16px; box-shadow:0 4px 14px rgba(28,18,14,.06); }
  h2 { margin:0 0 8px; font-size:16px; color:#991b1b; }
  ul { margin:6px 0 0 18px; padding:0; }
  li { margin:6px 0; font-size:14px; }
  p { margin:8px 0; font-size:14px; }
  .back { display:inline-block; margin-top:18px; padding:10px 16px; border-radius:999px; background:#b91c1c; color:#fffdf5; text-decoration:none; font-weight:700; font-size:13.5px; }
  .foot { margin-top:20px; font-size:12px; color:#57534e; text-align:center; }
</style>
</head>
<body>
  <main class="wrap">
    <header class="hero">
      <h1>${title}</h1>
      <p>${subtitle}</p>
    </header>
    ${bodyHtml}
    <a class="back" href="/">← Quay lại Bản đồ ViệtĐồ 3D</a>
    <div class="foot">ViệtĐồ 3D v6.0 • Bản quyền tác giả: Phạm Ngọc Thanh (Agribank) • Quần đảo Hoàng Sa &amp; Trường Sa (Việt Nam)</div>
  </main>
</body>
</html>`;
}

app.get('/privacy', (_req, res) => {
  res.set('Content-Type', 'text/html; charset=utf-8');
  return res.status(200).send(
    renderLegalHtml(
      'Chính sách Quyền riêng tư (Privacy Policy)',
      'ViệtĐồ 3D — Bản đồ 3D iPhone & Apple Watch • Cập nhật 2027',
      `
      <section class="card">
        <h2>1. Dữ liệu vị trí (Location Data)</h2>
        <p>ViệtĐồ 3D chỉ sử dụng tọa độ GPS chính xác từ iPhone và Apple Watch để hiển thị vị trí hiện tại trên bản đồ 3D, tính tuyến đường, hiển thị góc nhìn giao lộ thông minh 3D Smart Junction, biển gộp làn R.411/R.412 QCVN 41:2019, cảnh báo giới hạn tốc độ P.127 và chia sẻ tọa độ cứu hộ khẩn cấp SOS Trắc địa (WGS-84/VN-2000) theo thời gian thực.</p>
        <p><strong>Không theo dõi &amp; Không bán dữ liệu:</strong> Vị trí của bạn không được gắn định danh cá nhân, không lưu lịch sử di chuyển trên máy chủ và không chia sẻ cho bên quảng cáo.</p>
      </section>
      <section class="card">
        <h2>2. Micro &amp; Nhận diện Giọng nói (Microphone &amp; Speech)</h2>
        <p>Quyền Micro chỉ được kích hoạt khi bạn chủ động chạm nút <strong>Ra lệnh Giọng nói</strong> để tìm địa chỉ, dẫn đường về Nhà/Cơ quan hoặc ghim vị trí đỗ xe. Ứng dụng không ghi âm nền.</p>
      </section>
      <section class="card">
        <h2>3. Dữ liệu lưu cục bộ trên thiết bị</h2>
        <ul>
          <li>Nhà riêng, Cơ quan, Điểm hay đến ★, Vị trí Đỗ xe 🅿️, tên hiển thị và biển số xe đều được lưu trực tiếp trên iPhone/Apple Watch của bạn (UserDefaults / LocalStorage).</li>
          <li>Bạn có thể xóa toàn bộ dữ liệu đã lưu bất cứ lúc nào trong mục <em>Cài đặt → Địa điểm Cá nhân &amp; Dữ liệu</em>.</li>
        </ul>
      </section>
      <section class="card">
        <h2>4. English Summary (App Store Review)</h2>
        <p>ViệtĐồ 3D accesses precise location strictly for real-time map display, 3D smart junction view, multi-lane QCVN 41 guidance, turn-by-turn navigation, geodetic emergency SOS, and speed/traffic sign alerts. Microphone access is used solely on explicit user tap for voice search commands. Personal saved places remain on-device and are never tracked, sold, or linked to user identity.</p>
      </section>
      `
    )
  );
});

app.get('/support', (_req, res) => {
  res.set('Content-Type', 'text/html; charset=utf-8');
  return res.status(200).send(
    renderLegalHtml(
      'Trung tâm Hỗ trợ ViệtĐồ 3D',
      'Hướng dẫn sử dụng iPhone, Apple Watch 3D & Liên hệ tác giả',
      `
      <section class="card">
        <h2>1. Tính năng chính trên iPhone &amp; Apple Watch</h2>
        <ul>
          <li><strong>Bản đồ 3D nổi khối &amp; Vệ tinh 2026:</strong> Tòa nhà 3D, địa hình đồi núi 3D, Fusion 30cm + Sentinel-2 L2A mới nhất, góc nhìn giao lộ thông minh 3D Smart Junction tự nâng góc nghiêng 67° khi áp sát điểm rẽ.</li>
          <li><strong>Cảnh báo tốc độ P.127 &amp; Biển báo QCVN 41:</strong> Biển gộp làn R.411/R.412 trực quan, vòng xuyến W.206 đếm lối ra, tự cập nhật tốc độ theo đường và loại xe (Xe máy / Ô tô), cảnh báo camera, trường học, công trường, đường sắt, phát tín hiệu cứu hộ SOS trắc địa 1 chạm.</li>
          <li><strong>Apple Watch 3D Pro:</strong> Ra lệnh giọng nói tiếng Việt, lưu Điểm hay đến ★, Ghim vị trí Đỗ xe 🅿️, Chế độ Đi mưa chống bấm nhầm, Double Tap, Siri Shortcuts, Smart Stack Widget và màn hình Luôn sáng OLED.</li>
        </ul>
      </section>
      <section class="card">
        <h2>2. Cài đặt nhanh trên iPhone</h2>
        <p>Mở <strong>https://vietdo-map.cloud.run</strong> bằng Safari → chạm <strong>Chia sẻ (↑)</strong> → <strong>Thêm vào Màn hình chính</strong> để dùng toàn màn hình và tự động nhận mọi bản nâng cấp mới nhất.</p>
      </section>
      <section class="card">
        <h2>3. Liên hệ &amp; Bản quyền</h2>
        <p>Tác giả: <strong>Phạm Ngọc Thanh (Agribank)</strong><br/>
        Kho mã nguồn &amp; báo lỗi: <a href="https://github.com/thanhnhhn-ship-it/vietdo-watch/issues" target="_blank" rel="noreferrer">github.com/thanhnhhn-ship-it/vietdo-watch/issues</a></p>
      </section>
      `
    )
  );
});

// ============================================================================
// Cầu đồng bộ trực tiếp iPhone 16 Pro Max / Samsung Fold 6 -> Apple Watch (0đ, không cần PC)
// ============================================================================
const WATCH_BRIDGE_TTL_MS = 30 * 60 * 1000;
const watchBridgeStore = new Map();
const SYNC_CODE_RE = /^[A-Z0-9]{4,8}$/;

function pruneWatchBridge() {
  const now = Date.now();
  for (const [k, v] of watchBridgeStore.entries()) {
    if (now - v.updatedAt > WATCH_BRIDGE_TTL_MS) watchBridgeStore.delete(k);
  }
}

app.post('/api/watch-bridge/:code', (req, res) => {
  const code = String(req.params.code || '').toUpperCase().trim();
  if (!SYNC_CODE_RE.test(code)) {
    return res.status(400).json({ error: 'Mã đồng bộ không hợp lệ.' });
  }
  pruneWatchBridge();
  const b = req.body || {};
  const payload = {
    updatedAt: Date.now(),
    mode: ['car', 'motorbike', 'bicycle', 'walking'].includes(b.mode) ? b.mode : 'motorbike',
    direction: ['left', 'right', 'uturn', 'straight'].includes(b.direction) ? b.direction : 'straight',
    distMeters: Number.isFinite(Number(b.distMeters)) ? Math.max(0, Math.round(Number(b.distMeters))) : 0,
    speedKmh: Number.isFinite(Number(b.speedKmh)) ? Math.max(0, Math.round(Number(b.speedKmh))) : 0,
    speedLimit: Number.isFinite(Number(b.speedLimit)) ? Math.max(0, Math.round(Number(b.speedLimit))) : 50,
    street: typeof b.street === 'string' ? b.street.slice(0, 90) : 'ViệtĐồ 3D Ultra',
    nextStreet: typeof b.nextStreet === 'string' ? b.nextStreet.slice(0, 90) : '',
    laneCaption: typeof b.laneCaption === 'string' ? b.laneCaption.slice(0, 60) : 'Đi thẳng làn xe máy',
    etaText: typeof b.etaText === 'string' ? b.etaText.slice(0, 40) : '',
    alertText: typeof b.alertText === 'string' ? b.alertText.slice(0, 80) : '',
    alertLevel: ['danger', 'camera', 'rain', 'info', ''].includes(b.alertLevel) ? b.alertLevel : '',
    voiceLevel: ['concise', 'detailed', 'camera300'].includes(b.voiceLevel) ? b.voiceLevel : 'concise',
    enduranceMode: Boolean(b.enduranceMode),
    hasGuidance: Boolean(b.hasGuidance),
    showSignal: Boolean(b.showSignal),
    isOverspeed: Boolean(b.isOverspeed),
    headingDeg: Number.isFinite(Number(b.headingDeg)) ? Math.round(Number(b.headingDeg)) : 0,
  };
  watchBridgeStore.set(code, payload);
  if (watchBridgeStore.size > 300) {
    const first = watchBridgeStore.keys().next().value;
    if (first) watchBridgeStore.delete(first);
  }
  return res.status(200).json({ ok: true, code });
});

app.get('/api/watch-bridge/:code', (req, res) => {
  const code = String(req.params.code || '').toUpperCase().trim();
  if (!SYNC_CODE_RE.test(code)) {
    return res.status(400).json({ error: 'Mã đồng bộ không hợp lệ.' });
  }
  pruneWatchBridge();
  const hit = watchBridgeStore.get(code);
  res.set('Cache-Control', 'no-store');
  if (!hit) {
    return res.status(200).json({ connected: false, code });
  }
  return res.status(200).json({ connected: true, code, ...hit });
});

// Trang Apple Watch Live HUD siêu nhẹ (< 14KB, ZERO WebGL) mở trực tiếp từ link iMessage trên Apple Watch
app.get('/watch', (_req, res) => {
  res.set('Content-Type', 'text/html; charset=utf-8');
  res.set('Cache-Control', 'no-cache, no-store, must-revalidate');
  return res.status(200).send(`<!doctype html>
<html lang="vi">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no"/>
<title>ViệtĐồ Watch HUD v8.2</title>
<style>
*{box-sizing:border-box;margin:0;padding:0;-webkit-tap-highlight-color:transparent}
html,body{height:100%;background:#000;color:#fff;font-family:-apple-system,BlinkMacSystemFont,"SF Pro Rounded",sans-serif;overflow:hidden}
body.sun{background:#fcfbf2;color:#09090b}
body.eco .card,body.eco .foot{opacity:.9}
.wrap{height:100%;max-width:420px;margin:0 auto;padding:8px 8px 6px;display:flex;flex-direction:column;gap:6px}
.ribbon{border-radius:999px;padding:4px 8px;font-size:11px;font-weight:800;text-align:center;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;background:#1c1917;color:#fde047;border:1px solid rgba(253,224,71,.4)}
.ribbon.danger{background:#dc2626;color:#fff;border-color:#fde047}
.ribbon.camera{background:#991b1b;color:#fde047;border-color:#fde047}
.ribbon.rain{background:#0e7490;color:#fff;border-color:#67e8f9}
.ribbon.eco{background:#14532d;color:#bbf7d0;border-color:#4ade80}
.hero{display:flex;align-items:center;gap:10px;padding:2px 0;cursor:pointer}
.arrowBox{width:64px;height:64px;border-radius:16px;border:2.5px solid #4ade80;background:rgba(255,255,255,.08);display:flex;align-items:center;justify-content:center;flex-shrink:0;font-size:38px;font-weight:900;transition:transform .25s ease}
body.sun .arrowBox{background:rgba(0,0,0,.06)}
.distCol{flex:1;min-width:0}
.dist{font-size:34px;font-weight:900;line-height:1;font-variant-numeric:tabular-nums;color:#4ade80}
.sig{display:inline-block;margin-top:3px;background:#fde047;color:#111;font-size:10px;font-weight:900;padding:2px 7px;border-radius:999px}
.lanes{display:flex;align-items:center;gap:5px;margin-top:3px;font-size:11px;font-weight:800;opacity:.92}
.lane{opacity:.3;font-size:13px}.lane.on{opacity:1;color:#4ade80}
.bar{height:7px;border-radius:999px;background:rgba(255,255,255,.16);overflow:hidden}
body.sun .bar{background:rgba(0,0,0,.14)}
.bar>i{display:block;height:100%;width:35%;background:#4ade80;border-radius:999px;transition:width .3s ease}
.card{background:rgba(255,255,255,.11);border-radius:12px;padding:7px 9px}
body.sun .card{background:rgba(0,0,0,.07);border:1px solid rgba(0,0,0,.12)}
.st{font-size:15px;font-weight:800;line-height:1.22;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.nx{font-size:11px;margin-top:2px;opacity:.85;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.nx b{color:#fde047}body.sun .nx b{color:#b91c1c}
.foot{margin-top:auto;display:flex;align-items:center;gap:5px;background:rgba(255,255,255,.11);border-radius:999px;padding:5px 7px}
body.sun .foot{background:rgba(0,0,0,.08)}
.foot.over{background:#b91c1c;color:#fff;border:1.5px solid #fde047}
.p127{width:30px;height:30px;border-radius:50%;background:#fff;border:3px solid #dc2626;color:#111;font-size:12px;font-weight:900;display:flex;align-items:center;justify-content:center;flex-shrink:0}
.spd{flex:1;min-width:0;line-height:1.1}
.spd strong{display:block;font-size:13.5px;font-weight:900}
.spd span{font-size:9.5px;opacity:.82;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;display:block}
.btn{border:none;border-radius:999px;padding:6px 8px;font-size:11px;font-weight:800;background:#b91c1c;color:#fde047;cursor:pointer;flex-shrink:0}
.btn.on{background:#15803d;color:#fff}
body.sun .btn{background:#111827;color:#fde047}
body.sun .btn.on{background:#15803d;color:#fff}
</style>
</head>
<body>
<div class="wrap">
  <div id="rib" class="ribbon">VIỆTĐỒ WATCH ULTRA v8.2 • QCVN 41 &amp; LÀN 3D</div>
  <div id="hero" class="hero" title="Chạm để nghe đọc chỉ đường tiếng Việt">
    <div id="arr" class="arrowBox">↑</div>
    <div class="distCol">
      <div id="dst" class="dist">-- m</div>
      <div id="sig" class="sig" style="display:none">⚡ BẬT XI-NHAN</div>
      <div id="lanes" class="lanes">
        <span id="lL" class="lane">↖</span>
        <span id="lC" class="lane on">↑</span>
        <span id="lR" class="lane">↗</span>
        <span id="cap" style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap">Sẵn sàng nhận từ iPhone</span>
      </div>
    </div>
  </div>
  <div class="bar"><i id="prg"></i></div>
  <div class="card">
    <div id="st" class="st">Mở ViệtĐồ 3D trên iPhone / Fold 6</div>
    <div id="nx" class="nx"><b>Mã đồng bộ:</b> <span id="codeLbl">CHẾ ĐỘ ĐỘC LẬP</span></div>
  </div>
  <div id="ft" class="foot">
    <div id="p127" class="p127">50</div>
    <div class="spd"><strong id="spd">0 km/h</strong><span id="eta">Chạm 🔊/🔋/☀️/🆘 để bật</span></div>
    <button id="ecoBtn" class="btn" type="button" title="Chế độ Đi phượt tiết kiệm pin">🔋</button>
    <button id="voxBtn" class="btn" type="button" title="Đổi 3 cấp giọng nói tiếng Việt">🔊</button>
    <button id="sunBtn" class="btn" type="button" title="Chế độ Nắng gắt">☀️</button>
    <button id="sosBtn" class="btn" type="button" style="background:#dc2626;color:#fff;border:1px solid #fde047" title="Phát tín hiệu SOS cứu hộ trắc địa">🆘</button>
  </div>
</div>
<script>
(function(){
  var q=new URLSearchParams(location.search);
  var code=(q.get('sync')||'').toUpperCase().replace(/[^A-Z0-9]/g,'');
  var sun=false,eco=false,voiceIdx=0,lastSpoken='',pollTimer=null,latestState=null;
  var voiceLevels=['concise','detailed','camera300'];
  var voiceNames={concise:'Ngắn gọn',detailed:'Chi tiết',camera300:'Cam 300m'};
  var $=function(id){return document.getElementById(id)};
  function speakVi(txt){
    if(!txt||!('speechSynthesis' in window))return;
    try{window.speechSynthesis.cancel();var u=new SpeechSynthesisUtterance(txt);u.lang='vi-VN';u.rate=1.04;window.speechSynthesis.speak(u);}catch(e){}
  }
  function fmtDist(m){return m>=1000?(m/1000).toFixed(1)+' km':Math.max(10,Math.round(m/10)*10)+' m';}
  function arrowGlyph(d){return d==='left'?'↰':d==='right'?'↱':d==='uturn'?'↺':'↑';}
  function buildVoiceLine(s,lvl){
    if(!s)return 'ViệtĐồ 3D sẵn sàng dẫn đường.';
    if(s.alertText&&(s.alertLevel==='camera'||s.alertLevel==='danger'))return 'Cảnh báo! '+s.alertText;
    if(lvl==='camera300')return s.alertText?('Cảnh báo! '+s.alertText):('Tốc độ '+s.speedKmh+' ki lô mét trên giờ, giới hạn '+s.speedLimit+'.');
    if(lvl==='concise')return (s.hasGuidance?(fmtDist(s.distMeters)+', '):'')+(s.showSignal?'xi-nhan, ':'')+(s.direction==='left'?'rẽ trái':s.direction==='right'?'rẽ phải':s.direction==='uturn'?'quay đầu':'đi thẳng');
    return (s.hasGuidance?('Còn '+fmtDist(s.distMeters)+', '):'')+(s.laneCaption?(s.laneCaption+', '):'')+(s.street||'')+(s.nextStreet?(', tiếp theo '+s.nextStreet):'')+(s.speedLimit>0?(', giới hạn '+s.speedLimit+' ki lô mét trên giờ.'):'.');
  }
  $('sunBtn').onclick=function(){sun=!sun;document.body.classList.toggle('sun',sun);$('sunBtn').textContent=sun?'🌙':'☀️';};
  $('ecoBtn').onclick=function(){
    eco=!eco;document.body.classList.toggle('eco',eco);$('ecoBtn').classList.toggle('on',eco);
    restartPoll();
    if(latestState)applyState(latestState);
  };
  $('voxBtn').onclick=function(){
    voiceIdx=(voiceIdx+1)%voiceLevels.length;
    var lvl=voiceLevels[voiceIdx];
    $('voxBtn').classList.add('on');
    speakVi('Giọng nói '+voiceNames[lvl]+'. '+buildVoiceLine(latestState,lvl));
    if(latestState)applyState(latestState);
  };
  $('hero').onclick=function(){speakVi(buildVoiceLine(latestState,voiceLevels[voiceIdx]));};
  $('sosBtn').onclick=function(){
    var locTxt=latestState&&latestState.street?latestState.street:'Vị trí GPS';
    var speedTxt=(latestState?(latestState.speedKmh||0):0)+' km/h';
    var msg='🆘 CỨU HỘ KHẨN CẤP (VIỆTĐỒ 3D v8.2):\n- Địa chỉ: '+locTxt+'\n- Tốc độ: '+speedTxt+'\n- Trạng thái: Cần hỗ trợ cứu hộ giao thông khẩn cấp.';
    if(navigator.clipboard&&navigator.clipboard.writeText){navigator.clipboard.writeText(msg).catch(function(){});}
    speakVi('Đã sao chép tin nhắn cứu hộ khẩn cấp.');
    alert('ĐÃ SAO CHÉP TÍN HIỆU CỨU HỘ KHẨN CẤP:\n\n'+msg+'\n\n(Dán vào tin nhắn SMS/Zalo gửi người thân hoặc cứu hộ 114/115)');
  };
  function applyState(s){
    latestState=s;
    if(s.enduranceMode&&!eco){eco=true;document.body.classList.add('eco');$('ecoBtn').classList.add('on');restartPoll();}
    if(s.voiceLevel&&voiceLevels.indexOf(s.voiceLevel)>=0&&!$('voxBtn').classList.contains('on')){voiceIdx=voiceLevels.indexOf(s.voiceLevel);}
    var lvl=voiceLevels[voiceIdx];
    var urgent=s.hasGuidance?(s.distMeters<80?(sun?'#dc2626':'#f87171'):s.distMeters<=250?(sun?'#b45309':'#fde047'):(sun?'#15803d':'#4ade80')):(sun?'#15803d':'#4ade80');
    $('arr').textContent=arrowGlyph(s.direction);
    $('arr').style.color=urgent;$('arr').style.borderColor=urgent;
    $('dst').textContent=s.hasGuidance?fmtDist(s.distMeters):(s.speedKmh+' km/h');
    $('dst').style.color=urgent;
    $('sig').style.display=s.showSignal?'inline-block':'none';
    $('lanes').style.display=s.showSignal?'none':'flex';
    $('lL').className='lane'+(s.direction==='left'||s.direction==='uturn'?' on':'');
    $('lC').className='lane'+(s.direction==='straight'?' on':'');
    $('lR').className='lane'+(s.direction==='right'?' on':'');
    $('cap').textContent=s.laneCaption||'Đi đúng làn đường';
    var pct=s.hasGuidance?Math.max(12,Math.min(100,Math.round((1-Math.min(s.distMeters,320)/320)*100))):22;
    $('prg').style.width=pct+'%';$('prg').style.background=urgent;
    $('st').textContent=s.street||'ViệtĐồ 3D Ultra';
    $('nx').innerHTML=s.nextStreet?('<b>Tiếp:</b> '+s.nextStreet):('<b>Giọng:</b> '+voiceNames[lvl]+(eco?' • 🔋 Phượt':''));
    $('p127').textContent=s.speedLimit>0?s.speedLimit:(s.mode==='bicycle'?'ĐẠP':'BỘ');
    $('spd').textContent=(s.speedKmh||0)+' km/h';
    $('eta').textContent=s.etaText||('P.127: '+(s.speedLimit||50)+' • '+voiceNames[lvl]);
    $('ft').className='foot'+(s.isOverspeed?' over':'');
    var r=$('rib');
    var rCls=s.alertLevel||(eco?'eco':'');
    r.className='ribbon'+(rCls?(' '+rCls):'');
    r.textContent=s.alertText||(eco?('🔋 PHƯỢT TIẾT KIỆM PIN • '+voiceNames[lvl].toUpperCase()):('VIỆTĐỒ ULTRA v8.2 • '+(code?('MÃ '+code):voiceNames[lvl].toUpperCase())));
    if($('voxBtn').classList.contains('on')&&s.alertText&&(s.alertLevel==='camera'||s.alertLevel==='danger')&&lastSpoken!==s.alertText){
      lastSpoken=s.alertText;speakVi('Cảnh báo! '+s.alertText);
    }
  }
  function poll(){
    if(!code)return;
    fetch('/api/watch-bridge/'+code,{cache:'no-store'}).then(function(r){return r.json()}).then(function(d){
      if(d&&d.connected)applyState(d);
    }).catch(function(){});
  }
  function restartPoll(){
    if(pollTimer)clearInterval(pollTimer);
    if(code)pollTimer=setInterval(poll,eco?4500:1800);
  }
  if(code){
    $('codeLbl').textContent=code;
    poll();restartPoll();
  }else if(navigator.geolocation){
    navigator.geolocation.watchPosition(function(p){
      var kmh=p.coords.speed>0?Math.round(p.coords.speed*3.6):0;
      applyState({hasGuidance:false,direction:'straight',distMeters:0,speedKmh:kmh,speedLimit:50,street:'Định vị GPS độc lập',laneCaption:'Tọa độ '+p.coords.latitude.toFixed(4)+', '+p.coords.longitude.toFixed(4),etaText:'Mở ?sync=MÃ từ iPhone để đồng bộ',alertText:'GPS TRỰC TIẾP • VIỆTĐỒ v8.2'});
    },function(){},{enableHighAccuracy:!eco,maximumAge:eco?5000:2000});
  }
})();
</script>
</body>
</html>`);
});

const distDir = path.join(__dirname, 'dist');
const publicDir = path.join(__dirname, 'public');

const staticOptions = {
  setHeaders: (res, filePath) => {
    if (filePath.endsWith('.mjs')) {
      res.setHeader('Content-Type', 'application/javascript; charset=utf-8');
      res.setHeader('Cache-Control', 'public, max-age=86400');
    } else if (filePath.endsWith('sw.js') || filePath.endsWith('index.html')) {
      res.setHeader('Cache-Control', 'no-cache, no-store, must-revalidate');
    }
  },
};

app.use(express.static(distDir, staticOptions));
app.use(express.static(publicDir, staticOptions));

app.use((req, res, next) => {
  if ((req.method !== 'GET' && req.method !== 'HEAD') || req.path.startsWith('/api/')) return next();
  const distIndex = path.join(distDir, 'index.html');
  if (!fs.existsSync(distIndex)) {
    return res.status(503).send('Ứng dụng đang cập nhật bản build production, vui lòng tải lại sau ít giây.');
  }
  res.setHeader('Cache-Control', 'no-cache, no-store, must-revalidate');
  return res.sendFile(distIndex, (err) => err && next());
});

const portArg = process.argv.find((a) => a.startsWith('--port='))?.split('=')[1];
const port = Number(process.env.PORT || portArg) || 8080;
const host = process.env.K_SERVICE ? '0.0.0.0' : '127.0.0.1';
app.listen(port, host, () => {
  console.log(`VietDo G-Nav listening on http://localhost:${port}`);
});
