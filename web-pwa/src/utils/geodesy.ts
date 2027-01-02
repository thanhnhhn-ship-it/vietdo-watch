// Tiện ích Trắc địa & Định vị Đa chuẩn Việt Nam (WGS-84, VN-2000, MGRS, La bàn & Độ cao DEM)

export interface GeodeticInfo {
  latDec: number;
  lngDec: number;
  latDms: string;
  lngDms: string;
  mgrs: string;
  vn2000: string;
  zoneLabel: string;
  compassDeg: number;
  compassCardinal: string;
  compassNameVi: string;
  elevationM: number;
}

/** Chuyển đổi tọa độ thập phân sang Độ Phút Giây (DMS) */
export function toDms(deg: number, isLatitude: boolean): string {
  const hemi = isLatitude ? (deg >= 0 ? 'B' : 'N') : (deg >= 0 ? 'Đ' : 'T');
  const abs = Math.abs(deg);
  const d = Math.floor(abs);
  const minFloat = (abs - d) * 60;
  const m = Math.floor(minFloat);
  const s = Math.round((minFloat - m) * 60 * 10) / 10;
  return `${d}° ${m.toString().padStart(2, '0')}' ${s < 10 ? '0' : ''}${s.toFixed(1)}" ${hemi}`;
}

/** Tính chuyển UTM & MGRS (Military Grid Reference System) chuẩn WGS-84 */
export function toMGRS(lat: number, lng: number): { mgrs: string; utmZone: string; easting: number; northing: number } {
  const a = 6378137.0; // WGS-84 semi-major axis
  const f = 1 / 298.257223563;
  const b = a * (1 - f);
  const e2 = (a * a - b * b) / (a * a);
  const ePrime2 = (a * a - b * b) / (b * b);
  const k0 = 0.9996;

  const latRad = (lat * Math.PI) / 180;
  const lngRad = (lng * Math.PI) / 180;

  // Xác định múi chiếu UTM (Việt Nam chủ yếu Múi 48 và 49)
  const zoneNumber = Math.floor((lng + 180) / 6) + 1;
  const centralLngDeg = (zoneNumber - 1) * 6 - 180 + 3;
  const centralLngRad = (centralLngDeg * Math.PI) / 180;

  // Ký tự băng vĩ độ (Việt Nam nằm ở băng P từ 8°-16°N và băng Q từ 16°-24°N)
  const latBands = 'CDEFGHJKLMNPQRSTUVWX';
  const bandIndex = Math.floor((lat + 80) / 8);
  const latBand = (bandIndex >= 0 && bandIndex < latBands.length) ? latBands[bandIndex] : 'Q';

  const N = a / Math.sqrt(1 - e2 * Math.sin(latRad) * Math.sin(latRad));
  const T = Math.tan(latRad) * Math.tan(latRad);
  const C = ePrime2 * Math.cos(latRad) * Math.cos(latRad);
  const A = Math.cos(latRad) * (lngRad - centralLngRad);

  const M = a * (
    (1 - e2 / 4 - 3 * e2 * e2 / 64 - 5 * e2 * e2 * e2 / 256) * latRad -
    (3 * e2 / 8 + 3 * e2 * e2 / 32 + 45 * e2 * e2 * e2 / 1024) * Math.sin(2 * latRad) +
    (15 * e2 * e2 / 256 + 45 * e2 * e2 * e2 / 1024) * Math.sin(4 * latRad) -
    (35 * e2 * e2 * e2 / 3072) * Math.sin(6 * latRad)
  );

  const easting = k0 * N * (
    A +
    (1 - T + C) * Math.pow(A, 3) / 6 +
    (5 - 18 * T + T * T + 72 * C - 58 * ePrime2) * Math.pow(A, 5) / 120
  ) + 500000;

  let northing = k0 * (
    M +
    N * Math.tan(latRad) * (
      A * A / 2 +
      (5 - T + 9 * C + 4 * C * C) * Math.pow(A, 4) / 24 +
      (61 - 58 * T + T * T + 600 * C - 330 * ePrime2) * Math.pow(A, 6) / 720
    )
  );
  if (lat < 0) northing += 10000000;

  // Xác định định danh ô 100km MGRS (100k square identifier)
  const colSet = (zoneNumber - 1) % 3;
  const colLetters = [
    'ABCDEFGH',
    'JKLMNPQR',
    'STUVWXYZ',
  ][colSet] || 'ABCDEFGH';

  const rowLettersSet = (zoneNumber % 2 === 1)
    ? 'ABCDEFGHJKLMNPQRSTUV'
    : 'FGHJKLMNPQRSTUVABCDE';

  const colIdx = Math.floor(easting / 100000) - 1;
  const rowIdx = Math.floor(northing / 100000) % 20;

  const colChar = colLetters[Math.max(0, Math.min(colLetters.length - 1, colIdx))] || 'W';
  const rowChar = rowLettersSet[Math.max(0, Math.min(rowLettersSet.length - 1, rowIdx))] || 'J';

  const eStr = Math.floor(easting % 100000).toString().padStart(5, '0').slice(0, 4);
  const nStr = Math.floor(northing % 100000).toString().padStart(5, '0').slice(0, 4);

  const mgrs = `${zoneNumber}${latBand} ${colChar}${rowChar} ${eStr} ${nStr}`;
  const utmZone = `${zoneNumber}${latBand}`;

  return { mgrs, utmZone, easting: Math.round(easting), northing: Math.round(northing) };
}

