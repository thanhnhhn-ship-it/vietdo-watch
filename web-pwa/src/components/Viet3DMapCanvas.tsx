import React, { useEffect, useRef, useState } from 'react';
import * as maplibregl from 'maplibre-gl';
import type { StyleSpecification } from 'maplibre-gl';
import 'maplibre-gl/dist/maplibre-gl.css';
import {
  SOVEREIGNTY_LABELS,
  type AppSettings,
  type ComputedRoute,
  type LatLng,
  type PlaceItem,
  type RoadAlertItem,
} from '../types';
import { getTrafficSignMarkerHtml } from './VietnamTrafficSigns';
import { OsmMapCanvas } from './OsmMapCanvas';

// Đảm bảo MapLibre GL v6 worker luôn nạp đúng tệp JS (giải mã tòa nhà 3D nổi khối & địa hình 3D DEM)
maplibregl.setWorkerUrl('/maplibre-gl-worker.mjs');

interface Viet3DMapCanvasProps {
  center: LatLng;
  zoom: number;
  bearing: number;
  cameraTick: number;
  tileVersion: number;
  settings: AppSettings;
  isNavigating: boolean;
  userLocation: LatLng | null;
  gpsAccuracyMeters: number | null;
  places: PlaceItem[];
  roadAlerts: RoadAlertItem[];
  selectedPlace: PlaceItem | null;
  homePlace: PlaceItem | null;
  workPlace: PlaceItem | null;
  activeRoute: ComputedRoute | null;
  isApproachingJunction?: boolean;
  targetManeuverPoint?: LatLng | null;
  onSelectPlace: (place: PlaceItem) => void;
  onTapCoordinate: (coord: LatLng) => void;
  onCameraChange: (coord: LatLng, zoom: number, bearing: number, pitch: number) => void;
}

function appendCacheBust(url: string, tileVersion: number): string {
  if (tileVersion <= 0) return url;
  return `${url}${url.includes('?') ? '&' : '?'}rt=${tileVersion}`;
}

function checkWebGLSupport(): boolean {
  try {
    const canvas = document.createElement('canvas');
    const gl =
      canvas.getContext('webgl2', { failIfMajorPerformanceCaveat: false }) ||
      canvas.getContext('webgl', { failIfMajorPerformanceCaveat: false });
    return Boolean(gl);
  } catch {
    return false;
  }
}

