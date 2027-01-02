import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  Search,
  X,
  Layers,
  LocateFixed,
  Plus,
  Minus,
  Settings,
  Navigation,
  Home,
  Building2,
  Volume2,
  VolumeX,
  RotateCw,
  RefreshCw,
  AlertTriangle,
  ExternalLink,
  Compass,
  Clock,
  MapPin,
  Bike,
  Car,
  Footprints,
  Watch,
  Radio,
  Megaphone,
} from 'lucide-react';
import { GoogleMapCanvas } from './components/GoogleMapCanvas';
import { Viet3DMapCanvas } from './components/Viet3DMapCanvas';
import { SettingsModal } from './components/SettingsModal';
import { Watch3DModal } from './components/Watch3DModal';
import { CockpitHudModal } from './components/CockpitHudModal';
import { CommunityReportModal } from './components/CommunityReportModal';
import {
  DongSonCrestSvg,
  SpeedAndSignsHud,
  JunctionGuidanceCard,
  type NearbySignDisplay,
} from './components/VietnamTrafficSigns';
import {
  DEFAULT_CENTER,
  DEFAULT_SETTINGS,
  FEATURED_VIETNAM_PLACES,
  QUICK_CATEGORIES,
  decodePolyline,
  formatDistance,
  formatDuration,
  haversineMeters,
  speakGuidance,
  type AppSettings,
  type AutocompletePrediction,
  type ComputedRoute,
  type LatLng,
  type LiveSyncSnapshot,
  type PlaceItem,
  type RoadAlertItem,
  type RoadSpeedIntel,
  type RouteCorridorSummary,
  type RouteStepItem,
  type TravelMode,
  type VoiceCoachLevel,
} from './types';
import {
  buildVoiceCoachOverspeedPrompt,
  buildVoiceCoachSafetyAlert,
  buildVoiceCoachTurnPrompt,
  VOICE_COACH_LEVELS,
} from './utils/voiceCoach';

const SETTINGS_STORAGE_KEY = 'vietdo_gnav_settings_v21';
const HOME_STORAGE_KEY = 'vietdo_gnav_home_v21';
const WORK_STORAGE_KEY = 'vietdo_gnav_work_v21';
const PARKED_STORAGE_KEY = 'vietdo_gnav_parked_v60';
const FAVORITES_STORAGE_KEY = 'vietdo_gnav_favorites_v53';
const RECENTS_STORAGE_KEY = 'vietdo_gnav_recents_v21';

function loadJSON<T>(key: string, fallback: T): T {
  try {
    const raw = localStorage.getItem(key);
    if (!raw) return fallback;
    const parsed = { ...fallback, ...JSON.parse(raw) };
    const rec = parsed as unknown as Record<string, unknown>;
    if (rec.mapEngine === 'satellite_live') {
      rec.mapEngine = 'satellite';
    }
    if (rec.mapEngine === 'google_maps' && !String(rec.googleMapsApiKey || '').trim()) {
      rec.mapEngine = 'satellite';
    }
    return parsed;
  } catch {
    return fallback;
  }
}

function loadNullable<T>(key: string): T | null {
  try {
    const raw = localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : null;
  } catch {
    return null;
  }
}

function getGreetingByHour(): string {
  const hour = new Date().getHours();
  if (hour < 11) return 'Chào buổi sáng';
  if (hour < 14) return 'Chào buổi trưa';
  if (hour < 18) return 'Chào buổi chiều';
  return 'Chào buổi tối';
}

