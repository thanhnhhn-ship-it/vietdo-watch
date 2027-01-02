export type MapEngineMode = 'osm_voyager' | 'osm_dark' | 'satellite' | 'topo' | 'google_maps';
export type GoogleMapStyleType = 'roadmap' | 'satellite' | 'hybrid' | 'terrain';
export type TravelMode = 'motorbike' | 'car' | 'bicycle' | 'walking';
export type RoutingProvider = 'auto_smart' | 'google_routes' | 'valhalla_vn';
export type DistanceUnit = 'metric' | 'imperial';
export type VoiceLanguage = 'vi-VN' | 'en-US';
export type VoiceCoachLevel = 'concise' | 'detailed' | 'camera300';
export type VietThemeId = 'son_mai' | 'ngoc_bich' | 'pho_co_oled';

export interface LatLng {
  lat: number;
  lng: number;
}

export interface LiveWeatherInfo {
  tempC: number;
  rainMm: number;
  windKmh: number;
  visibilityKm: number;
  label: string;
  advisory: string;
  severity: 'good' | 'warn' | 'danger';
}

export type RoadAlertKind =
  | 'camera'
  | 'speed_sign'
  | 'no_motorbike'
  | 'no_bicycle'
  | 'flood'
  | 'traffic_jam'
  | 'construction'
  | 'school_zone'
  | 'traffic_light'
  | 'railway'
  | 'toll'
  | 'barrier';

export interface RoadAlertItem {
  id: string;
  kind: RoadAlertKind;
  signCode: string;
  title: string;
  subtitle?: string;
  speedLimitKmh?: number | null;
  lat: number;
  lng: number;
  isCommunity?: boolean;
  confirmations?: number;
  reportedAt?: string;
}

export interface RouteCorridorSummary {
  totalAlerts: number;
  cameras: number;
  tolls: number;
  noMotorbike: number;
  noBicycle: number;
  hazards: number;
  communityCount: number;
  scannedAt: string;
}

export interface RoadSpeedIntel {
  roadName: string;
  roadClass: string;
  roadClassLabel: string;
  speedLimitKmh: number;
  motorbikeLimitKmh: number;
  carLimitKmh: number;
  isExplicitTag: boolean;
  isExpressway: boolean;
  isUrbanArea: boolean;
  oneway: boolean;
  lanes: number | null;
  source: 'osm_tag' | 'osm_class' | 'vn_rule';
}

export interface SatelliteMetaInfo {
  sentinelReady: boolean;
  sentinelCaptureDate: string | null;
  sentinelCloudPct: number | null;
  sentinelItemId: string | null;
}

export interface LiveSyncSnapshot {
  syncedAt: string;
  tileVersion: number;
  currentAddress: string | null;
  weather: LiveWeatherInfo | null;
  roadAlerts: RoadAlertItem[];
  roadIntel?: RoadSpeedIntel | null;
  satellite?: SatelliteMetaInfo | null;
}

export interface PlaceItem {
  id: string;
  name: string;
  category: string;
  address: string;
  lat: number;
  lng: number;
}

export interface AutocompletePrediction {
  id: string;
  provider: 'google' | 'arcgis';
  placeId?: string;
  magicKey?: string;
  fullText: string;
  primaryText: string;
  secondaryText: string;
  distanceMeters?: number;
  isExactAddress?: boolean;
}

export interface RouteStepItem {
  id: string;
  instruction: string;
  distanceMeters: number;
  durationSeconds: number;
  maneuver: string;
  lat: number;
  lng: number;
}

export interface ComputedRoute {
  id: string;
  destination: PlaceItem;
  mode: TravelMode;
  totalDistanceMeters: number;
  totalDurationSeconds: number;
  polyline: LatLng[];
  steps: RouteStepItem[];
  providerName: string;
  hasBetaModeWarning: boolean;
}

