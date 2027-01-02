import React, { useEffect, useRef, useState } from 'react';
import {
  X,
  Plus,
  Minus,
  Compass,
  LocateFixed,
  Mic,
  MicOff,
  Star,
  Map as MapIcon,
  Sun,
  Moon,
  Home,
  Building2,
  Navigation,
  Trash2,
  CornerUpRight,
  CornerUpLeft,
  ArrowUp,
  RotateCcw,
  Fuel,
  Wrench,
  CloudRain,
  ShieldAlert,
  CarFront,
  Volume2,
  Share2,
  Play,
  Square,
  Zap,
} from 'lucide-react';
import { Viet3DMapCanvas } from './Viet3DMapCanvas';
import {
  DongSonCrestSvg,
  VietTrafficSignSvg,
  type NearbySignDisplay,
} from './VietnamTrafficSigns';
import {
  formatDistance,
  formatDuration,
  haversineMeters,
  speakGuidance,
  type AppSettings,
  type ComputedRoute,
  type LatLng,
  type LiveWeatherInfo,
  type PlaceItem,
  type RoadAlertItem,
  type RoadSpeedIntel,
  type TravelMode,
  type VoiceCoachLevel,
} from '../types';
import { nextVoiceCoachLevel, VOICE_COACH_LEVELS } from '../utils/voiceCoach';

type WatchTab = 'moto' | 'map' | 'voice' | 'favorites';

interface Watch3DModalProps {
  center: LatLng;
  zoom: number;
  tileVersion: number;
  settings: AppSettings;
  userLocation: LatLng | null;
  gpsAccuracyMeters: number | null;
  speedKmh: number;
  travelMode: TravelMode;
  roadIntel: RoadSpeedIntel | null;
  roadAlerts: RoadAlertItem[];
  nearbySigns: NearbySignDisplay[];
  weather: LiveWeatherInfo | null;
  homePlace: PlaceItem | null;
  workPlace: PlaceItem | null;
  parkedPlace: PlaceItem | null;
  favoritePlaces: PlaceItem[];
  selectedPlace: PlaceItem | null;
  activeRoute: ComputedRoute | null;
  onNavigateToPlace: (place: PlaceItem) => Promise<void>;
  onSaveHome: () => void;
  onSaveWork: () => void;
  onSaveParkedPlace: () => PlaceItem;
  onSaveFavorite: (label?: string) => PlaceItem;
  onRemoveFavorite: (id: string) => void;
  onChangeVoiceLevel?: (level: VoiceCoachLevel) => void;
  onToggleEndurance?: () => void;
  onClose: () => void;
}

interface SpeechRecognitionLike {
  lang: string;
  interimResults: boolean;
  maxAlternatives: number;
  onresult: ((ev: { results: ArrayLike<ArrayLike<{ transcript: string }>> }) => void) | null;
  onerror: (() => void) | null;
  onend: (() => void) | null;
  start: () => void;
  stop: () => void;
}

interface MotoDemoStage {
  distMeters: number;
  maneuver: 'right' | 'left' | 'straight' | 'uturn';
  street: string;
  nextStreet: string;
  laneHint: string;
  speedKmh: number;
  etaText: string;
  remainText: string;
  alertBadge?: string;
}

const MOTO_DEMO_STAGES: MotoDemoStage[] = [
  {
    distMeters: 310,
    maneuver: 'straight',
    street: 'Đi thẳng đường Giải Phóng',
    nextStreet: 'Rẽ phải vào Trần Đại Nghĩa',
    laneHint: 'Giữ làn xe máy bên phải',
    speedKmh: 42,
    etaText: '9 phút',
    remainText: '3.4 km',
  },
  {
    distMeters: 110,
    maneuver: 'right',
    street: 'Rẽ phải vào Trần Đại Nghĩa',
    nextStreet: 'Rẽ trái vào Lê Thanh Nghị',
    laneHint: 'Áp sát làn phải • Xi-nhan phải',
    speedKmh: 36,
    etaText: '8 phút',
    remainText: '3.1 km',
    alertBadge: 'CAM 180m • Camera AI đèn đỏ',
  },
  {
    distMeters: 45,
    maneuver: 'left',
    street: 'Rẽ trái vào Lê Thanh Nghị',
    nextStreet: 'Đi thẳng 450m tới đích',
    laneHint: 'Áp sát làn trái • Xi-nhan trái',
    speedKmh: 24,
    etaText: '7 phút',
    remainText: '2.6 km',
  },
];

function inferDirectionKind(maneuver?: string, instruction?: string): 'left' | 'right' | 'uturn' | 'straight' {
  const s = `${maneuver || ''} ${instruction || ''}`.toLowerCase();
  if (s.includes('quay đầu') || s.includes('uturn') || s.includes('u-turn')) return 'uturn';
  if (s.includes('trái') || s.includes('left')) return 'left';
  if (s.includes('phải') || s.includes('right')) return 'right';
  return 'straight';
}

function renderTurnIcon(kind: 'left' | 'right' | 'uturn' | 'straight', size: number) {
  if (kind === 'left') return <CornerUpLeft size={size} strokeWidth={2.8} />;
  if (kind === 'right') return <CornerUpRight size={size} strokeWidth={2.8} />;
  if (kind === 'uturn') return <RotateCcw size={size} strokeWidth={2.8} />;
  return <ArrowUp size={size} strokeWidth={2.8} />;
}