export function App() {
  const [settings, setSettings] = useState<AppSettings>(() => loadJSON(SETTINGS_STORAGE_KEY, DEFAULT_SETTINGS));
  const [homePlace, setHomePlace] = useState<PlaceItem | null>(() => loadNullable(HOME_STORAGE_KEY));
  const [workPlace, setWorkPlace] = useState<PlaceItem | null>(() => loadNullable(WORK_STORAGE_KEY));
  const [parkedPlace, setParkedPlace] = useState<PlaceItem | null>(() => loadNullable(PARKED_STORAGE_KEY));
  const [favoritePlaces, setFavoritePlaces] = useState<PlaceItem[]>(
    () => loadNullable<PlaceItem[]>(FAVORITES_STORAGE_KEY) ?? []
  );
  const [recentPlaces, setRecentPlaces] = useState<PlaceItem[]>(() => loadNullable<PlaceItem[]>(RECENTS_STORAGE_KEY) ?? []);

  const [center, setCenter] = useState<LatLng>(DEFAULT_CENTER);
  const [zoom, setZoom] = useState<number>(15.4);
  const [bearing, setBearing] = useState<number>(0);
  const [cameraTick, setCameraTick] = useState<number>(0);

  const [userLocation, setUserLocation] = useState<LatLng | null>(null);
  const [gpsAccuracyMeters, setGpsAccuracyMeters] = useState<number | null>(null);
  const [speedKmh, setSpeedKmh] = useState<number>(0);
  const [simulatedSpeedKmh, setSimulatedSpeedKmh] = useState<number | null>(null);
  const simTimerRef = useRef<number | null>(null);
  const lastSpeedAlertVoiceRef = useRef<number>(0);
  const didAutoCenterRef = useRef(false);

  // Trạng thái cập nhật bản đồ, tốc độ giới hạn & biển báo QCVN 41 thời gian thực
  const [tileVersion, setTileVersion] = useState<number>(0);
  const [liveSync, setLiveSync] = useState<LiveSyncSnapshot | null>(null);
  const [roadIntel, setRoadIntel] = useState<RoadSpeedIntel | null>(null);
  const [roadAlerts, setRoadAlerts] = useState<RoadAlertItem[]>([]);
  const [routeCorridor, setRouteCorridor] = useState<RouteCorridorSummary | null>(null);
  const [isSyncingLive, setIsSyncingLive] = useState<boolean>(false);
  const lastRoadIntelCoordRef = useRef<LatLng | null>(null);

  const [searchText, setSearchText] = useState('');
  const [searchOpen, setSearchOpen] = useState(false);
  const [isSearching, setIsSearching] = useState(false);
  const [isSuggesting, setIsSuggesting] = useState(false);
  const [suggestions, setSuggestions] = useState<AutocompletePrediction[]>([]);
  const [resultPlaces, setResultPlaces] = useState<PlaceItem[]>([]);
  const sessionTokenRef = useRef<string>(crypto.randomUUID());
  const searchInputRef = useRef<HTMLInputElement | null>(null);

  const [selectedPlace, setSelectedPlace] = useState<PlaceItem | null>(null);
  const [travelMode, setTravelMode] = useState<TravelMode>(settings.defaultTravelMode);
  const [activeRoute, setActiveRoute] = useState<ComputedRoute | null>(null);
  const [isRouting, setIsRouting] = useState(false);
  const [alertMessage, setAlertMessage] = useState<string | null>(null);
  const [toast, setToast] = useState<string | null>(null);

  const [showSettings, setShowSettings] = useState(false);
  const [showLayers, setShowLayers] = useState(false);
  const [showWatch3D, setShowWatch3D] = useState(false);
  const [showCockpitHud, setShowCockpitHud] = useState(false);
  const [showReportModal, setShowReportModal] = useState(false);

  // Live navigation state
  const [isNavigating, setIsNavigating] = useState(false);
  const [stepIndex, setStepIndex] = useState(0);
  const [isMuted, setIsMuted] = useState(false);
  const announcedRef = useRef<{ s300: number; s120: number; s35: number }>({ s300: -1, s120: -1, s35: -1 });
  const wakeLockRef = useRef<{ release: () => Promise<void> } | null>(null);
  const lastRerouteRef = useRef<number>(0);

  const effectiveMapsKey = (settings.googleMapsApiKey || import.meta.env.VITE_GOOGLE_MAPS_API_KEY || '').trim();
  const canRenderGoogleMaps = Boolean(effectiveMapsKey) && settings.mapEngine === 'google_maps';

  useEffect(() => {
    localStorage.setItem(SETTINGS_STORAGE_KEY, JSON.stringify(settings));
  }, [settings]);

  // Tập trung ô tìm kiếm ngay khi mở ngăn kéo Tìm kiếm ViệtĐồ
  useEffect(() => {
    if (searchOpen) {
      window.setTimeout(() => searchInputRef.current?.focus(), 80);
    }
  }, [searchOpen]);

  // Cập nhật thông tin tốc độ & biển báo QCVN 41 khi di chuyển hoặc kéo bản đồ > 350m
  useEffect(() => {
    const target = userLocation ?? center;
    const prev = lastRoadIntelCoordRef.current;
    if (prev && haversineMeters(prev, target) < 350) return;

    const timer = window.setTimeout(async () => {
      try {
        lastRoadIntelCoordRef.current = target;
        const resp = await fetch(`/api/road-intel?lat=${target.lat}&lng=${target.lng}`);
        const data = (await resp.json().catch(() => null)) as {
          roadIntel?: RoadSpeedIntel | null;
          roadAlerts?: RoadAlertItem[];
        } | null;
        if (resp.ok && data) {
          if (data.roadIntel) setRoadIntel(data.roadIntel);
          if (Array.isArray(data.roadAlerts)) setRoadAlerts(data.roadAlerts);
        }
      } catch {
        // Giữ dữ liệu hiện có nếu mạng chập chờn
      }
    }, 650);

    return () => window.clearTimeout(timer);
  }, [center.lat, center.lng, userLocation?.lat, userLocation?.lng]);

  const activeSpeedKmh = simulatedSpeedKmh ?? speedKmh;
  const effectiveSpeedLimitKmh =
    travelMode === 'motorbike'
      ? (roadIntel?.motorbikeLimitKmh ?? 50)
      : travelMode === 'walking' || travelMode === 'bicycle'
        ? 0
        : (roadIntel?.carLimitKmh ?? 50);
  const isMotoOnExpressway =
    (travelMode === 'motorbike' || travelMode === 'bicycle') && Boolean(roadIntel?.isExpressway);
  const isOverspeed =
    (travelMode === 'motorbike' || travelMode === 'car') &&
    effectiveSpeedLimitKmh > 0 &&
    activeSpeedKmh > effectiveSpeedLimitKmh + Math.max(0, settings.speedToleranceKmh);

  const lastSafetyAlertIdRef = useRef<string>('');

  // Cảnh báo giọng nói tiếng Việt khi vượt tốc độ theo 3 cấp độ (giới hạn 12 giây/lần để không làm phiền)
  useEffect(() => {
    if (!isOverspeed && !isMotoOnExpressway) return;
    if (!settings.speedVoiceWarningEnabled || isMuted) return;
    const now = Date.now();
    if (now - lastSpeedAlertVoiceRef.current < 12000) return;
    lastSpeedAlertVoiceRef.current = now;
    if (isMotoOnExpressway) {
      speakGuidance(
        travelMode === 'bicycle'
          ? 'Chú ý! Đoạn đường cấm xe đạp và xe thô sơ, vui lòng đi đường gom an toàn.'
          : 'Chú ý! Đường cao tốc cấm xe máy, vui lòng chuyển sang tuyến đường khác.',
        settings,
        true
      );
    } else {
      speakGuidance(
        buildVoiceCoachOverspeedPrompt(activeSpeedKmh, effectiveSpeedLimitKmh, settings.voiceCoachLevel),
        settings,
        true
      );
    }
  }, [isOverspeed, isMotoOnExpressway, activeSpeedKmh, effectiveSpeedLimitKmh, travelMode, settings.voiceCoachLevel]);

  const nearbySigns = useMemo<NearbySignDisplay[]>(() => {
    const refCoord = userLocation ?? center;
    const priorityWeight: Record<RoadAlertItem['kind'], number> = {
      no_motorbike: travelMode === 'motorbike' ? 0.35 : 1.4,
      no_bicycle: travelMode === 'bicycle' ? 0.35 : 1.6,
      camera: travelMode === 'car' || travelMode === 'motorbike' ? 0.5 : 1.5,
      flood: 0.52,
      traffic_jam: travelMode === 'walking' ? 1.5 : 0.58,
      speed_sign: travelMode === 'car' || travelMode === 'motorbike' ? 0.65 : 1.6,
      construction: 0.72,
      railway: 0.75,
      school_zone: 0.8,
      toll: travelMode === 'car' ? 0.6 : 1.5,
      barrier: 0.9,
      traffic_light: travelMode === 'walking' ? 0.65 : 1.15,
    };
    return roadAlerts
      .map((alert) => ({
        alert,
        distanceMeters: haversineMeters(refCoord, { lat: alert.lat, lng: alert.lng }),
      }))
      .filter((x) => x.distanceMeters <= 3500)
      .sort((a, b) => a.distanceMeters * priorityWeight[a.alert.kind] - b.distanceMeters * priorityWeight[b.alert.kind])
      .slice(0, 4);
  }, [roadAlerts, userLocation?.lat, userLocation?.lng, center.lat, center.lng, travelMode]);

  // Cảnh báo giọng nói chủ động trước 300m: Camera AI phạt nguội, Biển tốc độ P.127, Cấm xe máy/đạp, Ngập, Ùn tắc (v8.1)
  useEffect(() => {
    if (!settings.voiceGuidanceEnabled || isMuted || !userLocation) return;
    const allowedKinds: RoadAlertItem['kind'][] =
      settings.voiceCoachLevel === 'camera300'
        ? ['camera', 'speed_sign', 'no_motorbike', 'no_bicycle', 'flood', 'traffic_jam', 'railway', 'school_zone']
        : ['camera', 'no_motorbike', 'no_bicycle', 'flood', 'traffic_jam'];
    const hit = nearbySigns.find((s) => s.distanceMeters <= 320 && allowedKinds.includes(s.alert.kind));
    if (!hit || lastSafetyAlertIdRef.current === hit.alert.id) return;
    lastSafetyAlertIdRef.current = hit.alert.id;
    speakGuidance(
      buildVoiceCoachSafetyAlert(hit.alert, hit.distanceMeters, settings.voiceCoachLevel),
      settings,
      true
    );
  }, [nearbySigns, settings.voiceGuidanceEnabled, settings.voiceCoachLevel, isMuted, userLocation?.lat, userLocation?.lng]);

  function triggerOverspeedSimulation() {
    if (simTimerRef.current) {
      window.clearTimeout(simTimerRef.current);
      simTimerRef.current = null;
    }
    const baseLimit = effectiveSpeedLimitKmh > 0 ? effectiveSpeedLimitKmh : 50;
    const testSpeed = baseLimit + 14;
    lastSpeedAlertVoiceRef.current = 0;
    setSimulatedSpeedKmh(testSpeed);
    showToast(`Mô phỏng cảnh báo: ${testSpeed} km/h (Giới hạn ${baseLimit} km/h)`);
    simTimerRef.current = window.setTimeout(() => {
      setSimulatedSpeedKmh(null);
      simTimerRef.current = null;
    }, 5500);
  }

  useEffect(() => {
    if (homePlace) localStorage.setItem(HOME_STORAGE_KEY, JSON.stringify(homePlace));
    else localStorage.removeItem(HOME_STORAGE_KEY);
  }, [homePlace]);

  useEffect(() => {
    if (workPlace) localStorage.setItem(WORK_STORAGE_KEY, JSON.stringify(workPlace));
    else localStorage.removeItem(WORK_STORAGE_KEY);
  }, [workPlace]);

  useEffect(() => {
    if (parkedPlace) localStorage.setItem(PARKED_STORAGE_KEY, JSON.stringify(parkedPlace));
    else localStorage.removeItem(PARKED_STORAGE_KEY);
  }, [parkedPlace]);

  useEffect(() => {
    localStorage.setItem(FAVORITES_STORAGE_KEY, JSON.stringify(favoritePlaces));
  }, [favoritePlaces]);

  useEffect(() => {
    localStorage.setItem(RECENTS_STORAGE_KEY, JSON.stringify(recentPlaces));
  }, [recentPlaces]);

  // Theo dõi GPS độ chính xác cao trên iPhone / Fold 6 (tự động giảm tải pin khi bật Chế độ Đi phượt)
  useEffect(() => {
    if (!('geolocation' in navigator)) return;
    const watchId = navigator.geolocation.watchPosition(
      (pos) => {
        const next: LatLng = { lat: pos.coords.latitude, lng: pos.coords.longitude };
        setUserLocation(next);
        if (typeof pos.coords.accuracy === 'number' && pos.coords.accuracy > 0) {
          setGpsAccuracyMeters(pos.coords.accuracy);
        }
        if (typeof pos.coords.speed === 'number' && pos.coords.speed >= 0) {
          setSpeedKmh(pos.coords.speed * 3.6);
        }
        if (!didAutoCenterRef.current) {
          didAutoCenterRef.current = true;
          moveCamera(next, 15);
          void syncLiveData(next, false);
        }
      },
      () => {
        // Giữ vị trí mặc định nếu chưa cấp quyền GPS
      },
      {
        enableHighAccuracy: !settings.enduranceBatteryMode || isNavigating,
        maximumAge: settings.enduranceBatteryMode ? 6000 : 2000,
        timeout: settings.enduranceBatteryMode ? 18000 : 12000,
      }
    );
    return () => navigator.geolocation.clearWatch(watchId);
  }, [settings.enduranceBatteryMode, isNavigating]);

  // Tự động đồng bộ dữ liệu thời gian thực ngay khi mở app & theo chu kỳ cài đặt
  useEffect(() => {
    void syncLiveData(userLocation ?? center, false);
  }, []);

  useEffect(() => {
    if (settings.autoRefreshMinutes <= 0) return;
    const effectiveMins = settings.enduranceBatteryMode
      ? Math.max(12, settings.autoRefreshMinutes)
      : settings.autoRefreshMinutes;
    const id = window.setInterval(() => {
      void syncLiveData(userLocation ?? center, false);
    }, effectiveMins * 60 * 1000);
    return () => window.clearInterval(id);
  }, [settings.autoRefreshMinutes, settings.enduranceBatteryMode, userLocation?.lat, userLocation?.lng]);

  async function syncLiveData(targetCoord: LatLng, refreshTiles: boolean): Promise<LiveSyncSnapshot | null> {
    try {
      const refreshParam = refreshTiles ? '&refresh=1' : '';
      const resp = await fetch(`/api/live-sync?lat=${targetCoord.lat}&lng=${targetCoord.lng}${refreshParam}`);
      const data = (await resp.json().catch(() => null)) as LiveSyncSnapshot | null;
      if (resp.ok && data) {
        setLiveSync(data);
        if (data.roadIntel) setRoadIntel(data.roadIntel);
        if (Array.isArray(data.roadAlerts)) setRoadAlerts(data.roadAlerts);
        lastRoadIntelCoordRef.current = targetCoord;
        if (refreshTiles) {
          setTileVersion(data.tileVersion || Date.now());
        }
        return data;
      }
    } catch {
      // Ignore transient network errors during background sync
    }
    return null;
  }

  // Nút 1 chạm: Cập nhật & nâng cấp độ chính xác bản đồ theo thời gian thực!
  async function performRealtimeMapUpgrade() {
    if (isSyncingLive) return;
    setIsSyncingLive(true);
    setAlertMessage(null);

    try {
      // 1. Hiệu chuẩn GPS độ chính xác cao mới nhất (maximumAge = 0)
      let freshCoord: LatLng = userLocation ?? center;
      let freshAcc: number | null = gpsAccuracyMeters;

      if ('geolocation' in navigator) {
        await new Promise<void>((resolve) => {
          navigator.geolocation.getCurrentPosition(
            (pos) => {
              freshCoord = { lat: pos.coords.latitude, lng: pos.coords.longitude };
              freshAcc = typeof pos.coords.accuracy === 'number' ? pos.coords.accuracy : null;
              setUserLocation(freshCoord);
              setGpsAccuracyMeters(freshAcc);
              moveCamera(freshCoord, Math.max(zoom, 15.5));
              resolve();
            },
            () => resolve(),
            { enableHighAccuracy: true, maximumAge: 0, timeout: 5000 }
          );
        });
      }

      // 2. Xóa cache cũ & kiểm tra bản cập nhật PWA mới nhất
      if ('serviceWorker' in navigator) {
        try {
          const reg = await navigator.serviceWorker.getRegistration();
          await reg?.update();
        } catch {
          // Non-fatal
        }
      }

      // 3. Đồng bộ thời tiết mặt đường, ảnh vệ tinh Sentinel-2 2026 mới nhất, địa chỉ thực & làm mới mảnh bản đồ
      const snapshot = await syncLiveData(freshCoord, true);

      // 4. Tính lại lộ trình tối ưu mới nhất nếu đang chọn điểm đến
      if (selectedPlace) {
        await computeRoute(selectedPlace, travelMode, freshCoord);
      }

      const accText = freshAcc ? `GPS ±${Math.round(freshAcc)}m` : 'Bản đồ đã làm mới';
      const weatherText = snapshot?.weather ? ` • ${snapshot.weather.tempC}°C ${snapshot.weather.label}` : '';
      const satDate =
        settings.mapEngine === 'satellite' ? snapshot?.satellite?.sentinelCaptureDate : null;
      const satText = satDate ? ` • Vệ tinh 2026 (${satDate})` : '';
      showToast(`Đã cập nhật trực tiếp: ${accText}${weatherText}${satText}`);
    } finally {
      setIsSyncingLive(false);
    }
  }

  // Gợi ý địa chỉ tức thì ngay khi gõ (hoạt động 100% miễn phí không cần API Key)
  useEffect(() => {
    const trimmed = searchText.trim();
    if (!searchOpen || trimmed.length < 2) {
      setSuggestions([]);
      setIsSuggesting(false);
      return;
    }

    const controller = new AbortController();
    setIsSuggesting(true);

    const timer = window.setTimeout(async () => {
      try {
        const origin = userLocation ?? center;

        if (effectiveMapsKey && settings.mapEngine === 'google_maps') {
          const resp = await fetch('/api/places/autocomplete', {
            method: 'POST',
            signal: controller.signal,
            headers: {
              'Content-Type': 'application/json',
              'X-User-Maps-Key': effectiveMapsKey,
            },
            body: JSON.stringify({
              input: trimmed,
              center: origin,
              sessionToken: sessionTokenRef.current,
              languageCode: settings.voiceLanguage === 'en-US' ? 'en' : 'vi',
            }),
          });
          const data = await resp.json().catch(() => ({}));
          if (resp.ok && Array.isArray(data?.suggestions) && data.suggestions.length > 0) {
            const mapped: AutocompletePrediction[] = data.suggestions
              .map((s: { placePrediction?: { placeId?: string; text?: { text?: string }; structuredFormat?: { mainText?: { text?: string }; secondaryText?: { text?: string } }; distanceMeters?: number } }) => {
                const p = s.placePrediction;
                if (!p?.placeId) return null;
                const primaryText = p.structuredFormat?.mainText?.text || p.text?.text || '';
                const secondaryText = p.structuredFormat?.secondaryText?.text || '';
                return {
                  id: `gmp-${p.placeId}`,
                  provider: 'google' as const,
                  placeId: p.placeId,
                  fullText: p.text?.text || `${primaryText}, ${secondaryText}`,
                  primaryText,
                  secondaryText,
                  distanceMeters: p.distanceMeters,
                  isExactAddress: /^\d+/.test(primaryText),
                };
              })
              .filter(Boolean);
            setSuggestions(mapped);
            setIsSuggesting(false);
            return;
          }
        }

        const resp = await fetch('/api/address/suggest', {
          method: 'POST',
          signal: controller.signal,
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ input: trimmed, center: origin }),
        });
        const data = await resp.json().catch(() => ({}));
        if (resp.ok && Array.isArray(data?.suggestions)) {
          setSuggestions(data.suggestions);
        } else {
          setSuggestions([]);
        }
      } catch (err) {
        if ((err as { name?: string })?.name !== 'AbortError') {
          setSuggestions([]);
        }
      } finally {
        if (!controller.signal.aborted) {
          setIsSuggesting(false);
        }
      }
    }, 180);

    return () => {
      window.clearTimeout(timer);
      controller.abort();
    };
  }, [searchText, searchOpen, effectiveMapsKey, settings.mapEngine, settings.voiceLanguage]);

  // Live navigation GPS step tracker & auto-reroute
  useEffect(() => {
    if (!isNavigating || !activeRoute || !userLocation) return;
    const steps = activeRoute.steps;
    const activeStep = steps[Math.min(stepIndex, Math.max(0, steps.length - 1))];
    const nextIdx = Math.min(stepIndex + 1, Math.max(0, steps.length - 1));
    const target: LatLng = steps[nextIdx]
      ? { lat: steps[nextIdx].lat, lng: steps[nextIdx].lng }
      : { lat: activeRoute.destination.lat, lng: activeRoute.destination.lng };

    const dist = haversineMeters(userLocation, target);

    if (settings.announceDistanceThresholds && !isMuted && activeStep) {
      const nextStepItem = steps[stepIndex + 1] ?? null;
      if (dist <= 300 && dist > 120 && announcedRef.current.s300 !== stepIndex) {
        announcedRef.current.s300 = stepIndex;
        const msg = buildVoiceCoachTurnPrompt({
          level: settings.voiceCoachLevel,
          step: activeStep,
          nextStep: nextStepItem,
          distanceMeters: 300,
          speedLimitKmh: effectiveSpeedLimitKmh,
          mode: activeRoute.mode,
        });
        if (msg) speakGuidance(msg, settings);
      } else if (dist <= 120 && dist > 35 && announcedRef.current.s120 !== stepIndex) {
        announcedRef.current.s120 = stepIndex;
        const msg = buildVoiceCoachTurnPrompt({
          level: settings.voiceCoachLevel,
          step: activeStep,
          nextStep: nextStepItem,
          distanceMeters: dist,
          speedLimitKmh: effectiveSpeedLimitKmh,
          mode: activeRoute.mode,
        });
        if (msg) speakGuidance(msg, settings);
      } else if (dist <= 35 && announcedRef.current.s35 !== stepIndex) {
        announcedRef.current.s35 = stepIndex;
        const msg = buildVoiceCoachTurnPrompt({
          level: settings.voiceCoachLevel,
          step: activeStep,
          nextStep: nextStepItem,
          distanceMeters: dist,
          speedLimitKmh: effectiveSpeedLimitKmh,
          mode: activeRoute.mode,
        });
        if (msg) speakGuidance(msg, settings);
      }
    }

    if (dist < 25 && stepIndex < steps.length - 1) {
      setStepIndex((i) => i + 1);
    } else if (stepIndex === steps.length - 1 && dist < 25) {
      if (!isMuted) speakGuidance(`Bạn đã đến ${activeRoute.destination.name}`, settings);
      stopNavigation();
      showToast(`Bạn đã đến ${activeRoute.destination.name}`);
      return;
    }

    if (settings.autoRerouteEnabled && Date.now() - lastRerouteRef.current > 18000 && activeRoute.polyline.length > 1) {
      let minDist = Infinity;
      for (const pt of activeRoute.polyline) {
        const d = haversineMeters(userLocation, pt);
        if (d < minDist) minDist = d;
      }
      if (minDist > settings.rerouteThresholdMeters) {
        lastRerouteRef.current = Date.now();
        void computeRoute(activeRoute.destination, activeRoute.mode);
      }
    }
  }, [userLocation, isNavigating]);

  function moveCamera(nextCenter: LatLng, nextZoom: number) {
    setCenter(nextCenter);
    setZoom(nextZoom);
    setCameraTick((t) => t + 1);
  }

  function showToast(msg: string) {
    setToast(msg);
    window.setTimeout(() => {
      setToast((prev) => (prev === msg ? null : prev));
    }, 3200);
  }

  function addRecent(place: PlaceItem) {
    setRecentPlaces((prev) => [place, ...prev.filter((p) => p.name.toLowerCase() !== place.name.toLowerCase())].slice(0, 10));
  }

  async function selectPlace(place: PlaceItem, targetZoom = 17) {
    setSelectedPlace(place);
    setSearchOpen(false);
    addRecent(place);
    moveCamera({ lat: place.lat, lng: place.lng }, Math.max(zoom, targetZoom));
    await computeRoute(place, travelMode);
  }

  async function selectPrediction(pred: AutocompletePrediction) {
    setSearchOpen(false);
    setIsSearching(true);
    setSearchText(pred.fullText || pred.primaryText);

    try {
      if (pred.provider === 'google' && pred.placeId && effectiveMapsKey) {
        const token = sessionTokenRef.current;
        sessionTokenRef.current = crypto.randomUUID();
        const resp = await fetch(
          `/api/places/${encodeURIComponent(pred.placeId)}?sessionToken=${encodeURIComponent(token)}&languageCode=${settings.voiceLanguage === 'en-US' ? 'en' : 'vi'}`,
          { headers: { 'X-User-Maps-Key': effectiveMapsKey } }
        );
        const data = await resp.json().catch(() => ({}));
        if (resp.ok && data?.location) {
          const place: PlaceItem = {
            id: `gmp-${data.id || pred.placeId}`,
            name: data.displayName?.text || pred.primaryText,
            category: data.primaryTypeDisplayName?.text || 'Địa điểm',
            address: data.formattedAddress || pred.secondaryText,
            lat: data.location.latitude,
            lng: data.location.longitude,
          };
          setSearchText(place.name);
          await selectPlace(place, 17);
          return;
        }
      }

      const resp = await fetch('/api/address/resolve', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          text: pred.fullText,
          magicKey: pred.magicKey || '',
          center: userLocation ?? center,
        }),
      });
      const data = await resp.json().catch(() => ({}));
      const hits: PlaceItem[] = Array.isArray(data?.places) ? data.places : [];
      if (hits.length > 0) {
        const best = hits[0];
        setResultPlaces(hits);
        setSearchText(best.address || best.name);
        await selectPlace(best, 17);
      } else {
        showToast('Không định vị được tọa độ cho địa chỉ này');
      }
    } catch {
      setAlertMessage('Lỗi kết nối khi định vị tọa độ địa chỉ.');
    } finally {
      setIsSearching(false);
    }
  }

  async function performTextSearch(e?: React.FormEvent) {
    e?.preventDefault();
    const q = searchText.trim();
    if (!q) return;
    setSearchOpen(false);
    setIsSearching(true);
    setAlertMessage(null);
    const origin = userLocation ?? center;

    try {
      const exactResp = await fetch('/api/address/resolve', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ text: q, center: origin }),
      });
      const exactData = await exactResp.json().catch(() => ({}));
      const exactHits: PlaceItem[] = Array.isArray(exactData?.places) ? exactData.places : [];
      if (exactHits.length > 0) {
        setResultPlaces(exactHits);
        setSearchText(exactHits[0].address || exactHits[0].name);
        await selectPlace(exactHits[0], 17);
        return;
      }

      const resp = await fetch(`/api/vietnam-search?q=${encodeURIComponent(q)}&lat=${origin.lat}&lng=${origin.lng}`);
      const arr = await resp.json().catch(() => []);
      const hits: PlaceItem[] = Array.isArray(arr)
        ? arr.map((item: { place_id?: number; name?: string; display_name?: string; type?: string; lat: string; lon: string }) => ({
            id: `nom-${item.place_id ?? Math.random()}`,
            name: item.name || (item.display_name || q).split(',')[0],
            category: item.type || 'Địa điểm',
            address: item.display_name || '',
            lat: Number(item.lat),
            lng: Number(item.lon),
          }))
        : [];
      setResultPlaces(hits);
      if (hits[0]) await selectPlace(hits[0], 17);
      else showToast('Không tìm thấy địa điểm khớp từ khóa');
    } catch {
      setAlertMessage('Không thể tìm kiếm lúc này. Kiểm tra kết nối mạng.');
    } finally {
      setIsSearching(false);
    }
  }

  async function performNearby(cat: (typeof QUICK_CATEGORIES)[number]) {
    const origin = userLocation ?? center;
    setSearchText(cat.title);
    setSearchOpen(false);
    setIsSearching(true);
    setAlertMessage(null);

    try {
      const resp = await fetch(`/api/vietnam-search?q=${encodeURIComponent(cat.title)}&lat=${origin.lat}&lng=${origin.lng}`);
      const arr = await resp.json().catch(() => []);
      const hits: PlaceItem[] = Array.isArray(arr)
        ? arr.map((item: { place_id?: number; name?: string; display_name?: string; lat: string; lon: string }) => ({
            id: `nom-${item.place_id ?? Math.random()}`,
            name: item.name || (item.display_name || cat.title).split(',')[0],
            category: cat.title,
            address: item.display_name || '',
            lat: Number(item.lat),
            lng: Number(item.lon),
          }))
        : [];
      setResultPlaces(hits);
      if (hits[0]) await selectPlace(hits[0], 16);
      else showToast(`Không tìm thấy ${cat.title} gần bạn`);
    } catch {
      setAlertMessage('Lỗi kết nối khi tìm tiện ích quanh đây.');
    } finally {
      setIsSearching(false);
    }
  }

  async function scanRouteCorridor(polyline: LatLng[]) {
    if (polyline.length < 2) {
      setRouteCorridor(null);
      return;
    }
    const sampleIdxs = [
      0,
      Math.floor(polyline.length * 0.33),
      Math.floor(polyline.length * 0.66),
      polyline.length - 1,
    ];
    const pts = Array.from(new Set(sampleIdxs)).map((i) => polyline[i]);
    try {
      const resp = await fetch('/api/route-intel', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ points: pts }),
      });
      const data = await resp.json().catch(() => null);
      if (resp.ok && data?.summary) {
        setRouteCorridor(data.summary as RouteCorridorSummary);
        if (Array.isArray(data.alerts) && data.alerts.length > 0) {
          setRoadAlerts((prev) => {
            const byId = new Map<string, RoadAlertItem>();
            for (const a of data.alerts as RoadAlertItem[]) byId.set(a.id, a);
            for (const a of prev) if (!byId.has(a.id)) byId.set(a.id, a);
            return Array.from(byId.values()).slice(0, 32);
          });
        }
      }
    } catch {
      // Giữ trạng thái hiện tại
    }
  }

  async function computeRoute(destination: PlaceItem, mode: TravelMode, overrideOrigin?: LatLng) {
    setIsRouting(true);
    setRouteCorridor(null);
    const origin = overrideOrigin ?? userLocation ?? DEFAULT_CENTER;

    try {
      const costing =
        mode === 'motorbike'
          ? 'motor_scooter'
          : mode === 'car'
            ? 'auto'
            : mode === 'bicycle'
              ? 'bicycle'
              : 'pedestrian';
      const resp = await fetch('/api/valhalla-route', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          origin,
          destination: { lat: destination.lat, lng: destination.lng },
          costing,
          avoidHighways: settings.avoidHighways,
          avoidTolls: settings.avoidTolls,
          avoidFerries: settings.avoidFerries,
          language: settings.voiceLanguage,
          units: settings.distanceUnit === 'imperial' ? 'miles' : 'kilometers',
          valhallaBaseUrl: settings.valhallaBaseUrl,
        }),
      });
      const data = await resp.json().catch(() => ({}));

      if (resp.ok && data?.engine === 'valhalla' && data?.trip?.legs?.[0]?.shape) {
        const leg = data.trip.legs[0];
        const polyline = decodePolyline(leg.shape, 6);
        const steps: RouteStepItem[] = (leg.maneuvers ?? []).map(
          (m: { instruction?: string; length?: number; time?: number; begin_shape_index?: number }, idx: number) => {
            const pt = polyline[Math.min(m.begin_shape_index ?? 0, polyline.length - 1)] ?? { lat: destination.lat, lng: destination.lng };
            return {
              id: `vs-${idx}`,
              instruction: m.instruction || 'Đi tiếp',
              distanceMeters: Number(m.length || 0) * 1000,
              durationSeconds: Number(m.time || 0),
              maneuver: 'STRAIGHT',
              lat: pt.lat,
              lng: pt.lng,
            };
          }
        );
        setActiveRoute({
          id: `vr-${Date.now()}`,
          destination,
          mode,
          totalDistanceMeters: Number(data.trip?.summary?.length || 0) * 1000,
          totalDurationSeconds: Number(data.trip?.summary?.time || 60),
          polyline,
          steps,
          providerName: 'Valhalla VN',
          hasBetaModeWarning: false,
        });
        void scanRouteCorridor(polyline);
        return;
      }

      if (resp.ok && data?.engine === 'osrm' && data?.route?.geometry) {
        const r0 = data.route;
        const polyline = decodePolyline(r0.geometry, 5);
        const rawSteps = r0.legs?.[0]?.steps ?? [];
        const steps: RouteStepItem[] = rawSteps.map(
          (s: { name?: string; distance?: number; duration?: number; maneuver?: { type?: string; modifier?: string; location?: [number, number] } }, idx: number) => {
            const loc = s.maneuver?.location;
            const mod = s.maneuver?.modifier ? ` (${s.maneuver.modifier})` : '';
            const road = s.name ? ` vào ${s.name}` : '';
            return {
              id: `osrm-${idx}`,
              instruction: s.maneuver?.type === 'arrive' ? `Đến ${destination.name}` : `Đi tiếp${mod}${road}`,
              distanceMeters: Number(s.distance || 0),
              durationSeconds: Number(s.duration || 0),
              maneuver: s.maneuver?.type || 'STRAIGHT',
              lat: loc ? loc[1] : destination.lat,
              lng: loc ? loc[0] : destination.lng,
            };
          }
        );
        setActiveRoute({
          id: `osrm-${Date.now()}`,
          destination,
          mode,
          totalDistanceMeters: Number(r0.distance || 0),
          totalDurationSeconds: Number(r0.duration || 60),
          polyline,
          steps,
          providerName: 'OSRM Xuyên Việt',
          hasBetaModeWarning: false,
        });
        void scanRouteCorridor(polyline);
        return;
      }

      throw new Error('Route fallback');
    } catch {
      const dist = haversineMeters(origin, { lat: destination.lat, lng: destination.lng });
      const speedDivisor = mode === 'walking' ? 1.35 : mode === 'bicycle' ? 4.7 : 8;
      const fbPoly = [origin, { lat: destination.lat, lng: destination.lng }];
      setActiveRoute({
        id: `fb-${Date.now()}`,
        destination,
        mode,
        totalDistanceMeters: dist,
        totalDurationSeconds: Math.max(60, dist / speedDivisor),
        polyline: fbPoly,
        steps: [
          { id: 'fb-0', instruction: `Đi thẳng theo hướng tới ${destination.name}`, distanceMeters: dist, durationSeconds: Math.max(60, dist / speedDivisor), maneuver: 'DEPART', lat: origin.lat, lng: origin.lng },
          { id: 'fb-1', instruction: `Bạn đã đến ${destination.name}`, distanceMeters: 0, durationSeconds: 0, maneuver: 'ARRIVE', lat: destination.lat, lng: destination.lng },
        ],
        providerName: 'Định tuyến ngoại tuyến',
        hasBetaModeWarning: false,
      });
      void scanRouteCorridor(fbPoly);
    } finally {
      setIsRouting(false);
    }
  }

  async function startNavigation() {
    if (!activeRoute) return;
    setStepIndex(0);
    announcedRef.current = { s300: -1, s120: -1, s35: -1 };
    setIsMuted(!settings.voiceGuidanceEnabled);
    setIsNavigating(true);

    if (settings.keepScreenAwake && 'wakeLock' in navigator) {
      try {
        wakeLockRef.current = await (navigator as unknown as { wakeLock: { request: (t: string) => Promise<{ release: () => Promise<void> }> } }).wakeLock.request('screen');
      } catch {
        // Wake lock unsupported on older iOS
      }
    }

    const firstStep = activeRoute.steps[0]?.instruction || `Đi tới ${activeRoute.destination.name}`;
    if (settings.voiceGuidanceEnabled) {
      speakGuidance(`Bắt đầu dẫn đường tới ${activeRoute.destination.name}. ${firstStep}`, settings, true);
    }
    if (userLocation) moveCamera(userLocation, 17);
  }

  function stopNavigation() {
    setIsNavigating(false);
    if ('speechSynthesis' in window) window.speechSynthesis.cancel();
    wakeLockRef.current?.release().catch(() => {});
    wakeLockRef.current = null;
  }

  const handleTapCoordinate = (coord: LatLng) => {
    if (isNavigating) return;
    if (searchOpen) {
      setSearchOpen(false);
      return;
    }
    const pinId = `pin-${coord.lat.toFixed(5)}-${coord.lng.toFixed(5)}`;
    const dropped: PlaceItem = {
      id: pinId,
      name: 'Đang tra cứu địa chỉ...',
      category: 'Tọa độ đã chọn',
      address: `${coord.lat.toFixed(5)}, ${coord.lng.toFixed(5)}`,
      lat: coord.lat,
      lng: coord.lng,
    };
    selectPlace(dropped, Math.max(zoom, 16));

    fetch(`/api/address/reverse?lat=${coord.lat}&lng=${coord.lng}`)
      .then((r) => r.json())
      .then((info: { name?: string; address?: string }) => {
        if (!info?.name && !info?.address) return;
        const resolved: PlaceItem = {
          ...dropped,
          name: info.name || 'Điểm trên bản đồ',
          category: 'Địa chỉ chính xác',
          address: info.address || dropped.address,
        };
        setSelectedPlace((prev) => (prev?.id === pinId ? resolved : prev));
      })
      .catch(() => {
        setSelectedPlace((prev) =>
          prev?.id === pinId ? { ...dropped, name: 'Điểm ghim trên bản đồ' } : prev
        );
      });
  };

  const currentStep = activeRoute?.steps[Math.min(stepIndex, Math.max(0, (activeRoute?.steps.length ?? 1) - 1))];
  const nextStep = activeRoute?.steps[stepIndex + 1];

  const distanceToCurrentStepMeters =
    userLocation && currentStep
      ? haversineMeters(userLocation, { lat: currentStep.lat, lng: currentStep.lng })
      : (currentStep?.distanceMeters ?? 100);

  const isApproachingJunction = Boolean(isNavigating && currentStep && distanceToCurrentStepMeters <= 220);

  const lastSyncClock = liveSync?.syncedAt
    ? new Date(liveSync.syncedAt).toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' })
    : null;

  const trimmedDriverName = settings.driverName.trim();
  const trimmedPlate = settings.vehiclePlate.trim();
  const headerPrimaryTitle = roadIntel?.roadName
    ? roadIntel.roadName
    : trimmedDriverName
      ? `${getGreetingByHour()}, ${trimmedDriverName}`
      : 'ViệtĐồ • Bản đồ Việt Nam';

  const headerSubParts: string[] = [];
  if (trimmedDriverName && roadIntel?.roadName) headerSubParts.push(trimmedDriverName);
  if (roadIntel?.roadClassLabel) headerSubParts.push(roadIntel.roadClassLabel);
  if (liveSync?.weather) headerSubParts.push(`${liveSync.weather.tempC}°C ${liveSync.weather.label}`);
  if (gpsAccuracyMeters) headerSubParts.push(`GPS ±${Math.round(gpsAccuracyMeters)}m`);
  const headerSubtitle =
    headerSubParts.length > 0
      ? headerSubParts.join(' • ')
      : lastSyncClock
        ? `Đồng bộ trực tiếp lúc ${lastSyncClock}`
        : 'Đang định vị tuyến đường Việt Nam...';

  const mapEngineShortLabel =
    settings.mapEngine === 'satellite'
      ? 'Vệ tinh'
      : settings.mapEngine === 'osm_dark'
        ? 'Ban đêm'
        : settings.mapEngine === 'topo'
          ? 'Địa hình'
          : 'Đường phố';

  const cycleTravelMode = () => {
    const order: TravelMode[] = ['motorbike', 'car', 'bicycle', 'walking'];
    const next = order[(order.indexOf(travelMode) + 1) % order.length];
    setTravelMode(next);
    const labelMap: Record<TravelMode, string> = {
      motorbike: 'Xe máy',
      car: 'Ô tô',
      bicycle: 'Xe đạp',
      walking: 'Đi bộ',
    };
    showToast(`Chế độ di chuyển: ${labelMap[next]}`);
    if (selectedPlace) {
      void computeRoute(selectedPlace, next);
    }
  };

  return (
    <div className="app-shell" data-vn-theme={settings.vietTheme}>
      {/* Nền bản đồ toàn màn hình 100% */}
      <div className="map-layer">
        {canRenderGoogleMaps ? (
          <GoogleMapCanvas
            apiKey={effectiveMapsKey}
            mapId={settings.googleMapsMapId}
            center={center}
            zoom={zoom}
            cameraTick={cameraTick}
            settings={{
              ...settings,
              googleMapType: settings.mapEngine === 'satellite' ? 'hybrid' : settings.googleMapType,
            }}
            userLocation={userLocation}
            places={resultPlaces}
            selectedPlace={selectedPlace}
            homePlace={homePlace}
            workPlace={workPlace}
            activeRoute={activeRoute}
            onSelectPlace={selectPlace}
            onTapCoordinate={handleTapCoordinate}
            onCameraChange={(c, z) => {
              setCenter(c);
              setZoom(z);
            }}
            onAuthError={(msg) => setAlertMessage(msg)}
          />
        ) : (
          <Viet3DMapCanvas
            center={center}
            zoom={zoom}
            bearing={bearing}
            cameraTick={cameraTick}
            tileVersion={tileVersion}
            settings={settings}
            isNavigating={isNavigating}
            isApproachingJunction={isApproachingJunction}
            targetManeuverPoint={currentStep ? { lat: currentStep.lat, lng: currentStep.lng } : null}
            userLocation={userLocation}
            gpsAccuracyMeters={gpsAccuracyMeters}
            places={resultPlaces}
            roadAlerts={roadAlerts}
            selectedPlace={selectedPlace}
            homePlace={homePlace}
            workPlace={workPlace}
            activeRoute={activeRoute}
            onSelectPlace={selectPlace}
            onTapCoordinate={handleTapCoordinate}
            onCameraChange={(c, z, b) => {
              setCenter(c);
              setZoom(z);
              setBearing(b);
            }}
          />
        )}
      </div>

      {/* Cụm Cảnh báo Tốc độ P.127 & Biển báo QCVN 41 luôn sẵn sàng khi lái xe / khám phá */}
      {!searchOpen && (
        <SpeedAndSignsHud
          speedKmh={activeSpeedKmh}
          roadIntel={roadIntel}
          travelMode={travelMode}
          distanceUnit={settings.distanceUnit}
          toleranceKmh={settings.speedToleranceKmh}
          showSpeedHud={settings.showSpeedHud}
          showTrafficSignsHud={settings.showTrafficSignsHud}
          nearbySigns={nearbySigns}
          isSimulatingAlert={simulatedSpeedKmh !== null}
          isLifted={Boolean(selectedPlace) || isNavigating}
          onTapSpeedPod={() => {
            setShowCockpitHud(true);
          }}
          onSelectSign={(alert) => {
            moveCamera({ lat: alert.lat, lng: alert.lng }, Math.max(zoom, 17));
            showToast(`${alert.signCode}: ${alert.title}`);
          }}
        />
      )}

      {/* Giao diện dẫn đường trực tiếp Bản sắc Việt */}
      {isNavigating && activeRoute ? (
        <>
          <div className="nav-top-banner">
            {isApproachingJunction && currentStep ? (
              <JunctionGuidanceCard
                instruction={currentStep.instruction}
                maneuver={currentStep.maneuver}
                distanceMeters={distanceToCurrentStepMeters}
                travelMode={activeRoute.mode}
                distanceUnit={settings.distanceUnit}
                onSpeak={() => {
                  const prompt = buildVoiceCoachTurnPrompt({
                    level: settings.voiceCoachLevel,
                    step: currentStep,
                    nextStep,
                    distanceMeters: distanceToCurrentStepMeters,
                    speedLimitKmh: effectiveSpeedLimitKmh,
                    mode: activeRoute.mode,
                    manualRepeat: true,
                  });
                  if (prompt) speakGuidance(prompt, settings, true);
                }}
              />
            ) : (
              <div className="nav-maneuver-row">
                <div className="nav-arrow-box">
                  <Navigation size={28} />
                </div>
                <div className="nav-instruction-col">
                  <div className="nav-dist-big">
                    {formatDistance(distanceToCurrentStepMeters, settings.distanceUnit)}
                  </div>
                  <div className="nav-instruction-text">{currentStep?.instruction || activeRoute.destination.name}</div>
                </div>
                <DongSonCrestSvg size={26} className="nav-crest-mark" />
              </div>
            )}
            {nextStep && !isApproachingJunction && (
              <div className="nav-next-preview">
                <span>Tiếp theo:</span> {nextStep.instruction}
              </div>
            )}
          </div>

          <div className="nav-bottom-bar">
            <div className="nav-metrics-row">
              <div>
                <div className="eta-big">{formatDuration(activeRoute.totalDurationSeconds)}</div>
                <div className="eta-sub">
                  {formatDistance(activeRoute.totalDistanceMeters, settings.distanceUnit)} • {activeRoute.destination.name}
                </div>
              </div>
              <div className={`speed-box ${isOverspeed ? 'overspeed' : ''}`}>
                <div className="speed-num">{Math.round(activeSpeedKmh)}</div>
                <div className="speed-unit">
                  /{effectiveSpeedLimitKmh || '—'} {settings.distanceUnit === 'imperial' ? 'mph' : 'km/h'}
                </div>
              </div>
            </div>

            <div className="nav-actions-row">
              <button
                className="nav-ctrl-btn"
                onClick={() => {
                  setIsMuted((m) => !m);
                  if (!isMuted && 'speechSynthesis' in window) window.speechSynthesis.cancel();
                }}
                aria-label="Bật hoặc tắt giọng đọc"
              >
                {isMuted ? <VolumeX size={18} /> : <Volume2 size={18} />}
              </button>
              <button
                className="nav-ctrl-btn"
                onClick={() => currentStep && !isMuted && speakGuidance(currentStep.instruction, settings, true)}
                aria-label="Đọc lại chỉ dẫn"
              >
                <RotateCw size={18} />
              </button>
              <button
                className="nav-ctrl-btn"
                onClick={() => void performRealtimeMapUpgrade()}
                aria-label="Cập nhật lại GPS và đường đi"
              >
                <RefreshCw size={18} className={isSyncingLive ? 'spin-svg' : ''} />
              </button>
              <button className="nav-stop-btn" onClick={stopNavigation}>
                Kết thúc dẫn đường
              </button>
            </div>
          </div>
        </>
      ) : (
        <>
          {/* Thanh Bản sắc Việt tối giản phía trên (thay thế kiểu thanh search Google Maps) */}
          <header className="vn-top-stack">
            <div className="vn-heritage-bar">
              <button
                type="button"
                className="vn-brand-identity"
                onClick={() => setShowSettings(true)}
                aria-label="Thông tin tuyến đường và cá nhân hóa ViệtĐồ"
              >
                <DongSonCrestSvg size={30} />
                <div className="vn-identity-copy">
                  <div className="vn-identity-title-row">
                    <h1 className="vn-identity-title">{headerPrimaryTitle}</h1>
                    {trimmedPlate && <span className="vn-plate-badge">{trimmedPlate}</span>}
                  </div>
                  <div className="vn-identity-sub">{headerSubtitle}</div>
                </div>
              </button>

              <div className="vn-top-actions">
                <button
                  type="button"
                  className="vn-sync-pill"
                  onClick={() => void performRealtimeMapUpgrade()}
                  disabled={isSyncingLive}
                  aria-label="Cập nhật bản đồ và biển báo thời gian thực"
                >
                  <RefreshCw size={13} className={isSyncingLive ? 'spin-svg' : ''} />
                  <span>{isSyncingLive ? 'Đang tải' : 'Cập nhật'}</span>
                </button>
                <button
                  type="button"
                  className="vn-settings-btn"
                  onClick={() => setShowSettings(true)}
                  aria-label="Mở cài đặt cá nhân hóa"
                >
                  <Settings size={17} />
                </button>
              </div>
            </div>

            {/* Banner cảnh báo vượt tốc độ hoặc cấm xe máy cao tốc chuẩn QCVN 41 */}
            {(isOverspeed || isMotoOnExpressway) && (
              <div className="vn-overspeed-banner" role="alert">
                <AlertTriangle size={18} />
                <div className="vn-overspeed-copy">
                  <strong>
                    {isMotoOnExpressway
                      ? 'Cảnh báo P.104: Cao tốc cấm xe máy!'
                      : `Vượt tốc độ ${Math.round(activeSpeedKmh)}/${effectiveSpeedLimitKmh} km/h!`}
                  </strong>
                  <span>
                    {isMotoOnExpressway
                      ? 'Chuyển sang tuyến đường dành cho xe máy để an toàn.'
                      : 'Vui lòng giảm tốc độ đúng biển báo QCVN 41.'}
                  </span>
                </div>
              </div>
            )}

            {/* Dải Vệ tinh 2026 & mở nhanh vệ tinh gốc (gọn 1 dòng, không che bản đồ) */}
            {!isOverspeed && !isMotoOnExpressway && settings.mapEngine === 'satellite' && settings.showWeatherStrip && (
              <div className="native-sat-strip">
                <span className="native-sat-label">
                  <span className="vn-live-pulse" />
                  Vệ tinh 2026
                  {liveSync?.satellite?.sentinelCaptureDate ? ` • ${liveSync.satellite.sentinelCaptureDate}` : ''}
                </span>
                <div className="native-sat-actions">
                  <a
                    className="native-sat-btn native-sat-google"
                    href={`https://www.google.com/maps/@?api=1&map_action=map&center=${(selectedPlace?.lat ?? center.lat).toFixed(6)},${(selectedPlace?.lng ?? center.lng).toFixed(6)}&zoom=${Math.min(19, Math.max(12, Math.round(zoom)))}&basemap=satellite`}
                    target="_blank"
                    rel="noreferrer"
                  >
                    Google <ExternalLink size={11} />
                  </a>
                  <a
                    className="native-sat-btn native-sat-apple"
                    href={`https://maps.apple.com/?ll=${(selectedPlace?.lat ?? center.lat).toFixed(6)},${(selectedPlace?.lng ?? center.lng).toFixed(6)}&z=${Math.min(19, Math.max(12, Math.round(zoom)))}&t=h`}
                    target="_blank"
                    rel="noreferrer"
                  >
                    Apple <ExternalLink size={11} />
                  </a>
                </div>
              </div>
            )}

            {alertMessage && (
              <div className="alert-banner" role="alert">
                <AlertTriangle size={16} color="#b45309" />
                <div className="alert-banner-content">
                  <span>{alertMessage}</span>
                  <div className="alert-banner-actions">
                    <button type="button" className="mini-btn" onClick={() => setAlertMessage(null)}>
                      Đóng
                    </button>
                  </div>
                </div>
              </div>
            )}
          </header>

          {/* Cột công cụ 3D tinh gọn bên phải (3D/2D • Apple Watch 3D • Thu phóng • La bàn/Toàn VN) */}
          {!searchOpen && (
            <div className={`vn-right-rail ${selectedPlace ? 'lifted' : ''}`}>
              <button
                type="button"
                className={`fab-btn vn-btn-3d ${settings.enable3DMode ? 'active' : ''}`}
                onClick={() => {
                  const next3D = !settings.enable3DMode;
                  setSettings({ ...settings, enable3DMode: next3D });
                  showToast(next3D ? 'Đã bật chế độ Bản đồ 3D nổi khối' : 'Đã chuyển góc nhìn 2D phẳng');
                }}
                aria-label="Chuyển đổi góc nhìn 3D và 2D"
                title="Bật/tắt chế độ 3D nổi khối"
              >
                {settings.enable3DMode ? '3D' : '2D'}
              </button>
              <button
                type="button"
                className="fab-btn vn-watch-btn"
                onClick={() => setShowWatch3D(true)}
                aria-label="Mở chế độ xem Apple Watch 3D"
                title="Xem bản đồ 3D trên Apple Watch"
              >
                <Watch size={18} />
              </button>
              <button
                type="button"
                className="fab-btn vn-hud-rail-btn"
                onClick={() => setShowCockpitHud(true)}
                aria-label="Mở màn hình Cockpit HUD lái xe"
                title="Mở màn hình Cockpit HUD & Chiếu kính lái"
              >
                <Radio size={18} />
              </button>
              <button
                type="button"
                className="fab-btn vn-report-rail-btn"
                onClick={() => setShowReportModal(true)}
                aria-label="Báo cáo camera, biển tốc độ, ngập úng hoặc ùn tắc"
                title="Báo cáo giao thông thời gian thực (Camera, P.127, Ngập, Tắc)"
              >
                <Megaphone size={17} />
              </button>
              <div className="fab-group">
                <button className="fab-half" onClick={() => moveCamera(center, Math.min(zoom + 1, 18.5))} aria-label="Phóng to">
                  <Plus size={18} />
                </button>
                <button className="fab-half" onClick={() => moveCamera(center, Math.max(zoom - 1, 5))} aria-label="Thu nhỏ">
                  <Minus size={18} />
                </button>
              </div>
              <button
                className="fab-btn vn-overview-btn"
                onClick={() => {
                  if (Math.abs(bearing) > 5) {
                    setBearing(0);
                    setCameraTick((t) => t + 1);
                  } else {
                    setBearing(0);
                    moveCamera({ lat: 15.8, lng: 108.5 }, 5);
                  }
                }}
                aria-label={Math.abs(bearing) > 5 ? 'Chỉnh la bàn về hướng Bắc' : 'Toàn Việt Nam'}
                title={Math.abs(bearing) > 5 ? 'Xoay về hướng Bắc' : 'Xem toàn cảnh Việt Nam (Hoàng Sa – Trường Sa)'}
              >
                <Compass size={19} style={{ transform: `rotate(${-bearing}deg)`, transition: 'transform 0.2s ease' }} />
              </button>
            </div>
          )}

          {/* Bảng chọn lớp bản đồ kiểu ViệtĐồ 3D nổi ngay trên thanh Dock đáy */}
          {showLayers && (
            <div className="layers-popover">
              <div className="layers-header">
                <span>Lớp bản đồ ViệtĐồ 3D</span>
                <button className="icon-clear" onClick={() => setShowLayers(false)} aria-label="Đóng chọn lớp">
                  <X size={15} />
                </button>
              </div>
              <div className="layers-grid">
                {[
                  { id: 'satellite', label: 'Vệ tinh 2026', desc: 'Fusion 30cm 3D' },
                  { id: 'osm_voyager', label: 'Đường phố 3D', desc: 'Tòa nhà nổi khối' },
                  { id: 'osm_dark', label: 'Ban đêm OLED', desc: '3D ánh vàng' },
                  { id: 'topo', label: 'Địa hình 3D', desc: 'Đồi núi nổi khối' },
                ].map((opt) => (
                  <button
                    key={opt.id}
                    className={`layer-option ${settings.mapEngine === opt.id ? 'active' : ''}`}
                    onClick={() => {
                      setSettings({ ...settings, mapEngine: opt.id as AppSettings['mapEngine'] });
                      setShowLayers(false);
                    }}
                  >
                    <span className="layer-opt-title">{opt.label}</span>
                    <span className="layer-opt-desc">{opt.desc}</span>
                  </button>
                ))}
              </div>
            </div>
          )}

          {/* Thanh Điều Khiển Đáy "ViệtĐồ Command Dock" — thao tác 1 tay hoàn toàn khác biệt Google Maps */}
          {!selectedPlace && !searchOpen && (
            <nav className="vn-bottom-dock" aria-label="Thanh điều khiển bản đồ ViệtĐồ">
              <button
                type="button"
                className="vn-dock-search"
                onClick={() => {
                  setShowLayers(false);
                  setSearchOpen(true);
                }}
              >
                <Search size={17} className="vn-dock-search-ico" />
                <span className="vn-dock-search-text">
                  {searchText ? searchText : 'Đi đâu hôm nay? Tìm số nhà, địa điểm...'}
                </span>
              </button>

              <button
                type="button"
                className="vn-dock-action"
                onClick={cycleTravelMode}
                aria-label="Đổi phương tiện di chuyển"
                title="Đổi chế độ Xe máy / Ô tô / Xe đạp / Đi bộ"
              >
                {travelMode === 'car' ? (
                  <Car size={18} />
                ) : travelMode === 'walking' ? (
                  <Footprints size={18} />
                ) : (
                  <Bike size={18} />
                )}
                <span>
                  {travelMode === 'motorbike'
                    ? 'Xe máy'
                    : travelMode === 'car'
                      ? 'Ô tô'
                      : travelMode === 'bicycle'
                        ? 'Xe đạp'
                        : 'Đi bộ'}
                </span>
              </button>

              <button
                type="button"
                className={`vn-dock-action ${showLayers ? 'active' : ''}`}
                onClick={() => setShowLayers((v) => !v)}
                aria-label="Chọn lớp bản đồ"
              >
                <Layers size={18} />
                <span>{mapEngineShortLabel}</span>
              </button>

              <button
                type="button"
                className="vn-dock-gps"
                onClick={() => {
                  if (userLocation) moveCamera(userLocation, Math.max(zoom, 16));
                  else void performRealtimeMapUpgrade();
                }}
                aria-label="Về vị trí hiện tại"
              >
                <LocateFixed size={19} />
              </button>
            </nav>
          )}

          {/* Ngăn kéo Tìm kiếm & Tiện ích Nhanh ViệtĐồ */}
          {searchOpen && (
            <div className="vn-search-drawer" role="dialog" aria-label="Tìm kiếm địa chỉ Việt Nam">
              <form className="vn-drawer-searchbar" onSubmit={performTextSearch}>
                {isSuggesting || isSearching ? (
                  <span className="inline-spinner" aria-label="Đang gợi ý địa chỉ" />
                ) : (
                  <Search size={18} className="vn-dock-search-ico" />
                )}
                <input
                  ref={searchInputRef}
                  type="search"
                  value={searchText}
                  onChange={(e) => setSearchText(e.target.value)}
                  placeholder="Nhập số nhà, đường, địa điểm VN..."
                  aria-label="Nhập địa chỉ đến"
                />
                {searchText && (
                  <button
                    type="button"
                    className="icon-clear"
                    aria-label="Xóa chữ"
                    onClick={() => {
                      setSearchText('');
                      setSuggestions([]);
                    }}
                  >
                    <X size={15} />
                  </button>
                )}
                <button
                  type="button"
                  className="vn-drawer-close"
                  onClick={() => setSearchOpen(false)}
                >
                  Đóng
                </button>
              </form>

              {/* Tiện ích cá nhân & danh mục nhanh Việt Nam */}
              <div className="chips-scroll">
                <button
                  type="button"
                  className="chip chip-home"
                  onClick={() => {
                    if (homePlace) selectPlace(homePlace, 17);
                    else {
                      const pos = userLocation ?? center;
                      setHomePlace({ id: 'saved-home', name: 'Nhà riêng', category: 'Nhà', address: `${pos.lat.toFixed(5)}, ${pos.lng.toFixed(5)}`, lat: pos.lat, lng: pos.lng });
                      showToast('Đã lưu vị trí hiện tại làm Nhà riêng');
                    }
                  }}
                >
                  <Home size={14} /> {homePlace ? 'Nhà riêng' : 'Lưu Nhà'}
                </button>
                <button
                  type="button"
                  className="chip chip-work"
                  onClick={() => {
                    if (workPlace) selectPlace(workPlace, 17);
                    else {
                      const pos = userLocation ?? center;
                      setWorkPlace({ id: 'saved-work', name: 'Cơ quan', category: 'Cơ quan', address: `${pos.lat.toFixed(5)}, ${pos.lng.toFixed(5)}`, lat: pos.lat, lng: pos.lng });
                      showToast('Đã lưu vị trí hiện tại làm Cơ quan');
                    }
                  }}
                >
                  <Building2 size={14} /> {workPlace ? 'Cơ quan' : 'Lưu C.Quan'}
                </button>
                {QUICK_CATEGORIES.map((cat) => (
                  <button key={cat.id} type="button" className="chip" onClick={() => performNearby(cat)}>
                    <span className="chip-dot" style={{ backgroundColor: cat.color }} />
                    {cat.title}
                  </button>
                ))}
              </div>

              <div className="search-dropdown" role="listbox" aria-label="Gợi ý địa chỉ đến">
                {isSuggesting && suggestions.length === 0 && (
                  <div className="dropdown-empty">Đang gợi ý địa chỉ chính xác...</div>
                )}

                {suggestions.length > 0 && (
                  <>
                    <div className="dropdown-heading">Gợi ý địa chỉ chính xác ({suggestions.length})</div>
                    {suggestions.map((s) => (
                      <button
                        key={s.id}
                        type="button"
                        className="dropdown-item"
                        onClick={() => selectPrediction(s)}
                      >
                        <MapPin size={17} color={s.isExactAddress ? '#15803d' : '#b91c1c'} />
                        <div className="dropdown-text">
                          <div className="dropdown-title-row">
                            <span className="dropdown-title">{s.primaryText}</span>
                            {s.isExactAddress && <span className="exact-badge">Số nhà</span>}
                          </div>
                          {s.secondaryText && <div className="dropdown-sub">{s.secondaryText}</div>}
                        </div>
                      </button>
                    ))}
                  </>
                )}

                {!isSuggesting && searchText.trim().length >= 2 && suggestions.length === 0 && (
                  <div className="dropdown-empty">
                    Không có gợi ý nhanh — bấm <strong>Tìm</strong> trên bàn phím để định vị toàn quốc.
                  </div>
                )}

                {searchText.trim().length < 2 && (
                  <>
                    <div className="dropdown-heading">
                      {recentPlaces.length > 0 ? 'Lịch sử gần đây' : 'Địa danh nổi bật Việt Nam'}
                    </div>
                    {(recentPlaces.length > 0 ? recentPlaces : FEATURED_VIETNAM_PLACES).slice(0, 7).map((place) => (
                      <button key={place.id} type="button" className="dropdown-item" onClick={() => selectPlace(place, 16)}>
                        <Clock size={15} className="vn-dock-search-ico" />
                        <div className="dropdown-text">
                          <div className="dropdown-title">{place.name}</div>
                          <div className="dropdown-sub">{place.address}</div>
                        </div>
                      </button>
                    ))}
                  </>
                )}
              </div>
            </div>
          )}

          {/* Thẻ chi tiết địa điểm & lộ trình ở đáy màn hình iPhone */}
          {selectedPlace && !searchOpen && (
            <div className="bottom-place-card">
              <div className="place-header">
                <div>
                  <div className="place-title">{selectedPlace.name}</div>
                  <div className="place-address">{selectedPlace.address || selectedPlace.category}</div>
                </div>
                <button
                  className="icon-clear"
                  onClick={() => {
                    setSelectedPlace(null);
                    setActiveRoute(null);
                  }}
                  aria-label="Đóng thẻ địa điểm"
                >
                  <X size={18} />
                </button>
              </div>

              <div className="mode-segmented mode-segmented-4">
                {(
                  [
                    { id: 'motorbike', label: 'Xe máy' },
                    { id: 'car', label: 'Ô tô' },
                    { id: 'bicycle', label: 'Xe đạp' },
                    { id: 'walking', label: 'Đi bộ' },
                  ] as const
                ).map((m) => (
                  <button
                    key={m.id}
                    className={`seg-btn ${travelMode === m.id ? 'active' : ''}`}
                    onClick={() => {
                      setTravelMode(m.id);
                      void computeRoute(selectedPlace, m.id);
                    }}
                  >
                    {m.label}
                  </button>
                ))}
              </div>

              {isRouting ? (
                <div className="routing-loading">Đang tính lộ trình thông minh &amp; quét cảnh báo tuyến...</div>
              ) : activeRoute ? (
                <>
                  <div className="route-summary-row">
                    <span className="route-eta">{formatDuration(activeRoute.totalDurationSeconds)}</span>
                    <span className="route-dist">({formatDistance(activeRoute.totalDistanceMeters, settings.distanceUnit)})</span>
                    <span className="route-provider">{activeRoute.providerName}</span>
                  </div>
                  <div className="route-corridor-pills">
                    {travelMode === 'walking' ? (
                      <>
                        <span className="corridor-pill safe">
                          👣 ~{Math.round(activeRoute.totalDistanceMeters * 1.32).toLocaleString('vi-VN')} bước
                        </span>
                        <span className="corridor-pill safe">
                          🔥 ~{Math.max(5, Math.round((activeRoute.totalDistanceMeters / 1000) * 58))} kcal
                        </span>
                      </>
                    ) : travelMode === 'bicycle' ? (
                      <>
                        <span className="corridor-pill safe">
                          🔥 ~{Math.max(10, Math.round((activeRoute.totalDistanceMeters / 1000) * 34))} kcal
                        </span>
                        {routeCorridor && routeCorridor.noBicycle > 0 && (
                          <span className="corridor-pill warn">⛔ {routeCorridor.noBicycle} đoạn cấm xe đạp</span>
                        )}
                      </>
                    ) : null}
                    {routeCorridor && (travelMode === 'car' || travelMode === 'motorbike') && (
                      <>
                        <span className={`corridor-pill ${routeCorridor.cameras > 0 ? 'warn' : 'safe'}`}>
                          📷 {routeCorridor.cameras} camera
                        </span>
                        {travelMode === 'car' && routeCorridor.tolls > 0 && (
                          <span className="corridor-pill info">🛣️ {routeCorridor.tolls} trạm BOT</span>
                        )}
                        {travelMode === 'motorbike' && routeCorridor.noMotorbike > 0 && (
                          <span className="corridor-pill danger">⛔ {routeCorridor.noMotorbike} P.104 cấm xe máy</span>
                        )}
                      </>
                    )}
                    {routeCorridor && routeCorridor.hazards > 0 && (
                      <span className="corridor-pill warn">🚧 {routeCorridor.hazards} sự cố/công trường</span>
                    )}
                    {routeCorridor && routeCorridor.communityCount > 0 && (
                      <span className="corridor-pill info">⚡ {routeCorridor.communityCount} báo cáo trực tiếp</span>
                    )}
                  </div>
                </>
              ) : null}

              <div className="place-actions">
                <button className="btn-start-nav" onClick={startNavigation} disabled={!activeRoute || isRouting}>
                  <Navigation size={16} /> Bắt đầu dẫn đường
                </button>
                <a
                  className="btn-open-gmaps"
                  href={`https://www.google.com/maps/dir/?api=1&destination=${selectedPlace.lat},${selectedPlace.lng}&travelmode=${travelMode === 'walking' ? 'walking' : travelMode === 'bicycle' ? 'bicycling' : 'driving'}`}
                  target="_blank"
                  rel="noreferrer"
                >
                  Google Maps <ExternalLink size={14} />
                </a>
              </div>

              <div className="place-quick-save">
                <button
                  type="button"
                  onClick={() => {
                    setHomePlace({ ...selectedPlace, id: 'saved-home', name: 'Nhà riêng', category: 'Nhà' });
                    showToast(`Đã lưu "${selectedPlace.name}" làm Nhà riêng`);
                  }}
                >
                  Lưu Nhà
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setWorkPlace({ ...selectedPlace, id: 'saved-work', name: 'Cơ quan', category: 'Cơ quan' });
                    showToast(`Đã lưu "${selectedPlace.name}" làm Cơ quan`);
                  }}
                >
                  Lưu Cơ quan
                </button>
                <a
                  href={`https://maps.apple.com/?ll=${selectedPlace.lat},${selectedPlace.lng}&q=${encodeURIComponent(selectedPlace.name)}&z=18&t=h`}
                  target="_blank"
                  rel="noreferrer"
                  className="place-ext-link"
                >
                  Apple Vệ tinh ↗
                </a>
              </div>
            </div>
          )}
        </>
      )}

      {toast && <div className="toast-pill">{toast}</div>}

      {showReportModal && (
        <CommunityReportModal
          location={userLocation ?? center}
          roadName={roadIntel?.roadName || liveSync?.currentAddress}
          onSubmitted={(newAlert) => {
            setRoadAlerts((prev) => [newAlert, ...prev.filter((a) => a.id !== newAlert.id)].slice(0, 32));
            showToast(`Đã cập nhật ${newAlert.signCode}: ${newAlert.title}`);
          }}
          onClose={() => setShowReportModal(false)}
        />
      )}

      {showSettings && (
        <SettingsModal
          settings={settings}
          onChange={setSettings}
          homePlace={homePlace}
          workPlace={workPlace}
          recentCount={recentPlaces.length}
          userLocation={userLocation ?? center}
          gpsAccuracyMeters={gpsAccuracyMeters}
          liveSync={liveSync}
          isSyncingLive={isSyncingLive}
          onTriggerRealtimeUpdate={() => void performRealtimeMapUpgrade()}
          onSimulateOverspeed={triggerOverspeedSimulation}
          onOpenWatch3D={() => setShowWatch3D(true)}
          onSaveHomeFromGPS={() => {
            const p = userLocation ?? center;
            setHomePlace({ id: 'saved-home', name: 'Nhà riêng', category: 'Nhà', address: `${p.lat.toFixed(5)}, ${p.lng.toFixed(5)}`, lat: p.lat, lng: p.lng });
            showToast('Đã lưu Nhà riêng theo GPS hiện tại');
          }}
          onClearHome={() => setHomePlace(null)}
          onSaveWorkFromGPS={() => {
            const p = userLocation ?? center;
            setWorkPlace({ id: 'saved-work', name: 'Cơ quan', category: 'Cơ quan', address: `${p.lat.toFixed(5)}, ${p.lng.toFixed(5)}`, lat: p.lat, lng: p.lng });
            showToast('Đã lưu Cơ quan theo GPS hiện tại');
          }}
          onClearWork={() => setWorkPlace(null)}
          onClearRecents={() => setRecentPlaces([])}
          onClose={() => setShowSettings(false)}
        />
      )}

      {showWatch3D && (
        <Watch3DModal
          center={center}
          zoom={zoom}
          tileVersion={tileVersion}
          settings={settings}
          userLocation={userLocation}
          gpsAccuracyMeters={gpsAccuracyMeters}
          speedKmh={activeSpeedKmh}
          travelMode={travelMode}
          roadIntel={roadIntel}
          roadAlerts={roadAlerts}
          nearbySigns={nearbySigns}
          weather={liveSync?.weather ?? null}
          homePlace={homePlace}
          workPlace={workPlace}
          parkedPlace={parkedPlace}
          favoritePlaces={favoritePlaces}
          selectedPlace={selectedPlace}
          activeRoute={activeRoute}
          onNavigateToPlace={async (place) => {
            await selectPlace(place, 16.5);
          }}
          onSaveHome={() => {
            const p = userLocation ?? center;
            setHomePlace({
              id: 'saved-home',
              name: 'Nhà riêng',
              category: 'Nhà',
              address: liveSync?.currentAddress || `${p.lat.toFixed(5)}, ${p.lng.toFixed(5)}`,
              lat: p.lat,
              lng: p.lng,
            });
            showToast('Đã lưu Nhà riêng');
          }}
          onSaveWork={() => {
            const p = userLocation ?? center;
            setWorkPlace({
              id: 'saved-work',
              name: 'Cơ quan',
              category: 'Cơ quan',
              address: liveSync?.currentAddress || `${p.lat.toFixed(5)}, ${p.lng.toFixed(5)}`,
              lat: p.lat,
              lng: p.lng,
            });
            showToast('Đã lưu Cơ quan');
          }}
          onSaveParkedPlace={() => {
            const p = userLocation ?? center;
            const item: PlaceItem = {
              id: 'saved-parked-car',
              name: 'Vị trí đỗ xe 🅿️',
              category: 'Đỗ xe',
              address: liveSync?.currentAddress || `${p.lat.toFixed(5)}, ${p.lng.toFixed(5)}`,
              lat: p.lat,
              lng: p.lng,
            };
            setParkedPlace(item);
            showToast('Đã ghim 🅿️ Vị trí đỗ xe');
            return item;
          }}
          onSaveFavorite={(label) => {
            const p = userLocation ?? center;
            const cleanName = label?.trim() || roadIntel?.roadName || `Điểm hay đến #${favoritePlaces.length + 1}`;
            const item: PlaceItem = {
              id: `fav-${Date.now()}`,
              name: cleanName,
              category: 'Hay đến',
              address: liveSync?.currentAddress || `${p.lat.toFixed(5)}, ${p.lng.toFixed(5)}`,
              lat: p.lat,
              lng: p.lng,
            };
            setFavoritePlaces((prev) => [item, ...prev.filter((x) => x.name.toLowerCase() !== cleanName.toLowerCase())].slice(0, 20));
            return item;
          }}
          onRemoveFavorite={(id) => {
            setFavoritePlaces((prev) => prev.filter((x) => x.id !== id));
          }}
          onChangeVoiceLevel={(lvl: VoiceCoachLevel) => {
            setSettings((prev) => ({ ...prev, voiceCoachLevel: lvl }));
            showToast(`Giọng nói: ${VOICE_COACH_LEVELS[lvl].label}`);
          }}
          onToggleEndurance={() => {
            setSettings((prev) => {
              const nextVal = !prev.enduranceBatteryMode;
              showToast(nextVal ? '🔋 Đã bật Chế độ Đi phượt tiết kiệm pin' : '⚡ Đã tắt tiết kiệm pin • 100% GPS');
              return { ...prev, enduranceBatteryMode: nextVal };
            });
          }}
          onClose={() => setShowWatch3D(false)}
        />
      )}

      {showCockpitHud && (
        <CockpitHudModal
          isOpen={showCockpitHud}
          onClose={() => setShowCockpitHud(false)}
          speedKmh={activeSpeedKmh}
          roadIntel={roadIntel}
          travelMode={travelMode}
          onChangeTravelMode={(m) => setTravelMode(m)}
          distanceUnit={settings.distanceUnit}
          toleranceKmh={settings.speedToleranceKmh}
          nearbySigns={nearbySigns}
          userLocation={userLocation}
          center={center}
          bearing={bearing}
          gpsAccuracyMeters={gpsAccuracyMeters}
          currentAddress={liveSync?.currentAddress ?? null}
          settings={settings}
          activeStep={currentStep}
          distanceToTurnMeters={isNavigating ? distanceToCurrentStepMeters : null}
          onSelectSign={(alert) => {
            setShowCockpitHud(false);
            moveCamera({ lat: alert.lat, lng: alert.lng }, Math.max(zoom, 17));
            showToast(`${alert.signCode}: ${alert.title}`);
          }}
        />
      )}
    </div>
  );
}

export default App;