export interface AppSettings {
  vietTheme: VietThemeId;
  driverName: string;
  vehiclePlate: string;
  mapEngine: MapEngineMode;
  googleMapsApiKey: string;
  googleMapsMapId: string;
  googleMapType: GoogleMapStyleType;
  vietmapApiKey: string;
  maptilerApiKey: string;
  showTrafficLayer: boolean;
  showSovereigntyLabels: boolean;
  showRoadAlerts: boolean;
  enable3DMode: boolean;
  show3DBuildings: boolean;
  show3DTerrain: boolean;
  pitch3DDegrees: number;
  showSpeedHud: boolean;
  showTrafficSignsHud: boolean;
  speedVoiceWarningEnabled: boolean;
  speedToleranceKmh: number;
  showWeatherStrip: boolean;
  autoRefreshMinutes: number;
  defaultTravelMode: TravelMode;
  routingProvider: RoutingProvider;
  trafficAwareRouting: boolean;
  avoidHighways: boolean;
  avoidTolls: boolean;
  avoidFerries: boolean;
  distanceUnit: DistanceUnit;
  autoRerouteEnabled: boolean;
  rerouteThresholdMeters: number;
  keepScreenAwake: boolean;
  enduranceBatteryMode: boolean;
  voiceGuidanceEnabled: boolean;
  voiceCoachLevel: VoiceCoachLevel;
  voiceLanguage: VoiceLanguage;
  voiceSpeechRate: number;
  announceDistanceThresholds: boolean;
  valhallaBaseUrl: string;
}

export const DEFAULT_SETTINGS: AppSettings = {
  vietTheme: 'son_mai',
  driverName: '',
  vehiclePlate: '',
  mapEngine: 'satellite',
  googleMapsApiKey: '',
  googleMapsMapId: 'DEMO_MAP_ID',
  googleMapType: 'hybrid',
  vietmapApiKey: '',
  maptilerApiKey: '',
  showTrafficLayer: true,
  showSovereigntyLabels: true,
  showRoadAlerts: true,
  enable3DMode: true,
  show3DBuildings: true,
  show3DTerrain: true,
  pitch3DDegrees: 62,
  showSpeedHud: true,
  showTrafficSignsHud: true,
  speedVoiceWarningEnabled: true,
  speedToleranceKmh: 3,
  showWeatherStrip: true,
  autoRefreshMinutes: 5,
  defaultTravelMode: 'motorbike',
  routingProvider: 'auto_smart',
  trafficAwareRouting: true,
  avoidHighways: false,
  avoidTolls: false,
  avoidFerries: false,
  distanceUnit: 'metric',
  autoRerouteEnabled: true,
  rerouteThresholdMeters: 55,
  keepScreenAwake: true,
  enduranceBatteryMode: false,
  voiceGuidanceEnabled: true,
  voiceCoachLevel: 'concise',
  voiceLanguage: 'vi-VN',
  voiceSpeechRate: 1.04,
  announceDistanceThresholds: true,
  valhallaBaseUrl: 'https://valhalla1.openstreetmap.de',
};

export const DEFAULT_CENTER: LatLng = { lat: 21.028511, lng: 105.854166 };

export const SOVEREIGNTY_LABELS = [
  { id: 'hoang-sa', title: 'Quần đảo Hoàng Sa (Việt Nam)', lat: 16.5333, lng: 111.6167, isArchipelago: true },
  { id: 'truong-sa', title: 'Quần đảo Trường Sa (Việt Nam)', lat: 9.9, lng: 114.2, isArchipelago: true },
  { id: 'bien-dong', title: 'BIỂN ĐÔNG', lat: 13.8, lng: 112.9, isArchipelago: false },
];

export const FEATURED_VIETNAM_PLACES: PlaceItem[] = [
  { id: 'hn-hoankiem', name: 'Hồ Hoàn Kiếm', category: 'Địa danh', address: 'Quận Hoàn Kiếm, Hà Nội', lat: 21.028511, lng: 105.854166 },
  { id: 'hn-noibai', name: 'Sân bay Quốc tế Nội Bài', category: 'Sân bay', address: 'Sóc Sơn, Hà Nội', lat: 21.218715, lng: 105.804171 },
  { id: 'hcm-benthanh', name: 'Chợ Bến Thành', category: 'Địa danh', address: 'Quận 1, TP. Hồ Chí Minh', lat: 10.772461, lng: 106.698055 },
  { id: 'hcm-tsn', name: 'Sân bay Tân Sơn Nhất', category: 'Sân bay', address: 'Tân Bình, TP. Hồ Chí Minh', lat: 10.818463, lng: 106.658825 },
  { id: 'dn-caurong', name: 'Cầu Rồng Đà Nẵng', category: 'Địa danh', address: 'Hải Châu, TP. Đà Nẵng', lat: 16.0611, lng: 108.2277 },
  { id: 'hp-nhahatlon', name: 'Nhà hát lớn Hải Phòng', category: 'Địa danh', address: 'Hồng Bàng, Hải Phòng', lat: 20.8561, lng: 106.6819 },
  { id: 'hue-dainoi', name: 'Đại Nội Huế', category: 'Di tích', address: 'TP. Huế, Thừa Thiên Huế', lat: 16.4698, lng: 107.5784 },
  { id: 'ct-benninhkieu', name: 'Bến Ninh Kiều', category: 'Địa danh', address: 'Ninh Kiều, TP. Cần Thơ', lat: 10.0329, lng: 105.7882 },
];