function buildViet3DStyle(settings: AppSettings, tileVersion: number): StyleSpecification {
  const engine = settings.mapEngine;
  const isNight = engine === 'osm_dark' || settings.vietTheme === 'pho_co_oled';
  const isJade = settings.vietTheme === 'ngoc_bich';

  const sources: StyleSpecification['sources'] = {
    'openfreemap-3d': {
      type: 'vector',
      url: 'https://tiles.openfreemap.org/planet',
    },
    'vn-terrain-dem': {
      type: 'raster-dem',
      tiles: ['https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png'],
      tileSize: 256,
      maxzoom: 14,
      encoding: 'terrarium',
    },
  };

  const layers: StyleSpecification['layers'] = [
    {
      id: 'vn-bg',
      type: 'background',
      paint: {
        'background-color':
          engine === 'osm_dark'
            ? '#0b0e14'
            : engine === 'satellite'
              ? '#111917'
              : '#ede6d6',
      },
    },
  ];

  if (engine === 'satellite') {
    sources['esri-30cm'] = {
      type: 'raster',
      tiles: [
        appendCacheBust(
          'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
          tileVersion
        ),
      ],
      tileSize: 256,
      maxzoom: 19,
    };
    sources['sentinel-fusion-2026'] = {
      type: 'raster',
      tiles: [appendCacheBust('/api/sentinel-tile/{z}/{x}/{y}.webp', tileVersion)],
      tileSize: 512,
      minzoom: 11,
      maxzoom: 16,
    };
    sources['arcgis-roads'] = {
      type: 'raster',
      tiles: [
        appendCacheBust(
          'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Transportation/MapServer/tile/{z}/{y}/{x}',
          tileVersion
        ),
      ],
      tileSize: 256,
      maxzoom: 17,
    };
    sources['arcgis-labels'] = {
      type: 'raster',
      tiles: [
        appendCacheBust(
          'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
          tileVersion
        ),
      ],
      tileSize: 256,
      maxzoom: 17,
    };

    layers.push(
      {
        id: 'layer-esri-30cm',
        type: 'raster',
        source: 'esri-30cm',
        paint: {
          'raster-saturation': 0.08,
          'raster-contrast': 0.06,
        },
      },
      {
        id: 'layer-sentinel-fusion',
        type: 'raster',
        source: 'sentinel-fusion-2026',
        minzoom: 11,
        paint: {
          'raster-opacity': 1,
          'raster-fade-duration': 180,
        },
      },
      {
        id: 'layer-arcgis-roads',
        type: 'raster',
        source: 'arcgis-roads',
        paint: { 'raster-opacity': 0.72 },
      }
    );
  } else if (engine === 'topo') {
    sources['vn-topo'] = {
      type: 'raster',
      tiles: [appendCacheBust('https://tile.opentopomap.org/{z}/{x}/{y}.png', tileVersion)],
      tileSize: 256,
      maxzoom: 17,
    };
    layers.push({
      id: 'layer-vn-topo',
      type: 'raster',
      source: 'vn-topo',
      paint: { 'raster-contrast': 0.08 },
    });
  } else if (engine === 'osm_dark') {
    sources['vn-dark-base'] = {
      type: 'raster',
      tiles: [
        appendCacheBust(
          'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Base/MapServer/tile/{z}/{y}/{x}',
          tileVersion
        ),
      ],
      tileSize: 256,
      maxzoom: 16,
    };
    sources['vn-dark-roads'] = {
      type: 'raster',
      tiles: [
        appendCacheBust(
          'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Transportation/MapServer/tile/{z}/{y}/{x}',
          tileVersion
        ),
      ],
      tileSize: 256,
      maxzoom: 17,
    };
    sources['vn-dark-labels'] = {
      type: 'raster',
      tiles: [
        appendCacheBust(
          'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Reference/MapServer/tile/{z}/{y}/{x}',
          tileVersion
        ),
      ],
      tileSize: 256,
      maxzoom: 16,
    };
    layers.push(
      {
        id: 'layer-vn-dark',
        type: 'raster',
        source: 'vn-dark-base',
        paint: { 'raster-brightness-max': 0.88, 'raster-contrast': 0.14 },
      },
      {
        id: 'layer-vn-dark-roads',
        type: 'raster',
        source: 'vn-dark-roads',
        paint: { 'raster-opacity': 0.48 },
      }
    );
  } else {
    // Đường phố Việt Nam 3D (OpenStreetMap 100% miễn phí, không cần API Key, chi tiết từng ngõ phố VN)
    sources['vn-street-base'] = {
      type: 'raster',
      tiles: [appendCacheBust('https://tile.openstreetmap.org/{z}/{x}/{y}.png', tileVersion)],
      tileSize: 256,
      maxzoom: 19,
    };
    layers.push({
      id: 'layer-vn-street',
      type: 'raster',
      source: 'vn-street-base',
      paint: {
        'raster-saturation': 0.04,
        'raster-contrast': 0.04,
      },
    });
  }

  // Đổ bóng địa hình đồi núi 3D mượt mà (đặc biệt ấn tượng ở Đà Lạt, Ba Vì, Sapa, Hải Vân, Hạ Long)
  if (settings.enable3DMode && settings.show3DTerrain && engine !== 'osm_dark') {
    layers.push({
      id: 'vn-hillshade-3d',
      type: 'hillshade',
      source: 'vn-terrain-dem',
      paint: {
        'hillshade-exaggeration': engine === 'topo' ? 0.52 : 0.24,
        'hillshade-shadow-color': '#2b1d14',
        'hillshade-highlight-color': '#fff8e7',
        'hillshade-accent-color': '#c8911e',
      },
    });
  }

  // Lớp Tòa nhà 3D nổi khối thực tế Việt Nam (OpenFreeMap Dec 2026 — đổ bóng ánh nắng 3D sống động)
  if (settings.enable3DMode && settings.show3DBuildings) {
    const buildingColorExpr: maplibregl.ExpressionSpecification =
      engine === 'osm_dark'
        ? [
            'interpolate',
            ['linear'],
            ['coalesce', ['get', 'render_height'], 10],
            0,
            '#1d2330',
            18,
            '#332b24',
            45,
            '#855a1c',
            90,
            '#eab308',
          ]
        : engine === 'satellite'
          ? [
              'interpolate',
              ['linear'],
              ['coalesce', ['get', 'render_height'], 10],
              0,
              '#efe6d5',
              18,
              '#e6cf9f',
              45,
              '#d99b26',
              95,
              '#c81e1e',
            ]
          : isJade
            ? [
                'interpolate',
                ['linear'],
                ['coalesce', ['get', 'render_height'], 10],
                0,
                '#e6f2ef',
                20,
                '#b8ddd6',
                50,
                '#2d9a8c',
                100,
                '#d99b26',
              ]
            : [
                'interpolate',
                ['linear'],
                ['coalesce', ['get', 'render_height'], 10],
                0,
                '#f3eadb',
                18,
                '#e7d2b2',
                45,
                '#d89b2d',
                95,
                '#b91c1c',
              ];

    layers.push({
      id: 'vn-3d-buildings',
      source: 'openfreemap-3d',
      'source-layer': 'building',
      type: 'fill-extrusion',
      minzoom: 13,
      filter: ['!=', ['get', 'hide_3d'], true],
      paint: {
        'fill-extrusion-color': buildingColorExpr,
        'fill-extrusion-height': [
          'interpolate',
          ['linear'],
          ['zoom'],
          13,
          0,
          13.6,
          ['max', ['coalesce', ['get', 'render_height'], 9], 7],
        ],
        'fill-extrusion-base': ['coalesce', ['get', 'render_min_height'], 0],
        'fill-extrusion-opacity':
          engine === 'satellite' ? 0.52 : engine === 'osm_dark' ? 0.9 : 0.86,
        'fill-extrusion-vertical-gradient': true,
        'fill-extrusion-ambient-occlusion-ground-intensity': 0.65,
        'fill-extrusion-ambient-occlusion-ground-radius': 4.5,
        'fill-extrusion-ambient-occlusion-wall-intensity': 0.35,
      } as any,
    });
  }

  // Đặt lớp tên đường & địa danh Việt Nam nổi phía trên tòa nhà 3D ở chế độ Vệ tinh và Ban đêm OLED
  if (engine === 'satellite') {
    layers.push({
      id: 'layer-arcgis-labels',
      type: 'raster',
      source: 'arcgis-labels',
      paint: { 'raster-opacity': 0.98 },
    });
  } else if (engine === 'osm_dark') {
    layers.push({
      id: 'layer-vn-dark-labels',
      type: 'raster',
      source: 'vn-dark-labels',
      paint: { 'raster-opacity': 0.95 },
    });
  }

  // Bầu trời 3D & ánh sáng chân trời mang sắc thái Việt Nam
  const skySpec: StyleSpecification['sky'] = isNight
    ? {
        'sky-color': '#090d16',
        'sky-horizon-blend': 0.55,
        'horizon-color': '#2b1f14',
        'horizon-fog-blend': 0.6,
        'fog-color': '#141720',
        'fog-ground-blend': 0.72,
      }
    : isJade
      ? {
          'sky-color': '#52a7b8',
          'sky-horizon-blend': 0.5,
          'horizon-color': '#d7f2ee',
          'horizon-fog-blend': 0.45,
          'fog-color': '#e4f6f3',
          'fog-ground-blend': 0.65,
        }
      : {
          'sky-color': '#5d95c9',
          'sky-horizon-blend': 0.48,
          'horizon-color': '#f9e9c8',
          'horizon-fog-blend': 0.42,
          'fog-color': '#f7eedb',
          'fog-ground-blend': 0.62,
        };

  return {
    version: 8,
    sources,
    layers,
    light: {
      anchor: 'viewport',
      color: isNight ? '#ffd28a' : '#fff8ed',
      intensity: isNight ? 0.52 : 0.46,
      position: isNight ? [1.15, 215, 35] : [1.25, 205, 42],
    },
    sky: settings.enable3DMode ? skySpec : undefined,
    terrain:
      settings.enable3DMode && settings.show3DTerrain
        ? {
            source: 'vn-terrain-dem',
            exaggeration: engine === 'topo' ? 1.65 : 1.25,
          }
        : undefined,
  };
}