/** Giao diện Apple Watch Moto HUD v6.5: Buồng lái xe máy 0.5 giây, Chế độ Nắng gắt, Khóa mưa, Pit-Stop & Bản đồ 3D */
export const Watch3DModal: React.FC<Watch3DModalProps> = ({
  center,
  zoom,
  tileVersion,
  settings,
  userLocation,
  gpsAccuracyMeters,
  speedKmh,
  travelMode,
  roadIntel,
  roadAlerts,
  nearbySigns,
  weather,
  homePlace,
  workPlace,
  parkedPlace,
  favoritePlaces,
  selectedPlace,
  activeRoute,
  onNavigateToPlace,
  onSaveHome,
  onSaveWork,
  onSaveParkedPlace,
  onSaveFavorite,
  onRemoveFavorite,
  onChangeVoiceLevel,
  onToggleEndurance,
  onClose,
}) => {
  const [activeTab, setActiveTab] = useState<WatchTab>('moto');
  const [watchCenter, setWatchCenter] = useState<LatLng>(userLocation ?? center);
  const [watchZoom, setWatchZoom] = useState<number>(Math.max(zoom, 16.0));
  const [watchBearing, setWatchBearing] = useState<number>(0);
  const [watch3D, setWatch3D] = useState<boolean>(true);
  const [watchTick, setWatchTick] = useState<number>(0);

  // Chế độ luôn sáng, Chế độ Nắng gắt ngoài trời (Sunlight High-Contrast) & Khóa cảm ứng đi mưa
  const [alwaysAwake, setAlwaysAwake] = useState<boolean>(true);
  const [sunlightMode, setSunlightMode] = useState<boolean>(false);
  const [rainGuard, setRainGuard] = useState<boolean>(false);
  const [motoDemoIndex, setMotoDemoIndex] = useState<number | null>(null);
  const [clockText, setClockText] = useState<string>(() =>
    new Date().toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' })
  );
  const wakeLockRef = useRef<{ release: () => Promise<void> } | null>(null);

  // Trạng thái ra lệnh giọng nói tiếng Việt
  const [isListening, setIsListening] = useState<boolean>(false);
  const [voiceTranscript, setVoiceTranscript] = useState<string>('');
  const [voiceStatus, setVoiceStatus] = useState<string>('Chạm micro và nói: "Về nhà", "Cây xăng", "Sửa xe", "Ghim đỗ xe"...');
  const [isProcessingVoice, setIsProcessingVoice] = useState<boolean>(false);
  const [favInput, setFavInput] = useState<string>('');
  const [watchNotice, setWatchNotice] = useState<string | null>(null);
  const [watchSyncCode] = useState<string>(() => {
    try {
      const saved = localStorage.getItem('vietdo_watch_sync_code');
      if (saved && /^[A-Z0-9]{4,8}$/.test(saved)) return saved;
      const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
      let code = '';
      for (let i = 0; i < 4; i++) code += chars[Math.floor(Math.random() * chars.length)];
      localStorage.setItem('vietdo_watch_sync_code', code);
      return code;
    } catch {
      return 'VN80';
    }
  });
  const recognitionRef = useRef<SpeechRecognitionLike | null>(null);

  useEffect(() => {
    const id = window.setInterval(() => {
      setClockText(new Date().toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' }));
    }, 10000);
    return () => window.clearInterval(id);
  }, []);

  // Tự động chạy vòng mô phỏng 3 cấp độ rẽ khi bật "Mô phỏng xe máy"
  useEffect(() => {
    if (motoDemoIndex === null || activeRoute) return;
    const id = window.setInterval(() => {
      setMotoDemoIndex((prev) => (prev === null ? null : (prev + 1) % MOTO_DEMO_STAGES.length));
    }, 3600);
    return () => window.clearInterval(id);
  }, [motoDemoIndex, activeRoute]);

  useEffect(() => {
    let cancelled = false;
    async function syncWakeLock() {
      if (!alwaysAwake) {
        await wakeLockRef.current?.release().catch(() => {});
        wakeLockRef.current = null;
        return;
      }
      if ('wakeLock' in navigator) {
        try {
          const lock = await (
            navigator as unknown as {
              wakeLock: { request: (t: string) => Promise<{ release: () => Promise<void> }> };
            }
          ).wakeLock.request('screen');
          if (cancelled) {
            await lock.release().catch(() => {});
          } else {
            wakeLockRef.current = lock;
          }
        } catch {
          // Trình duyệt không cấp Wake Lock
        }
      }
    }
    void syncWakeLock();
    return () => {
      cancelled = true;
      wakeLockRef.current?.release().catch(() => {});
      wakeLockRef.current = null;
    };
  }, [alwaysAwake]);

  useEffect(() => {
    return () => {
      recognitionRef.current?.stop();
    };
  }, []);

  const isVehicleForbidden =
    (travelMode === 'motorbike' || travelMode === 'bicycle') && Boolean(roadIntel?.isExpressway);
  const effectiveLimit =
    travelMode === 'motorbike'
      ? (roadIntel?.motorbikeLimitKmh ?? 50)
      : travelMode === 'walking' || travelMode === 'bicycle'
        ? 0
        : (roadIntel?.carLimitKmh ?? 50);

  const demoStage = !activeRoute && motoDemoIndex !== null ? MOTO_DEMO_STAGES[motoDemoIndex] : null;
  const displaySpeed = demoStage ? demoStage.speedKmh : speedKmh;
  const isOverspeed =
    !isVehicleForbidden && effectiveLimit > 0 && displaySpeed > effectiveLimit + 3;

  // Ưu tiên biển báo nguy hiểm theo phương tiện: Cấm xe máy/xe đạp, Camera AI, Ngập úng, Ùn tắc, Đường sắt, Công trường
  const nearestPriority =
    nearbySigns.find((s) =>
      ['no_motorbike', 'no_bicycle', 'camera', 'flood', 'traffic_jam', 'railway', 'construction'].includes(s.alert.kind)
    ) ?? nearbySigns[0];

  const primaryStep = activeRoute?.steps?.[0];
  const nextStep = activeRoute?.steps?.[1];
  const liveStepDistMeters = primaryStep
    ? haversineMeters(userLocation ?? watchCenter, { lat: primaryStep.lat, lng: primaryStep.lng }) ||
      primaryStep.distanceMeters
    : 0;

  const activeDistMeters = demoStage ? demoStage.distMeters : liveStepDistMeters;
  const hasGuidance = Boolean(activeRoute || demoStage);
  const directionKind = demoStage
    ? demoStage.maneuver
    : inferDirectionKind(primaryStep?.maneuver, primaryStep?.instruction);

  const turnProgressPct = hasGuidance
    ? Math.max(12, Math.min(100, Math.round((1 - Math.min(activeDistMeters, 320) / 320) * 100)))
    : 0;

  // Đổi màu 3 cấp theo độ gấp khoảng cách rẽ (>250m xanh ngọc • 80-250m vàng kim • <80m đỏ son)
  const urgencyColor = hasGuidance
    ? activeDistMeters < 80
      ? sunlightMode
        ? '#dc2626'
        : '#f87171'
      : activeDistMeters <= 250
        ? sunlightMode
          ? '#b45309'
          : '#fde047'
        : sunlightMode
          ? '#15803d'
          : '#4ade80'
    : sunlightMode
      ? '#15803d'
      : '#4ade80';

  const showTurnSignal =
    hasGuidance &&
    (travelMode === 'motorbike' || travelMode === 'car' || Boolean(demoStage)) &&
    activeDistMeters <= 140 &&
    (directionKind === 'left' || directionKind === 'right' || directionKind === 'uturn');

  const laneHint = demoStage
    ? demoStage.laneHint
    : directionKind === 'left'
      ? travelMode === 'walking'
        ? 'Rẽ trái qua vạch sang đường'
        : 'Áp sát làn trái • Xi-nhan trái'
      : directionKind === 'right'
        ? travelMode === 'car'
          ? 'Chuyển làn phải • Xi-nhan phải'
          : 'Giữ làn phải • Rẽ phải an toàn'
        : directionKind === 'uturn'
          ? 'Giảm tốc • Quan sát quay đầu'
          : travelMode === 'car'
            ? 'Giữ đúng làn ô tô • Đủ khoảng cách'
            : travelMode === 'bicycle'
              ? 'Đi sát lề phải / làn xe đạp'
              : travelMode === 'walking'
                ? 'Đi trên vỉa hè & vạch sang đường'
                : 'Đi thẳng làn xe máy bên phải';

  const turnTitle = demoStage
    ? demoStage.street
    : activeRoute
      ? primaryStep?.instruction || activeRoute.destination.name
      : roadIntel?.roadName ||
        (travelMode === 'car'
          ? 'Sẵn sàng dẫn đường Ô tô'
          : travelMode === 'bicycle'
            ? 'Sẵn sàng dẫn đường Xe đạp'
            : travelMode === 'walking'
              ? 'Sẵn sàng dẫn đường Đi bộ'
              : 'Sẵn sàng dẫn đường Xe máy');

  const nextTurnTitle = demoStage
    ? demoStage.nextStreet
    : nextStep?.instruction || null;

  const isRaining = Boolean(weather && (weather.rainMm > 0.1 || weather.severity === 'warn' || weather.severity === 'danger'));
  const emergencyPos = userLocation ?? center;

  // Tự động điều chỉnh mức zoom bản đồ 3D theo tốc độ
  const adaptiveZoom = hasGuidance && activeDistMeters < 110
    ? Math.max(watchZoom, 17.2)
    : displaySpeed > 45
      ? Math.min(watchZoom, 15.2)
      : watchZoom;

  const flashWatchNotice = (msg: string) => {
    setWatchNotice(msg);
    window.setTimeout(() => {
      setWatchNotice((cur) => (cur === msg ? null : cur));
    }, 2600);
  };

  // Đẩy trực tiếp trạng thái dẫn đường lên Cầu Đồng Bộ Apple Watch 0đ (/watch?sync=XXXX)
  useEffect(() => {
    const pushBridge = () => {
      const alertText = isVehicleForbidden
        ? travelMode === 'bicycle'
          ? '⛔ P.110a CẤM XE ĐẠP'
          : '⛔ P.104 CẤM XE MÁY'
        : demoStage?.alertBadge
          ? `📷 ${demoStage.alertBadge}`
          : nearestPriority
            ? `${nearestPriority.alert.signCode} ${formatDistance(nearestPriority.distanceMeters, settings.distanceUnit)} • ${nearestPriority.alert.title}`
            : isRaining
              ? `🌧️ ${weather?.label || 'Trời mưa'} • Đường trơn`
              : '';
      const alertLevel = isVehicleForbidden
        ? 'danger'
        : demoStage?.alertBadge || nearestPriority?.alert.kind === 'camera'
          ? 'camera'
          : isRaining
            ? 'rain'
            : '';
      const etaText = demoStage
        ? `${demoStage.etaText} • ${demoStage.remainText}`
        : activeRoute
          ? `${formatDuration(activeRoute.totalDurationSeconds)} • ${formatDistance(activeRoute.totalDistanceMeters, settings.distanceUnit)}`
          : effectiveLimit > 0
            ? `P.127: ${effectiveLimit} km/h`
            : travelMode === 'bicycle'
              ? 'Chế độ Xe đạp'
              : 'Chế độ Đi bộ';
      void fetch(`/api/watch-bridge/${watchSyncCode}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          mode: travelMode,
          direction: directionKind,
          distMeters: activeDistMeters,
          speedKmh: displaySpeed,
          speedLimit: effectiveLimit,
          street: turnTitle,
          nextStreet: nextTurnTitle || '',
          laneCaption: laneHint,
          etaText,
          alertText,
          alertLevel,
          voiceLevel: settings.voiceCoachLevel,
          enduranceMode: settings.enduranceBatteryMode,
          hasGuidance,
          showSignal: showTurnSignal,
          isOverspeed,
          headingDeg: watchBearing,
        }),
      }).catch(() => {});
    };
    pushBridge();
    const id = window.setInterval(pushBridge, settings.enduranceBatteryMode ? 4500 : 2000);
    return () => window.clearInterval(id);
  }, [
    watchSyncCode,
    travelMode,
    directionKind,
    activeDistMeters,
    displaySpeed,
    effectiveLimit,
    turnTitle,
    nextTurnTitle,
    laneHint,
    hasGuidance,
    showTurnSignal,
    isOverspeed,
    isVehicleForbidden,
    isRaining,
    watchBearing,
    demoStage,
    activeRoute,
    nearestPriority,
    weather,
    settings.distanceUnit,
    settings.voiceCoachLevel,
    settings.enduranceBatteryMode,
  ]);

  function shareWatchLiveLink() {
    const watchUrl = `${window.location.origin}/watch?sync=${watchSyncCode}`;
    const msg = `ViệtĐồ Watch Live HUD (Mở ngay trên Apple Watch - 0đ): ${watchUrl}`;
    if (navigator.share) {
      void navigator.share({ title: 'ViệtĐồ Watch HUD', text: msg, url: watchUrl }).catch(() => {
        if (navigator.clipboard?.writeText) void navigator.clipboard.writeText(watchUrl).catch(() => {});
      });
    } else if (navigator.clipboard?.writeText) {
      void navigator.clipboard.writeText(watchUrl).catch(() => {});
    }
    flashWatchNotice(`Đã tạo link Watch (Mã ${watchSyncCode}) — Gửi iMessage để mở!`);
  }

  const nudgeCamera = (nextCenter: LatLng, nextZoom: number, nextBearing = watchBearing) => {
    setWatchCenter(nextCenter);
    setWatchZoom(nextZoom);
    setWatchBearing(nextBearing);
    setWatchTick((t) => t + 1);
  };

  function speakCurrentMotoGuidance() {
    if (!hasGuidance) {
      speakGuidance(`Đang trên ${roadIntel?.roadName || 'lộ trình xe máy'}. Giới hạn tốc độ ${effectiveLimit || 50} ki lô mét trên giờ.`, settings, true);
      flashWatchNotice('Đã đọc thông tin đường qua loa');
      return;
    }
    const signalPrefix = showTurnSignal ? 'Bật xi-nhan, ' : '';
    const distStr = formatDistance(activeDistMeters, settings.distanceUnit);
    speakGuidance(`Sau ${distStr}, ${signalPrefix}${turnTitle}.`, settings, true);
    flashWatchNotice('🔊 Đã đọc chỉ dẫn mũ bảo hiểm');
  }

  async function executeVietnameseVoiceCommand(rawText: string) {
    const trimmed = rawText.trim();
    if (!trimmed) return;
    setVoiceTranscript(trimmed);
    const lower = trimmed.toLowerCase();

    if (lower.includes('nắng gắt') || lower.includes('chế độ nắng')) {
      setSunlightMode((v) => !v);
      setActiveTab('moto');
      flashWatchNotice('Đã chuyển chế độ Nắng gắt');
      return;
    }

    if (lower.includes('tìm xe') || lower.includes('xe ở đâu') || lower.includes('về chỗ đỗ')) {
      if (parkedPlace) {
        setVoiceStatus(`Đang dẫn đường tới vị trí đỗ xe...`);
        speakGuidance('Đang dẫn đường về vị trí đỗ xe của bạn.', settings, true);
        await onNavigateToPlace(parkedPlace);
        nudgeCamera({ lat: parkedPlace.lat, lng: parkedPlace.lng }, 16.5, 0);
        setActiveTab('moto');
        flashWatchNotice('Đang dẫn đường Tìm xe 🅿️');
      } else {
        setVoiceStatus('Chưa có ghim đỗ xe. Hãy nói "Ghim đỗ xe" trước.');
        flashWatchNotice('Chưa có vị trí đỗ xe');
      }
      return;
    }

    if (lower.includes('đỗ xe') || lower.includes('ghim xe') || lower.includes('đậu xe')) {
      const saved = onSaveParkedPlace();
      setVoiceStatus(`Đã ghim 🅿️ "${saved.name}" theo GPS hiện tại.`);
      speakGuidance('Đã ghim vị trí đỗ xe của bạn.', settings, true);
      flashWatchNotice('Đã ghim 🅿️ Vị trí đỗ xe');
      return;
    }

    if (lower.includes('về nhà') || lower === 'nhà' || lower.includes('nhà riêng')) {
      if (homePlace) {
        setVoiceStatus(`Đang dẫn đường về ${homePlace.name}...`);
        speakGuidance('Đang dẫn đường về nhà riêng.', settings, true);
        await onNavigateToPlace(homePlace);
        nudgeCamera({ lat: homePlace.lat, lng: homePlace.lng }, 16.2, 0);
        setActiveTab('moto');
        flashWatchNotice('Đang dẫn đường về Nhà');
      } else {
        onSaveHome();
        setVoiceStatus('Đã lưu vị trí hiện tại làm Nhà riêng.');
        speakGuidance('Đã lưu vị trí hiện tại làm nhà riêng.', settings, true);
        flashWatchNotice('Đã lưu Nhà riêng');
      }
      return;
    }

    if (lower.includes('cơ quan') || lower.includes('đi làm') || lower.includes('công ty')) {
      if (workPlace) {
        setVoiceStatus(`Đang dẫn đường đến ${workPlace.name}...`);
        speakGuidance('Đang dẫn đường tới cơ quan.', settings, true);
        await onNavigateToPlace(workPlace);
        nudgeCamera({ lat: workPlace.lat, lng: workPlace.lng }, 16.2, 0);
        setActiveTab('moto');
        flashWatchNotice('Đang dẫn đường tới Cơ quan');
      } else {
        onSaveWork();
        setVoiceStatus('Đã lưu vị trí hiện tại làm Cơ quan.');
        speakGuidance('Đã lưu vị trí hiện tại làm cơ quan.', settings, true);
        flashWatchNotice('Đã lưu Cơ quan');
      }
      return;
    }

    if (lower.includes('lưu điểm') || lower.includes('lưu vị trí') || lower.includes('đánh dấu')) {
      const cleaned = trimmed
        .replace(/lưu điểm này|lưu vị trí này|lưu điểm|lưu vị trí/gi, '')
        .trim();
      const saved = onSaveFavorite(cleaned || undefined);
      setVoiceStatus(`Đã lưu ★ "${saved.name}" vào Điểm hay đến.`);
      speakGuidance(`Đã lưu ${saved.name} vào điểm hay đến.`, settings, true);
      flashWatchNotice(`Đã lưu ★ ${saved.name}`);
      return;
    }

    if (lower.includes('3d') || lower.includes('2d')) {
      setWatch3D((v) => !v);
      setActiveTab('map');
      flashWatchNotice('Đã đổi góc nhìn 3D / 2D');
      return;
    }

    // Tìm địa chỉ / tiện ích xe máy (cây xăng, sửa xe, vá lốp...) và dẫn đường ngay
    const query = trimmed
      .replace(/^(dẫn đường đến|dẫn đường tới|chỉ đường đến|đi đến|đi tới|tìm đường đến|tìm)\s+/i, '')
      .trim();

    setIsProcessingVoice(true);
    setVoiceStatus(`Đang tìm "${query || trimmed}"...`);
    try {
      const origin = userLocation ?? watchCenter;
      const resp = await fetch('/api/address/resolve', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ text: query || trimmed, center: origin }),
      });
      const data = await resp.json().catch(() => ({}));
      const hits: PlaceItem[] = Array.isArray(data?.places) ? data.places : [];
      if (hits[0]) {
        const dest = hits[0];
        setVoiceStatus(`Dẫn đường đến ${dest.name}`);
        speakGuidance(`Bắt đầu dẫn đường xe máy đến ${dest.name}.`, settings, true);
        await onNavigateToPlace(dest);
        nudgeCamera({ lat: dest.lat, lng: dest.lng }, 16.2, 0);
        setActiveTab('moto');
        flashWatchNotice(`Đi tới ${dest.name}`);
      } else {
        setVoiceStatus(`Không tìm thấy "${query || trimmed}". Thử nói tên đường cụ thể.`);
      }
    } catch {
      setVoiceStatus('Lỗi kết nối khi xử lý lệnh giọng nói.');
    } finally {
      setIsProcessingVoice(false);
    }
  }

  function toggleVoiceListening() {
    if (isListening) {
      recognitionRef.current?.stop();
      setIsListening(false);
      return;
    }

    const win = window as unknown as {
      SpeechRecognition?: new () => SpeechRecognitionLike;
      webkitSpeechRecognition?: new () => SpeechRecognitionLike;
    };
    const SpeechRec = win.SpeechRecognition || win.webkitSpeechRecognition;
    if (!SpeechRec) {
      setVoiceStatus('Trình duyệt chưa hỗ trợ micro trực tiếp — hãy chạm lệnh nhanh bên dưới!');
      return;
    }

    try {
      const rec = new SpeechRec();
      rec.lang = 'vi-VN';
      rec.interimResults = false;
      rec.maxAlternatives = 1;
      rec.onresult = (ev) => {
        const text = ev.results?.[0]?.[0]?.transcript || '';
        setIsListening(false);
        if (text) void executeVietnameseVoiceCommand(text);
      };
      rec.onerror = () => {
        setIsListening(false);
        setVoiceStatus('Chưa nhận được giọng nói — thử chạm lại hoặc chọn lệnh nhanh bên dưới.');
      };
      rec.onend = () => setIsListening(false);
      recognitionRef.current = rec;
      setIsListening(true);
      setVoiceStatus('Đang nghe tiếng Việt... Hãy nói địa chỉ hoặc lệnh xe máy!');
      rec.start();
    } catch {
      setIsListening(false);
      setVoiceStatus('Không thể bật micro — hãy chạm các lệnh nhanh bên dưới.');
    }
  }

  function shareEtaOrEmergency(mode: 'eta' | 'sos') {
    const coordText = `${emergencyPos.lat.toFixed(5)}°N, ${emergencyPos.lng.toFixed(5)}°E`;
    const mapUrl = `https://vietdo-map.cloud.run/?lat=${emergencyPos.lat.toFixed(5)}&lng=${emergencyPos.lng.toFixed(5)}`;
    const text =
      mode === 'eta'
        ? `Mình đang đi xe máy trên ${roadIntel?.roadName || 'lộ trình ViệtĐồ'}${activeRoute ? ` tới ${activeRoute.destination.name} (còn ${formatDuration(activeRoute.totalDurationSeconds)})` : ''}. Vị trí: ${coordText} — ${mapUrl}`
        : `SOS KHẨN CẤP (ViệtĐồ): Tọa độ WGS-84 ${coordText} — ${mapUrl}`;

    if (navigator.share) {
      void navigator.share({ title: 'ViệtĐồ 3D Moto', text }).catch(() => {
        if (navigator.clipboard?.writeText) void navigator.clipboard.writeText(text).catch(() => {});
      });
    } else if (navigator.clipboard?.writeText) {
      void navigator.clipboard.writeText(text).catch(() => {});
    }
    flashWatchNotice(mode === 'eta' ? 'Đã chép tin nhắn ETA cho người thân' : `Đã chép SOS WGS-84: ${coordText}`);
  }

  return (
    <div className="watch-modal-backdrop" role="dialog" aria-modal="true" aria-label="Buồng lái Apple Watch Xe Máy 3D">
      <div className="watch-modal-shell">
        <div className="watch-modal-header">
          <div className="watch-modal-title-row">
            <DongSonCrestSvg size={24} />
            <div>
              <h3>Apple Watch Ultra • v8.1</h3>
              <p>Giọng nói 3 cấp • Pin Phượt • Làn đường • Đồng bộ 0đ</p>
            </div>
          </div>
          <button type="button" className="icon-btn" onClick={onClose} aria-label="Đóng xem Apple Watch Moto HUD">
            <X size={18} />
          </button>
        </div>

        {/* 4 tab chuẩn người lái: Dẫn đường HUD • Bản đồ 3D • Giọng nói • Tiện ích */}
        <div className="watch-mode-tabs watch-mode-tabs-4" role="tablist">
          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 'moto'}
            className={`watch-tab-btn ${activeTab === 'moto' ? 'active' : ''}`}
            onClick={() => setActiveTab('moto')}
          >
            <Navigation size={12} /> Lái xe
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 'map'}
            className={`watch-tab-btn ${activeTab === 'map' ? 'active' : ''}`}
            onClick={() => setActiveTab('map')}
          >
            <MapIcon size={12} /> Bản đồ
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 'voice'}
            className={`watch-tab-btn ${activeTab === 'voice' ? 'active' : ''}`}
            onClick={() => setActiveTab('voice')}
          >
            <Mic size={12} /> Giọng nói
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 'favorites'}
            className={`watch-tab-btn ${activeTab === 'favorites' ? 'active' : ''}`}
            onClick={() => setActiveTab('favorites')}
          >
            <Star size={12} /> Tiện ích
          </button>
        </div>

        <div className="watch-case-wrap">
          {/* Vỏ khung Apple Watch Ultra 49mm Titanium */}
          <div className="watch-bezel">
            <div className={`watch-screen ${sunlightMode ? 'sunlight-mode' : ''}`}>
              {/* TAB 1 (MẶC ĐỊNH): HUD 0.5 GIÂY SIÊU TRỰC QUAN CHO ĐỦ 4 PHƯƠNG TIỆN */}
              {activeTab === 'moto' && (
                <div className={`watch-moto-hud ${sunlightMode ? 'sunlight' : ''}`}>
                  {/* 1. Dải cảnh báo thông minh (P.104 / P.110a / Camera AI / Mưa trơn / Thời tiết) */}
                  {isVehicleForbidden ? (
                    <div className="moto-alert-ribbon danger">
                      <span>
                        {travelMode === 'bicycle'
                          ? '⛔ P.110a CẤM XE ĐẠP • ĐI ĐƯỜNG GOM!'
                          : '⛔ P.104 CẤM XE MÁY • CHUYỂN HƯỚNG!'}
                      </span>
                    </div>
                  ) : demoStage?.alertBadge ? (
                    <div className="moto-alert-ribbon camera">
                      <span>📷 {demoStage.alertBadge}</span>
                    </div>
                  ) : nearestPriority ? (
                    <div className={`moto-alert-ribbon ${nearestPriority.alert.kind === 'camera' || nearestPriority.alert.kind === 'no_motorbike' ? 'camera' : 'info'}`}>
                      <strong>{nearestPriority.alert.signCode}</strong>
                      <span>
                        {formatDistance(nearestPriority.distanceMeters, settings.distanceUnit)} • {nearestPriority.alert.title}
                      </span>
                    </div>
                  ) : isRaining ? (
                    <button
                      type="button"
                      className="moto-alert-ribbon rain"
                      onClick={() => {
                        setRainGuard((v) => !v);
                        flashWatchNotice(rainGuard ? 'Đã tắt Khóa mưa' : 'Đã bật Khóa mưa');
                      }}
                    >
                      <CloudRain size={11} />
                      <span>{weather?.label} • {rainGuard ? 'Đã khóa mưa' : 'Chạm khóa mưa'}</span>
                    </button>
                  ) : (
                    <div className="moto-status-strip">
                      <span className="moto-live-badge">
                        <span className={`watch-awake-dot ${alwaysAwake ? 'on' : ''}`} />
                        {weather ? `${Math.round(weather.tempC)}°C • ${weather.label}` : 'MOTO HUD 0.5s'}
                      </span>
                      <span className="moto-clock">{clockText}</span>
                    </div>
                  )}

                  {/* 2. Khối Mũi tên khổng lồ + Khoảng cách 3 cấp + Nhắc bật xi-nhan (Chạm = Đọc lại qua mũ BH) */}
                  <button
                    type="button"
                    className="moto-primary-card"
                    onClick={speakCurrentMotoGuidance}
                    aria-label="Chạm để đọc lại chỉ dẫn qua loa hoặc tai nghe mũ bảo hiểm"
                  >
                    <div
                      className="moto-arrow-box"
                      style={{
                        color: urgencyColor,
                        borderColor: urgencyColor,
                      }}
                    >
                      {renderTurnIcon(directionKind, 34)}
                    </div>
                    <div className="moto-dist-col">
                      <div className="moto-dist-big" style={{ color: urgencyColor }}>
                        {hasGuidance
                          ? formatDistance(activeDistMeters, settings.distanceUnit)
                          : `${Math.round(displaySpeed)} km/h`}
                      </div>
                      {showTurnSignal ? (
                        <span className="moto-signal-pill">
                          <Zap size={9} /> BẬT XI-NHAN
                        </span>
                      ) : (
                        <div className="moto-lane-row">
                          <span
                            className={`moto-lane-chev ${directionKind === 'left' || directionKind === 'uturn' ? 'on' : ''}`}
                            style={directionKind === 'left' || directionKind === 'uturn' ? { color: urgencyColor } : undefined}
                          >
                            ↖
                          </span>
                          <span
                            className={`moto-lane-chev ${directionKind === 'straight' ? 'on' : ''}`}
                            style={directionKind === 'straight' ? { color: urgencyColor } : undefined}
                          >
                            ↑
                          </span>
                          <span
                            className={`moto-lane-chev ${directionKind === 'right' ? 'on' : ''}`}
                            style={directionKind === 'right' ? { color: urgencyColor } : undefined}
                          >
                            ↗
                          </span>
                          <span className="moto-lane-hint">{laneHint}</span>
                        </div>
                      )}
                    </div>
                  </button>

                  {/* 3. Thanh tiến độ áp sát ngã rẽ dày 6px */}
                  <div className="moto-progress-track">
                    <span
                      style={{
                        width: `${hasGuidance ? turnProgressPct : 22}%`,
                        background: urgencyColor,
                      }}
                    />
                  </div>

                  {/* 4. Tên đường rẽ in đậm + Ngã rẽ kế tiếp + Nút chạy thử dẫn đường xe máy */}
                  <div className="moto-street-card">
                    <div className="moto-street-main">{turnTitle}</div>
                    {nextTurnTitle ? (
                      <div className="moto-street-next">
                        <strong>Tiếp:</strong> <span>{nextTurnTitle}</span>
                      </div>
                    ) : (
                      <div className="moto-demo-row">
                        <button
                          type="button"
                          className={`moto-demo-btn ${motoDemoIndex !== null ? 'running' : ''}`}
                          onClick={() => {
                            if (motoDemoIndex !== null) {
                              setMotoDemoIndex(null);
                              flashWatchNotice('Đã dừng mô phỏng');
                            } else {
                              setMotoDemoIndex(0);
                              flashWatchNotice('Mô phỏng dẫn đường Xe máy 3 cấp');
                            }
                          }}
                        >
                          {motoDemoIndex !== null ? <Square size={9} /> : <Play size={9} />}
                          {motoDemoIndex !== null ? 'Dừng mô phỏng' : 'Chạy thử Moto HUD'}
                        </button>
                        <button
                          type="button"
                          className="moto-voice-mini-btn"
                          onClick={speakCurrentMotoGuidance}
                          aria-label="Đọc lại chỉ dẫn"
                        >
                          <Volume2 size={11} />
                        </button>
                      </div>
                    )}
                  </div>

                  {/* 5. Thanh tốc độ P.127 / P.110a + ETA / Calo / Bước chân + Chuyển nhanh Bản đồ 3D */}
                  <div className={`moto-bottom-bar ${isOverspeed ? 'overspeed' : ''}`}>
                    <VietTrafficSignSvg
                      kind={
                        isVehicleForbidden
                          ? travelMode === 'bicycle'
                            ? 'no_bicycle'
                            : 'no_motorbike'
                          : effectiveLimit > 0
                            ? 'speed_sign'
                            : 'traffic_light'
                      }
                      speedLimit={effectiveLimit || 50}
                      size={26}
                    />
                    <div className="moto-speed-meta">
                      <strong>{Math.round(displaySpeed)} km/h</strong>
                      <span>
                        {demoStage
                          ? `${demoStage.etaText} • ${demoStage.remainText}`
                          : activeRoute
                            ? travelMode === 'walking'
                              ? `👣 ~${Math.round(activeRoute.totalDistanceMeters * 1.32).toLocaleString('vi-VN')} bước`
                              : travelMode === 'bicycle'
                                ? `🔥 ~${Math.max(10, Math.round((activeRoute.totalDistanceMeters / 1000) * 34))} kcal • ${formatDuration(activeRoute.totalDurationSeconds)}`
                                : `${formatDuration(activeRoute.totalDurationSeconds)} • ${formatDistance(activeRoute.totalDistanceMeters, settings.distanceUnit)}`
                            : effectiveLimit > 0
                              ? `P.127: ${effectiveLimit} km/h`
                              : travelMode === 'bicycle'
                                ? 'Chế độ Xe đạp'
                                : 'Chế độ Đi bộ'}
                      </span>
                    </div>
                    <button
                      type="button"
                      className="moto-map-jump-btn"
                      onClick={() => setActiveTab('map')}
                      aria-label="Xem bản đồ 3D"
                      title="Xem bản đồ 3D"
                    >
                      <MapIcon size={12} />
                    </button>
                  </div>

                  {rainGuard && (
                    <div className="watch-rain-overlay" aria-label="Đang bật khóa cảm ứng đi mưa">
                      <span className="watch-rain-pill">
                        <CloudRain size={11} /> Khóa mưa • Chống chạm nhầm
                      </span>
                    </div>
                  )}

                  {watchNotice && <div className="watch-mini-toast">{watchNotice}</div>}
                </div>
              )}

              {/* TAB 2: BẢN ĐỒ 3D TRỰC TIẾP TỰ ĐỘNG ZOOM THEO TỐC ĐỘ */}
              {activeTab === 'map' && (
                <>
                  <div className="watch-map-surface">
                    <Viet3DMapCanvas
                      center={watchCenter}
                      zoom={adaptiveZoom}
                      bearing={watchBearing}
                      cameraTick={watchTick}
                      tileVersion={tileVersion}
                      settings={{
                        ...settings,
                        enable3DMode: watch3D,
                        show3DBuildings: true,
                        show3DTerrain: true,
                        pitch3DDegrees: 62,
                      }}
                      isNavigating={hasGuidance}
                      userLocation={userLocation}
                      gpsAccuracyMeters={gpsAccuracyMeters}
                      places={[]}
                      roadAlerts={roadAlerts}
                      selectedPlace={selectedPlace}
                      homePlace={homePlace}
                      workPlace={workPlace}
                      activeRoute={activeRoute}
                      onSelectPlace={() => {}}
                      onTapCoordinate={() => {}}
                      onCameraChange={(c, z, b) => {
                        setWatchCenter(c);
                        setWatchZoom(z);
                        setWatchBearing(b);
                      }}
                    />
                  </div>

                  {hasGuidance ? (
                    <button
                      type="button"
                      className="watch-glance-banner watch-glance-clickable"
                      onClick={() => setActiveTab('moto')}
                    >
                      <div className="watch-glance-row">
                        <div className="watch-glance-ico" style={{ color: urgencyColor }}>
                          {renderTurnIcon(directionKind, 20)}
                        </div>
                        <div className="watch-glance-copy">
                          <strong>{formatDistance(activeDistMeters, settings.distanceUnit)}</strong>
                          <span>{turnTitle}</span>
                        </div>
                      </div>
                      <div className="watch-glance-bar">
                        <span style={{ width: `${turnProgressPct}%`, background: urgencyColor }} />
                      </div>
                    </button>
                  ) : (
                    <div className="watch-hud-top">
                      <button
                        type="button"
                        className="watch-mic-mini"
                        onClick={() => setActiveTab('voice')}
                        aria-label="Ra lệnh giọng nói"
                      >
                        <Mic size={12} />
                      </button>
                      <span className="watch-road-pill">
                        <span className={`watch-awake-dot ${alwaysAwake ? 'on' : ''}`} />
                        {roadIntel?.roadName || 'ViệtĐồ 3D'}
                      </span>
                      <span className="watch-clock">{clockText}</span>
                    </div>
                  )}

                  {rainGuard && (
                    <div className="watch-rain-overlay" aria-label="Đang bật khóa cảm ứng đi mưa">
                      <span className="watch-rain-pill">
                        <CloudRain size={11} /> Khóa mưa • Chống chạm nhầm
                      </span>
                    </div>
                  )}

                  {watchNotice && <div className="watch-mini-toast">{watchNotice}</div>}

                  <div className="watch-hud-bottom">
                    <div className={`watch-speed-pill ${isOverspeed ? 'overspeed' : ''}`}>
                      <VietTrafficSignSvg
                        kind={
                          isVehicleForbidden
                            ? travelMode === 'bicycle'
                              ? 'no_bicycle'
                              : 'no_motorbike'
                            : effectiveLimit > 0
                              ? 'speed_sign'
                              : 'traffic_light'
                        }
                        speedLimit={effectiveLimit || 50}
                        size={26}
                      />
                      <div className="watch-speed-val">
                        <strong>{Math.round(displaySpeed)}</strong>
                        <span>km/h</span>
                      </div>
                    </div>

                    {nearestPriority ? (
                      <div className="watch-alert-mini">
                        <VietTrafficSignSvg
                          kind={nearestPriority.alert.kind}
                          speedLimit={nearestPriority.alert.speedLimitKmh}
                          size={18}
                        />
                        <span>
                          {nearestPriority.alert.signCode} • {formatDistance(nearestPriority.distanceMeters, settings.distanceUnit)}
                        </span>
                      </div>
                    ) : (
                      <button
                        type="button"
                        className="watch-fav-mini"
                        onClick={() => setActiveTab('moto')}
                      >
                        <Navigation size={11} /> Moto HUD
                      </button>
                    )}

                    <button
                      type="button"
                      className="watch-gps-mini"
                      onClick={() => nudgeCamera(userLocation ?? center, 16.4, 0)}
                      aria-label="Về tâm vị trí trên Watch"
                    >
                      <LocateFixed size={13} />
                    </button>
                  </div>
                </>
              )}

              {/* TAB 3: RA LỆNH GIỌNG NÓI TIẾNG VIỆT (RẢNH TAY MŨ BẢO HIỂM) */}
              {activeTab === 'voice' && (
                <div className="watch-panel-screen">
                  <div className="watch-panel-head">
                    <span>🎙️ Giọng nói Mũ BH</span>
                    <span className="watch-clock">{clockText}</span>
                  </div>

                  <button
                    type="button"
                    className={`watch-voice-orb ${isListening ? 'listening' : ''}`}
                    onClick={toggleVoiceListening}
                    disabled={isProcessingVoice}
                    aria-label="Bắt đầu nói lệnh tiếng Việt"
                  >
                    {isListening ? <MicOff size={24} /> : <Mic size={24} />}
                  </button>

                  <div className="watch-voice-status">
                    {voiceTranscript ? `"${voiceTranscript}"` : voiceStatus}
                  </div>

                  <div className="watch-voice-chips">
                    <button type="button" onClick={() => void executeVietnameseVoiceCommand('Về nhà')}>
                      <Home size={11} /> Về Nhà
                    </button>
                    <button type="button" onClick={() => void executeVietnameseVoiceCommand('Đến cơ quan')}>
                      <Building2 size={11} /> Cơ quan
                    </button>
                    <button type="button" onClick={() => void executeVietnameseVoiceCommand('Tìm cây xăng')}>
                      <Fuel size={11} /> Cây xăng
                    </button>
                    <button type="button" onClick={() => void executeVietnameseVoiceCommand('Tìm sửa xe máy')}>
                      <Wrench size={11} /> Sửa xe
                    </button>
                    <button type="button" onClick={() => void executeVietnameseVoiceCommand('Ghim đỗ xe')}>
                      <CarFront size={11} /> Ghim xe 🅿️
                    </button>
                    <button type="button" onClick={() => void executeVietnameseVoiceCommand('Tìm xe')}>
                      <Navigation size={11} /> Tìm xe
                    </button>
                  </div>
                </div>
              )}

              {/* TAB 4: TIỆN ÍCH XE MÁY (NHÀ / CƠ QUAN / PIT-STOP / ĐỖ XE 🅿️ / CHIA SẺ ETA / SOS) */}
              {activeTab === 'favorites' && (
                <div className="watch-panel-screen watch-fav-screen">
                  <div className="watch-panel-head">
                    <span>🏍️ Tiện ích & 🅿️ Đỗ xe</span>
                    <span className="watch-clock">{clockText}</span>
                  </div>

                  <div className="watch-quick-hw">
                    <button
                      type="button"
                      className="watch-hw-btn home"
                      onClick={() => {
                        if (homePlace) {
                          void onNavigateToPlace(homePlace);
                          nudgeCamera({ lat: homePlace.lat, lng: homePlace.lng }, 16.2, 0);
                          setActiveTab('moto');
                          flashWatchNotice('Đang đi về Nhà');
                        } else {
                          onSaveHome();
                          flashWatchNotice('Đã lưu Nhà riêng');
                        }
                      }}
                    >
                      <Home size={12} /> {homePlace ? 'Về Nhà' : 'Lưu Nhà'}
                    </button>
                    <button
                      type="button"
                      className="watch-hw-btn work"
                      onClick={() => {
                        if (workPlace) {
                          void onNavigateToPlace(workPlace);
                          nudgeCamera({ lat: workPlace.lat, lng: workPlace.lng }, 16.2, 0);
                          setActiveTab('moto');
                          flashWatchNotice('Đang đi Cơ quan');
                        } else {
                          onSaveWork();
                          flashWatchNotice('Đã lưu Cơ quan');
                        }
                      }}
                    >
                      <Building2 size={12} /> {workPlace ? 'Cơ quan' : 'Lưu C.Q'}
                    </button>
                  </div>

                  {/* Trạm dừng Pit-Stop xe máy 1 chạm: Cây xăng • Sửa xe vá lốp */}
                  <div className="watch-pitstop-row">
                    <button
                      type="button"
                      className="watch-pit-btn fuel"
                      onClick={() => void executeVietnameseVoiceCommand('Tìm cây xăng')}
                    >
                      <Fuel size={11} /> Cây xăng
                    </button>
                    <button
                      type="button"
                      className="watch-pit-btn repair"
                      onClick={() => void executeVietnameseVoiceCommand('Tìm sửa xe máy')}
                    >
                      <Wrench size={11} /> Sửa xe
                    </button>
                    <button
                      type="button"
                      className="watch-pit-btn eta"
                      onClick={() => shareEtaOrEmergency('eta')}
                    >
                      <Share2 size={11} /> Gửi ETA
                    </button>
                  </div>

                  {/* Ghim vị trí đỗ xe / Tìm lại xe 1 chạm */}
                  <div className="watch-park-row">
                    {parkedPlace ? (
                      <>
                        <button
                          type="button"
                          className="watch-park-btn find"
                          onClick={() => {
                            void onNavigateToPlace(parkedPlace);
                            nudgeCamera({ lat: parkedPlace.lat, lng: parkedPlace.lng }, 16.5, 0);
                            setActiveTab('moto');
                            flashWatchNotice('Dẫn đường Tìm xe 🅿️');
                          }}
                        >
                          <CarFront size={12} /> Tìm xe 🅿️
                        </button>
                        <button
                          type="button"
                          className="watch-park-btn repin"
                          onClick={() => {
                            onSaveParkedPlace();
                            flashWatchNotice('Đã cập nhật chỗ đỗ xe');
                          }}
                        >
                          Ghim lại
                        </button>
                      </>
                    ) : (
                      <button
                        type="button"
                        className="watch-park-btn pin"
                        onClick={() => {
                          onSaveParkedPlace();
                          flashWatchNotice('Đã ghim 🅿️ Vị trí đỗ xe');
                        }}
                      >
                        <CarFront size={12} /> Ghim vị trí đỗ xe 🅿️
                      </button>
                    )}
                  </div>

                  <form
                    className="watch-add-fav-row"
                    onSubmit={(e) => {
                      e.preventDefault();
                      const saved = onSaveFavorite(favInput);
                      setFavInput('');
                      flashWatchNotice(`Đã lưu ★ ${saved.name}`);
                    }}
                  >
                    <input
                      type="text"
                      value={favInput}
                      onChange={(e) => setFavInput(e.target.value)}
                      placeholder="Lưu điểm hay đến..."
                      maxLength={20}
                    />
                    <button type="submit" aria-label="Lưu vị trí hiện tại">
                      <Plus size={14} />
                    </button>
                  </form>

                  <div className="watch-fav-list">
                    {favoritePlaces.length === 0 ? (
                      <div className="watch-fav-empty">
                        Bấm <strong>+</strong> để lưu vị trí đang xem làm Điểm hay đến ★.
                      </div>
                    ) : (
                      favoritePlaces.map((place) => (
                        <div key={place.id} className="watch-fav-item">
                          <button
                            type="button"
                            className="watch-fav-go"
                            onClick={() => {
                              void onNavigateToPlace(place);
                              nudgeCamera({ lat: place.lat, lng: place.lng }, 16.2, 0);
                              setActiveTab('moto');
                              flashWatchNotice(`Đi tới ${place.name}`);
                            }}
                          >
                            <Star size={11} className="watch-star-ico" />
                            <span>{place.name}</span>
                          </button>
                          <button
                            type="button"
                            className="watch-fav-del"
                            onClick={() => onRemoveFavorite(place.id)}
                            aria-label={`Xóa ${place.name}`}
                          >
                            <Trash2 size={11} />
                          </button>
                        </div>
                      ))
                    )}
                  </div>

                  <button
                    type="button"
                    className="watch-sos-box"
                    onClick={() => shareEtaOrEmergency('sos')}
                    title="Chạm để gửi/chép tọa độ cứu hộ WGS-84"
                  >
                    <ShieldAlert size={11} />
                    <span>
                      SOS: {emergencyPos.lat.toFixed(4)}°N, {emergencyPos.lng.toFixed(4)}°E
                    </span>
                  </button>
                </div>
              )}
            </div>

            {/* Digital Crown bên phải điều chỉnh zoom & xoay góc nhìn 3D */}
            <div className="watch-crown-stack">
              <button
                type="button"
                className="watch-crown-btn"
                onClick={() => nudgeCamera(watchCenter, Math.min(watchZoom + 0.8, 18.2))}
                aria-label="Phóng to Digital Crown"
                title="Xoay Digital Crown phóng to"
              >
                <Plus size={13} />
              </button>
              <button
                type="button"
                className="watch-crown-btn"
                onClick={() => nudgeCamera(watchCenter, Math.max(watchZoom - 0.8, 11))}
                aria-label="Thu nhỏ Digital Crown"
                title="Xoay Digital Crown thu nhỏ"
              >
                <Minus size={13} />
              </button>
              <button
                type="button"
                className="watch-crown-btn accent"
                onClick={() => nudgeCamera(watchCenter, watchZoom, (watchBearing + 45) % 360)}
                aria-label="Xoay góc nhìn 3D"
                title="Xoay góc nhìn 3D 45°"
              >
                <Compass size={13} />
              </button>
            </div>
          </div>
        </div>

        {/* Cầu Đồng Bộ Apple Watch 0đ không cần PC (gửi link iMessage mở thẳng trên đồng hồ) */}
        <div className="watch-bridge-bar">
          <div className="watch-bridge-info">
            <strong>Đồng bộ Apple Watch 0đ • Mã {watchSyncCode}</strong>
            <span>Mở link qua iMessage ngay trên mặt đồng hồ</span>
          </div>
          <button
            type="button"
            className="watch-bridge-send"
            onClick={shareWatchLiveLink}
          >
            <Share2 size={12} /> Gửi Watch
          </button>
        </div>

        {/* Thanh điều khiển đột phá v8.1: Giọng nói 3 cấp độ & Chế độ Đi phượt tiết kiệm pin */}
        <div className="watch-modal-footer" style={{ gridTemplateColumns: '1fr 1fr', marginBottom: 6 }}>
          <button
            type="button"
            className="btn-secondary watch-sun-btn"
            onClick={() => {
              const nextLvl = nextVoiceCoachLevel(settings.voiceCoachLevel);
              onChangeVoiceLevel?.(nextLvl);
              speakGuidance(VOICE_COACH_LEVELS[nextLvl].sampleVi, { ...settings, voiceCoachLevel: nextLvl }, true);
              flashWatchNotice(`🔊 ${VOICE_COACH_LEVELS[nextLvl].shortLabel}`);
            }}
          >
            <Volume2 size={13} /> Giọng: {VOICE_COACH_LEVELS[settings.voiceCoachLevel].shortLabel}
          </button>
          <button
            type="button"
            className={`btn-secondary watch-awake-btn ${settings.enduranceBatteryMode ? 'active' : ''}`}
            onClick={() => {
              onToggleEndurance?.();
              flashWatchNotice(
                settings.enduranceBatteryMode
                  ? '⚡ Tắt Phượt • GPS 100%'
                  : '🔋 Bật Phượt tiết kiệm pin (~2x)'
              );
            }}
          >
            🔋 {settings.enduranceBatteryMode ? 'Phượt: BẬT' : 'Phượt tiết kiệm'}
          </button>
        </div>

        {/* Thanh 3 nút cỡ găng tay: Nắng gắt • Khóa mưa • Luôn sáng */}
        <div className="watch-modal-footer watch-modal-footer-3">
          <button
            type="button"
            className={`btn-secondary watch-sun-btn ${sunlightMode ? 'active' : ''}`}
            onClick={() => {
              setActiveTab('moto');
              setSunlightMode((v) => !v);
            }}
          >
            {sunlightMode ? <Moon size={13} /> : <Sun size={13} />} {sunlightMode ? 'Nền Đêm' : 'Nắng gắt'}
          </button>
          <button
            type="button"
            className={`btn-secondary watch-rain-btn ${rainGuard ? 'active' : ''}`}
            onClick={() => {
              if (activeTab !== 'moto' && activeTab !== 'map') setActiveTab('moto');
              setRainGuard((v) => !v);
            }}
          >
            <CloudRain size={13} /> {rainGuard ? 'Mở khóa' : 'Khóa mưa'}
          </button>
          <button
            type="button"
            className={`btn-secondary watch-awake-btn ${alwaysAwake ? 'active' : ''}`}
            onClick={() => setAlwaysAwake((v) => !v)}
          >
            <Zap size={13} /> {alwaysAwake ? 'Sáng: BẬT' : 'Sáng: TẮT'}
          </button>
        </div>
      </div>
    </div>
  );
};