export const QUICK_CATEGORIES = [
  { id: 'gas', title: 'Cây xăng', googleTypes: ['gas_station'], color: '#f97316' },
  { id: 'ev', title: 'Trạm sạc', googleTypes: ['electric_vehicle_charging_station'], color: '#10b981' },
  { id: 'hospital', title: 'Bệnh viện', googleTypes: ['hospital'], color: '#ef4444' },
  { id: 'cafe', title: 'Cà phê', googleTypes: ['cafe'], color: '#a16207' },
  { id: 'atm', title: 'ATM', googleTypes: ['atm', 'bank'], color: '#06b6d4' },
  { id: 'parking', title: 'Gửi xe', googleTypes: ['parking'], color: '#3b82f6' },
  { id: 'food', title: 'Quán ăn', googleTypes: ['restaurant'], color: '#ec4899' },
];

export function haversineMeters(a: LatLng, b: LatLng): number {
  const R = 6371000;
  const dLat = ((b.lat - a.lat) * Math.PI) / 180;
  const dLng = ((b.lng - a.lng) * Math.PI) / 180;
  const lat1 = (a.lat * Math.PI) / 180;
  const lat2 = (b.lat * Math.PI) / 180;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(lat1) * Math.cos(lat2) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
}

export function formatDistance(meters: number, unit: DistanceUnit): string {
  if (unit === 'imperial') {
    const feet = meters * 3.28084;
    if (feet >= 1000) return `${(meters / 1609.344).toFixed(1)} mi`;
    return `${Math.max(10, Math.round(feet))} ft`;
  }
  if (meters >= 1000) return `${(meters / 1000).toFixed(1)} km`;
  return `${Math.max(1, Math.round(meters))} m`;
}

export function formatDuration(seconds: number): string {
  const mins = Math.max(1, Math.round(seconds / 60));
  if (mins >= 60) return `${Math.floor(mins / 60)}g ${mins % 60}p`;
  return `${mins} phút`;
}

export function decodePolyline(encoded: string, precision: 5 | 6): LatLng[] {
  const factor = Math.pow(10, precision);
  const coords: LatLng[] = [];
  let index = 0;
  let lat = 0;
  let lng = 0;
  while (index < encoded.length) {
    let shift = 0;
    let result = 0;
    let b: number;
    do {
      b = encoded.charCodeAt(index++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20 && index < encoded.length);
    lat += result & 1 ? ~(result >> 1) : result >> 1;

    shift = 0;
    result = 0;
    do {
      b = encoded.charCodeAt(index++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20 && index < encoded.length);
    lng += result & 1 ? ~(result >> 1) : result >> 1;

    coords.push({ lat: lat / factor, lng: lng / factor });
  }
  return coords;
}

export function speakGuidance(text: string, settings: AppSettings, force = false): void {
  if ((!force && !settings.voiceGuidanceEnabled) || !text) return;
  if (typeof window === 'undefined' || !('speechSynthesis' in window)) return;
  try {
    window.speechSynthesis.cancel();
    const utter = new SpeechSynthesisUtterance(text);
    utter.lang = settings.voiceLanguage;
    utter.rate = Math.min(Math.max(settings.voiceSpeechRate, 0.7), 1.4);
    window.speechSynthesis.speak(utter);
  } catch {
    // Ignore browser speech synthesis errors
  }
}