export const Viet3DMapCanvas: React.FC<Viet3DMapCanvasProps> = (props) => {
  const [webglOk, setWebglOk] = useState<boolean>(() => checkWebGLSupport());
  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<maplibregl.Map | null>(null);
  const markersRef = useRef<maplibregl.Marker[]>([]);
  const lastFittedRouteIdRef = useRef<string | null>(null);
  const isProgrammaticMoveRef = useRef<boolean>(false);

  const callbacksRef = useRef({
    onSelectPlace: props.onSelectPlace,
    onTapCoordinate: props.onTapCoordinate,
    onCameraChange: props.onCameraChange,
  });
  callbacksRef.current = {
    onSelectPlace: props.onSelectPlace,
    onTapCoordinate: props.onTapCoordinate,
    onCameraChange: props.onCameraChange,
  };

  const targetPitch = props.settings.enable3DMode
    ? props.isNavigating
      ? props.isApproachingJunction
        ? 67
        : Math.max(props.settings.pitch3DDegrees, 64)
      : props.settings.pitch3DDegrees
    : 0;

  // Khởi tạo động cơ MapLibre GL 3D
  useEffect(() => {
    if (!webglOk || !containerRef.current || mapRef.current) return;

    try {
      const map = new maplibregl.Map({
        container: containerRef.current,
        style: buildViet3DStyle(props.settings, props.tileVersion),
        center: [props.center.lng, props.center.lat],
        zoom: Math.max(4, Math.min(18.5, props.zoom)),
        pitch: targetPitch,
        bearing: props.bearing,
        maxPitch: 75,
        attributionControl: false,
        pitchWithRotate: true,
        dragRotate: true,
        touchPitch: true,
        fadeDuration: 150,
      });

      map.on('error', (ev: any) => {
        const msg = String((ev as { error?: { message?: string } })?.error?.message || '');
        if (/webgl|context/i.test(msg)) {
          setWebglOk(false);
        }
      });

      map.on('click', (e: any) => {
        callbacksRef.current.onTapCoordinate({ lat: e.lngLat.lat, lng: e.lngLat.lng });
      });

      map.on('moveend', () => {
        if (isProgrammaticMoveRef.current) {
          isProgrammaticMoveRef.current = false;
          return;
        }
        const c = map.getCenter();
        callbacksRef.current.onCameraChange(
          { lat: c.lat, lng: c.lng },
          map.getZoom(),
          map.getBearing(),
          map.getPitch()
        );
      });

      mapRef.current = map;
      return () => {
        markersRef.current.forEach((m) => m.remove());
        markersRef.current = [];
        map.remove();
        mapRef.current = null;
      };
    } catch {
      setWebglOk(false);
      return undefined;
    }
  }, [webglOk]);

  // Cập nhật style 3D khi đổi lớp bản đồ, giao diện, bật/tắt 3D buildings / terrain hoặc cập nhật tiles
  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    map.setStyle(buildViet3DStyle(props.settings, props.tileVersion), { diff: false });
  }, [
    props.settings.mapEngine,
    props.settings.vietTheme,
    props.settings.enable3DMode,
    props.settings.show3DBuildings,
    props.settings.show3DTerrain,
    props.tileVersion,
  ]);

  // Mượt mà nghiêng camera 3D <-> 2D hoặc chế độ buồng lái dẫn đường
  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    map.easeTo({
      pitch: targetPitch,
      duration: 520,
      essential: true,
    });
  }, [targetPitch]);

  // Di chuyển camera mượt khi bấm nút GPS, tìm địa chỉ, xoay la bàn hoặc phóng to/thu nhỏ
  useEffect(() => {
    const map = mapRef.current;
    if (!map || props.cameraTick === 0) return;
    isProgrammaticMoveRef.current = true;
    map.easeTo({
      center: [props.center.lng, props.center.lat],
      zoom: Math.max(4, Math.min(18.5, props.zoom)),
      bearing: props.bearing,
      pitch: targetPitch,
      duration: 580,
      essential: true,
    });
  }, [props.cameraTick]);

  // Vẽ tuyến đường dẫn đường 3D bản sắc Việt (Sơn Mài Đỏ Son – Vàng Kim / Ngọc Bích)
  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;

    const syncRoute = () => {
      const sourceId = 'vn-active-route';
      const haloLayerId = 'vn-active-route-halo';
      const coreLayerId = 'vn-active-route-core';

      if (map.getLayer(coreLayerId)) map.removeLayer(coreLayerId);
      if (map.getLayer(haloLayerId)) map.removeLayer(haloLayerId);
      if (map.getSource(sourceId)) map.removeSource(sourceId);

      const route = props.activeRoute;
      if (!route || route.polyline.length < 2) return;

      const coords = route.polyline.map((p) => [p.lng, p.lat]);
      const mainColor =
        props.settings.vietTheme === 'ngoc_bich'
          ? '#0f766e'
          : props.settings.vietTheme === 'pho_co_oled'
            ? '#f59e0b'
            : '#c81e1e';
      const haloColor = props.settings.vietTheme === 'pho_co_oled' ? '#fef08a' : '#f4c430';

      map.addSource(sourceId, {
        type: 'geojson',
        data: {
          type: 'Feature',
          properties: {},
          geometry: { type: 'LineString', coordinates: coords },
        },
      });

      map.addLayer({
        id: haloLayerId,
        type: 'line',
        source: sourceId,
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: {
          'line-color': haloColor,
          'line-width': ['interpolate', ['linear'], ['zoom'], 10, 7, 16, 13],
          'line-opacity': 0.52,
          'line-blur': 1.5,
        },
      });

      map.addLayer({
        id: coreLayerId,
        type: 'line',
        source: sourceId,
        layout: { 'line-cap': 'round', 'line-join': 'round' },
        paint: {
          'line-color': mainColor,
          'line-width': ['interpolate', ['linear'], ['zoom'], 10, 4, 16, 7],
          'line-opacity': 0.98,
        },
      });

      if (lastFittedRouteIdRef.current !== route.id) {
        lastFittedRouteIdRef.current = route.id;
        const bounds = new maplibregl.LngLatBounds();
        coords.forEach(([lng, lat]) => bounds.extend([lng, lat]));
        isProgrammaticMoveRef.current = true;
        map.fitBounds(bounds, {
          padding: { top: 120, right: 44, bottom: 265, left: 44 },
          pitch: props.settings.enable3DMode ? Math.min(targetPitch, 50) : 0,
          duration: 650,
        });
      }
    };

    if (map.isStyleLoaded()) {
      syncRoute();
    }
    map.on('style.load', syncRoute);
    return () => {
      map.off('style.load', syncRoute);
    };
  }, [props.activeRoute, props.settings.vietTheme, props.settings.enable3DMode, props.settings.mapEngine]);

  // Đồng bộ toàn bộ marker 3D: Chủ quyền Hoàng Sa - Trường Sa, Biển báo QCVN 41, Nhà/Cơ quan, Điểm chọn & GPS
  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;

    markersRef.current.forEach((m) => m.remove());
    markersRef.current = [];

    const addHtmlMarker = (
      lngLat: [number, number],
      html: string,
      opts?: {
        onClick?: () => void;
        popupHtml?: string;
        pointerNone?: boolean;
      }
    ) => {
      const el = document.createElement('div');
      el.className = 'vn-3d-marker-host';
      if (opts?.pointerNone) el.style.pointerEvents = 'none';
      el.innerHTML = html;
      if (opts?.onClick) {
        el.addEventListener('click', (ev) => {
          ev.stopPropagation();
          opts.onClick?.();
        });
      }
      const marker = new maplibregl.Marker({ element: el, anchor: 'center' }).setLngLat(lngLat);
      if (opts?.popupHtml) {
        const popup = new maplibregl.Popup({
          closeButton: false,
          offset: 18,
          className: 'vn-gl-popup',
        }).setHTML(opts.popupHtml);
        marker.setPopup(popup);
      }
      marker.addTo(map);
      markersRef.current.push(marker);
    };

    if (props.settings.showSovereigntyLabels) {
      SOVEREIGNTY_LABELS.forEach((lbl) => {
        const html = lbl.isArchipelago
          ? `<div class="vn-sov-pill vn-sov-gl"><span class="vn-sov-dot"></span>${lbl.title}</div>`
          : `<div class="vn-sea-label vn-sea-gl">${lbl.title}</div>`;
        addHtmlMarker([lbl.lng, lbl.lat], html, { pointerNone: true });
      });
    }

    if (props.settings.showRoadAlerts && props.roadAlerts.length > 0) {
      props.roadAlerts.forEach((alert) => {
        const popupHtml = `
          <div class="vn-sign-popup">
            <div class="vn-sign-popup-head">
              <span class="vn-sign-popup-code">${alert.signCode || 'VN'}</span>
              <strong>${alert.title}</strong>
            </div>
            ${alert.subtitle ? `<div class="vn-sign-popup-sub">${alert.subtitle}</div>` : ''}
          </div>
        `;
        addHtmlMarker([alert.lng, alert.lat], getTrafficSignMarkerHtml(alert), { popupHtml });
      });
    }

    if (props.homePlace) {
      addHtmlMarker(
        [props.homePlace.lng, props.homePlace.lat],
        `<div class="map-pin pin-home pin-3d">N</div>`,
        { onClick: () => callbacksRef.current.onSelectPlace(props.homePlace!) }
      );
    }

    if (props.workPlace) {
      addHtmlMarker(
        [props.workPlace.lng, props.workPlace.lat],
        `<div class="map-pin pin-work pin-3d">C</div>`,
        { onClick: () => callbacksRef.current.onSelectPlace(props.workPlace!) }
      );
    }

    props.places
      .filter((p) => p.id !== props.selectedPlace?.id)
      .forEach((place) => {
        addHtmlMarker([place.lng, place.lat], `<div class="map-pin pin-poi pin-3d-sm"></div>`, {
          onClick: () => callbacksRef.current.onSelectPlace(place),
        });
      });

    if (props.selectedPlace) {
      addHtmlMarker(
        [props.selectedPlace.lng, props.selectedPlace.lat],
        `<div class="vn-3d-drop-pin"><span class="vn-3d-drop-core"></span><span class="vn-3d-drop-shadow"></span></div>`
      );
    }

    if (props.targetManeuverPoint && props.isApproachingJunction) {
      addHtmlMarker(
        [props.targetManeuverPoint.lng, props.targetManeuverPoint.lat],
        `<div class="vn-junction-target-beacon"><span class="vn-junction-ring"></span><span class="vn-junction-core"></span></div>`,
        { pointerNone: true }
      );
    }

    if (props.userLocation) {
      addHtmlMarker(
        [props.userLocation.lng, props.userLocation.lat],
        `<div class="gps-user-dot gps-3d-beacon"><span class="gps-user-pulse"></span><span class="gps-user-core"></span></div>`,
        { pointerNone: true }
      );
    }
  }, [
    props.settings.showSovereigntyLabels,
    props.settings.showRoadAlerts,
    props.roadAlerts,
    props.homePlace,
    props.workPlace,
    props.places,
    props.selectedPlace,
    props.userLocation,
    props.targetManeuverPoint,
    props.isApproachingJunction,
  ]);

  // Dự phòng mượt sang Leaflet 2D nếu thiết bị cũ không có WebGL
  if (!webglOk) {
    return (
      <OsmMapCanvas
        center={props.center}
        zoom={props.zoom}
        cameraTick={props.cameraTick}
        tileVersion={props.tileVersion}
        settings={props.settings}
        userLocation={props.userLocation}
        gpsAccuracyMeters={props.gpsAccuracyMeters}
        places={props.places}
        roadAlerts={props.roadAlerts}
        selectedPlace={props.selectedPlace}
        homePlace={props.homePlace}
        workPlace={props.workPlace}
        activeRoute={props.activeRoute}
        onSelectPlace={props.onSelectPlace}
        onTapCoordinate={props.onTapCoordinate}
        onCameraChange={(c, z) => props.onCameraChange(c, z, 0, 0)}
      />
    );
  }

  return <div ref={containerRef} className="vn-3d-canvas" style={{ width: '100%', height: '100%' }} />;
};