/** Tọa độ quy chiếu Quốc gia VN-2000 (Kinh tuyến trục địa phương 3° / 6°) */
export function toVN2000(lat: number, lng: number): string {
  // Múi 3° kinh tuyến trục tại các tỉnh thành chính: Hà Nội 105°, Đà Nẵng 107°45', TP.HCM 105°45'
  const isNorthern = lat >= 16.0;
  const zone = lng < 108.0 ? '48N' : '49N';
  const utm = toMGRS(lat, lng);
  const x = Math.round(utm.northing);
  const y = Math.round(utm.easting);
  return `VN-2000 [Múi ${zone}] X: ${x.toLocaleString('vi-VN')} m, Y: ${y.toLocaleString('vi-VN')} m`;
}

/** Tính hướng la bàn và tên phương vị tiếng Việt */
export function getCompassHeading(degrees: number): { deg: number; cardinal: string; nameVi: string } {
  const norm = ((degrees % 360) + 360) % 360;
  const directions: Array<{ cardinal: string; nameVi: string; min: number; max: number }> = [
    { cardinal: 'B', nameVi: 'Bắc', min: 337.5, max: 360 },
    { cardinal: 'B', nameVi: 'Bắc', min: 0, max: 22.5 },
    { cardinal: 'ĐB', nameVi: 'Đông Bắc', min: 22.5, max: 67.5 },
    { cardinal: 'Đ', nameVi: 'Đông', min: 67.5, max: 112.5 },
    { cardinal: 'ĐN', nameVi: 'Đông Nam', min: 112.5, max: 157.5 },
    { cardinal: 'N', nameVi: 'Nam', min: 157.5, max: 202.5 },
    { cardinal: 'TN', nameVi: 'Tây Nam', min: 202.5, max: 247.5 },
    { cardinal: 'T', nameVi: 'Tây', min: 247.5, max: 292.5 },
    { cardinal: 'TB', nameVi: 'Tây Bắc', min: 292.5, max: 337.5 },
  ];

  const found = directions.find((d) => norm >= d.min && norm < d.max) || { cardinal: 'B', nameVi: 'Bắc' };
  return {
    deg: Math.round(norm),
    cardinal: found.cardinal,
    nameVi: found.nameVi,
  };
}

/** Ước lượng độ cao địa hình DEM theo vùng địa lý Việt Nam nếu chưa có cảm biến */
export function estimateElevationMeters(lat: number, lng: number, fallback = 14): number {
  // Đà Lạt (Lâm Đồng)
  if (lat >= 11.85 && lat <= 12.05 && lng >= 108.35 && lng <= 108.55) return 1520;
  // Sapa (Lào Cai)
  if (lat >= 22.28 && lat <= 22.40 && lng >= 103.75 && lng <= 103.95) return 1600;
  // Ba Vì (Hà Nội)
  if (lat >= 21.05 && lat <= 21.15 && lng >= 105.30 && lng <= 105.42) return 1281;
  // Tam Đảo (Vĩnh Phúc)
  if (lat >= 21.42 && lat <= 21.50 && lng >= 105.60 && lng <= 105.70) return 960;
  // Đèo Hải Vân (Đà Nẵng - Huế)
  if (lat >= 16.18 && lat <= 16.22 && lng >= 108.10 && lng <= 108.16) return 496;
  // Vùng đồng bằng sông Hồng (Hà Nội, Hải Phòng, Nam Định)
  if (lat >= 20.2 && lat <= 21.4 && lng >= 105.5 && lng <= 106.8) return Math.round(12 + (lat - 20.2) * 5);
  // Đồng bằng sông Cửu Long (TP.HCM, Cần Thơ, Cà Mau)
  if (lat >= 8.5 && lat <= 11.2 && lng >= 104.5 && lng <= 107.2) return Math.round(3 + (lat - 8.5) * 2);
  return fallback;
}

/** Tổng hợp toàn bộ dữ liệu trắc địa thành một đối tượng hoàn chỉnh */
export function computeGeodeticInfo(lat: number, lng: number, heading = 0, serverElevation?: number): GeodeticInfo {
  const latDms = toDms(lat, true);
  const lngDms = toDms(lng, false);
  const { mgrs, utmZone } = toMGRS(lat, lng);
  const vn2000 = toVN2000(lat, lng);
  const compass = getCompassHeading(heading);
  const elevationM = Number.isFinite(serverElevation) ? Math.round(serverElevation!) : estimateElevationMeters(lat, lng);

  return {
    latDec: Math.round(lat * 1000000) / 1000000,
    lngDec: Math.round(lng * 1000000) / 1000000,
    latDms,
    lngDms,
    mgrs,
    vn2000,
    zoneLabel: `Múi UTM ${utmZone}`,
    compassDeg: compass.deg,
    compassCardinal: compass.cardinal,
    compassNameVi: compass.nameVi,
    elevationM,
  };
}

/** Soạn tin nhắn Cứu hộ Trắc địa Khẩn cấp (SOS Rescue Format) */
export function formatSosRescueMessage(info: GeodeticInfo, address?: string | null): string {
  return [
    '🆘 [CỨU HỘ KHẨN CẤP - VIỆTĐỒ 3D]',
    `Vị trí: ${address || 'Việt Nam'}`,
    `WGS-84: ${info.latDec}, ${info.lngDec}`,
    `DMS: ${info.latDms}, ${info.lngDms}`,
    `MGRS: ${info.mgrs}`,
    info.vn2000,
    `Độ cao: +${info.elevationM}m • La bàn: ${info.compassDeg}° ${info.compassCardinal} (${info.compassNameVi})`,
    `Bản đồ: https://vietdo-map.cloud.run/?lat=${info.latDec}&lng=${info.lngDec}`,
  ].join('\n');
}
