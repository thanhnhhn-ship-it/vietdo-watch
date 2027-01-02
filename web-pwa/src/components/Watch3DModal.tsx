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
  Home,
  Building2,
  Navigation,
  Trash2,
  CornerUpRight,
  Fuel,
  CloudRain,
  ShieldAlert,
  CarFront,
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
  type PlaceItem,
  type RoadAlertItem,
  type RoadSpeedIntel,
  type TravelMode,
} from '../types';

type WatchTab = 'map' | 'voice' | 'favorites';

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

/** Giao diện Apple Watch 3D Ultra sống động: Bản đồ 3D + Mũi tên nhìn-là-biết + Ra lệnh giọng nói + Điểm hay đến ★ + Chế độ Luôn sáng */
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
  onClose,
}) => {
  const [activeTab, setActiveTab] = useState<WatchTab>('map');
  const [watchCenter, setWatchCenter] = useState<LatLng>(userLocation ?? center);
  const [watchZoom, setWatchZoom] = useState<number>(Math.max(zoom, 15.8));
  const [watchBearing, setWatchBearing] = useState<number>(0);
  const [watch3D, setWatch3D] = useState<boolean>(true);
  const [watchTick, setWatchTick] = useState<number>(0);

  // Chế độ luôn chạy, luôn sáng màn hình & Khóa cảm ứng đi mưa (v6.0)
  const [alwaysAwake, setAlwaysAwake] = useState<boolean>(true);
  const [aodPreview, setAodPreview] = useState<boolean>(false);
  const [rainGuard, setRainGuard] = useState<boolean>(false);
  const [clockText, setClockText] = useState<string>(() =>
    new Date().toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' })
  );
  const wakeLockRef = useRef<{ release: () => Promise<void> } | null>(null);

  // Trạng thái ra lệnh giọng nói tiếng Việt
  const [isListening, setIsListening] = useState<boolean>(false);
  const [voiceTranscript, setVoiceTranscript] = useState<string>('');
  const [voiceStatus, setVoiceStatus] = useState<string>('Chạm micro và nói: "Về nhà", "Ghim đỗ xe", "Tìm cây xăng"...');
  const [isProcessingVoice, setIsProcessingVoice] = useState<boolean>(false);
  const [favInput, setFavInput] = useState<string>('');
  const [watchNotice, setWatchNotice] = useState<string | null>(null);
  const recognitionRef = useRef<SpeechRecognitionLike | null>(null);

  // Giữ đồng hồ sống & màn hình luôn sáng liên tục
  useEffect(() => {
    const id = window.setInterval(() => {
      setClockText(new Date().toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' }));
    }, 10000);
    return () => window.clearInterval(id);
  }, []);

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
          // Bỏ qua nếu trình duyệt không cấp Wake Lock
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

  const effectiveLimit =
    travelMode === 'motorbike'
      ? (roadIntel?.motorbikeLimitKmh ?? 50)
      : (roadIntel?.carLimitKmh ?? 50);
  const isOverspeed = speedKmh > effectiveLimit + 3;
  const nearest = nearbySigns[0];
  const primaryStep = activeRoute?.steps?.[0];
  const stepDistMeters = primaryStep
    ? haversineMeters(userLocation ?? watchCenter, { lat: primaryStep.lat, lng: primaryStep.lng }) || primaryStep.distanceMeters
    : 0;
  const turnProgressPct = activeRoute
    ? Math.max(12, Math.min(100, Math.round((1 - Math.min(stepDistMeters, 300) / 300) * 100)))
    : 0;
  // Mũi tên đổi màu theo độ gấp khoảng cách rẽ (>250m xanh, 80-250m vàng, <80m đỏ)
  const urgencyColor = activeRoute
    ? stepDistMeters < 80
      ? '#f87171'
      : stepDistMeters <= 250
        ? '#fde047'
        : '#4ade80'
    : '#4ade80';
  const emergencyPos = userLocation ?? center;

  const flashWatchNotice = (msg: string) => {
    setWatchNotice(msg);
    window.setTimeout(() => {
      setWatchNotice((cur) => (cur === msg ? null : cur));
    }, 2600);
  };

  const nudgeCamera = (nextCenter: LatLng, nextZoom: number, nextBearing = watchBearing) => {
    setWatchCenter(nextCenter);
    setWatchZoom(nextZoom);
    setWatchBearing(nextBearing);
    setWatchTick((t) => t + 1);
  };

  async function executeVietnameseVoiceCommand(rawText: string) {
    const trimmed = rawText.trim();
    if (!trimmed) return;
    setVoiceTranscript(trimmed);
    const lower = trimmed.toLowerCase();

    if (lower.includes('tìm xe') || lower.includes('xe ở đâu') || lower.includes('về chỗ đỗ')) {
      if (parkedPlace) {
        setVoiceStatus(`Đang dẫn đường tới vị trí đỗ xe...`);
        speakGuidance('Đang dẫn đường về vị trí đỗ xe của bạn.', settings, true);
        await onNavigateToPlace(parkedPlace);
        nudgeCamera({ lat: parkedPlace.lat, lng: parkedPlace.lng }, 16.5, 0);
        setActiveTab('map');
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
        setActiveTab('map');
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
        setActiveTab('map');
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

    // Tìm địa chỉ / tiện ích và dẫn đường ngay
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
        speakGuidance(`Bắt đầu dẫn đường đến ${dest.name}.`, settings, true);
        await onNavigateToPlace(dest);
        nudgeCamera({ lat: dest.lat, lng: dest.lng }, 16.2, 0);
        setActiveTab('map');
        flashWatchNotice(`Đi tới ${dest.name}`);
      } else {
        setVoiceStatus(`Không tìm thấy "${query || trimmed}". Hãy thử nói tên đường cụ thể.`);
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
      setVoiceStatus('Đang nghe tiếng Việt... Hãy nói địa chỉ hoặc lệnh!');
      rec.start();
    } catch {
      setIsListening(false);
      setVoiceStatus('Không thể bật micro — hãy chạm các lệnh nhanh bên dưới.');
    }
  }

  function copyEmergencyCoords() {
    const text = `${emergencyPos.lat.toFixed(5)}°N, ${emergencyPos.lng.toFixed(5)}°E`;
    if (navigator.clipboard?.writeText) {
      void navigator.clipboard.writeText(text).catch(() => {});
    }
    flashWatchNotice(`Đã chép WGS-84: ${text}`);
  }

  return (
    <div className="watch-modal-backdrop" role="dialog" aria-modal="true" aria-label="Giao diện Apple Watch 3D">
      <div className="watch-modal-shell">
        <div className="watch-modal-header">
          <div className="watch-modal-title-row">
            <DongSonCrestSvg size={24} />
            <div>
              <h3>Apple Watch 3D • ViệtĐồ v6.0</h3>
              <p>QCVN 41 động • Đỗ xe 🅿️ • Khóa mưa • Luôn sáng</p>
            </div>
          </div>
          <button type="button" className="icon-btn" onClick={onClose} aria-label="Đóng xem Apple Watch 3D">
            <X size={18} />
          </button>
        </div>

        {/* Thanh chuyển nhanh 3 chế độ Watch: Bản đồ 3D • Giọng nói • Hay đến ★ */}
        <div className="watch-mode-tabs" role="tablist">
          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 'map'}
            className={`watch-tab-btn ${activeTab === 'map' ? 'active' : ''}`}
            onClick={() => setActiveTab('map')}
          >
            <MapIcon size={13} /> Bản đồ 3D
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 'voice'}
            className={`watch-tab-btn ${activeTab === 'voice' ? 'active' : ''}`}
            onClick={() => setActiveTab('voice')}
          >
            <Mic size={13} /> Giọng nói
          </button>
          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 'favorites'}
            className={`watch-tab-btn ${activeTab === 'favorites' ? 'active' : ''}`}
            onClick={() => setActiveTab('favorites')}
          >
            <Star size={13} /> Hay đến ({favoritePlaces.length})
          </button>
        </div>

        <div className="watch-case-wrap">
          {/* Vỏ khung Apple Watch Ultra 49mm Titanium */}
          <div className="watch-bezel">
            <div className="watch-screen">
              {/* TAB 1: BẢN ĐỒ 3D TRỰC TIẾP + CHẾ ĐỘ LUÔN SÁNG AOD */}
              {activeTab === 'map' && (
                <>
                  {aodPreview ? (
                    <div className="watch-aod-screen">
                      <div className="watch-aod-badge">
                        <span className="vn-live-pulse" />
                        <span>LUÔN SÁNG • OLED</span>
                      </div>
                      <div className="watch-aod-arrow" style={{ color: urgencyColor }}>
                        {activeRoute ? <CornerUpRight size={44} /> : <Navigation size={40} />}
                      </div>
                      <div className="watch-aod-dist" style={{ color: isOverspeed ? '#f87171' : urgencyColor }}>
                        {activeRoute
                          ? formatDistance(stepDistMeters, settings.distanceUnit)
                          : `${Math.round(speedKmh)} km/h`}
                      </div>
                      {activeRoute && (
                        <div className="watch-aod-bar">
                          <span style={{ width: `${turnProgressPct}%`, background: urgencyColor }} />
                        </div>
                      )}
                      <div className="watch-aod-street">
                        {activeRoute
                          ? primaryStep?.instruction || activeRoute.destination.name
                          : roadIntel?.roadName || 'Sẵn sàng dẫn đường 3D'}
                      </div>
                      <div className="watch-aod-meta">
                        <span>P.127: {effectiveLimit}</span>
                        <span>•</span>
                        <span>{activeRoute ? formatDuration(activeRoute.totalDurationSeconds) : clockText}</span>
                      </div>
                    </div>
                  ) : (
                    <>
                      <div className="watch-map-surface">
                        <Viet3DMapCanvas
                          center={watchCenter}
                          zoom={watchZoom}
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
                          isNavigating={Boolean(activeRoute)}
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

                      {/* Bảng chỉ hướng nhìn-là-biết đổi màu theo độ gấp khoảng cách rẽ */}
                      {activeRoute ? (
                        <div className="watch-glance-banner">
                          <div className="watch-glance-row">
                            <div className="watch-glance-ico" style={{ color: urgencyColor }}>
                              <CornerUpRight size={20} />
                            </div>
                            <div className="watch-glance-copy">
                              <strong>{formatDistance(stepDistMeters, settings.distanceUnit)}</strong>
                              <span>{primaryStep?.instruction || activeRoute.destination.name}</span>
                            </div>
                          </div>
                          <div className="watch-glance-bar">
                            <span style={{ width: `${turnProgressPct}%`, background: urgencyColor }} />
                          </div>
                        </div>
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

                      {/* Lớp khóa cảm ứng đi mưa chống giọt nước bấm nhầm */}
                      {rainGuard && (
                        <div className="watch-rain-overlay" aria-label="Đang bật khóa cảm ứng đi mưa">
                          <span className="watch-rain-pill">
                            <CloudRain size={11} /> Khóa mưa • Chống chạm nhầm
                          </span>
                        </div>
                      )}

                      {watchNotice && <div className="watch-mini-toast">{watchNotice}</div>}

                      {/* Cụm Tốc độ P.127 động + Biển báo QCVN 41 + GPS */}
                      <div className="watch-hud-bottom">
                        <div className={`watch-speed-pill ${isOverspeed ? 'overspeed' : ''}`}>
                          <VietTrafficSignSvg kind="speed_sign" speedLimit={effectiveLimit} size={26} />
                          <div className="watch-speed-val">
                            <strong>{Math.round(speedKmh)}</strong>
                            <span>km/h</span>
                          </div>
                        </div>

                        {nearest ? (
                          <div className="watch-alert-mini">
                            <VietTrafficSignSvg kind={nearest.alert.kind} speedLimit={nearest.alert.speedLimitKmh} size={18} />
                            <span>
                              {nearest.alert.signCode} • {formatDistance(nearest.distanceMeters, settings.distanceUnit)}
                            </span>
                          </div>
                        ) : (
                          <button
                            type="button"
                            className="watch-fav-mini"
                            onClick={() => setActiveTab('favorites')}
                          >
                            <Star size={11} /> Hay đến
                          </button>
                        )}

                        <button
                          type="button"
                          className="watch-gps-mini"
                          onClick={() => nudgeCamera(userLocation ?? center, 16.2, 0)}
                          aria-label="Về tâm vị trí trên Watch"
                        >
                          <LocateFixed size={13} />
                        </button>
                      </div>
                    </>
                  )}
                </>
              )}

              {/* TAB 2: RA LỆNH GIỌNG NÓI TIẾNG VIỆT TRÊN APPLE WATCH */}
              {activeTab === 'voice' && (
                <div className="watch-panel-screen">
                  <div className="watch-panel-head">
                    <span>🎙️ Ra lệnh Giọng nói</span>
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
                    <button type="button" onClick={() => void executeVietnameseVoiceCommand('Ghim đỗ xe')}>
                      <CarFront size={11} /> Ghim xe 🅿️
                    </button>
                    <button type="button" onClick={() => void executeVietnameseVoiceCommand('Tìm xe')}>
                      <Navigation size={11} /> Tìm xe
                    </button>
                    <button type="button" onClick={() => void executeVietnameseVoiceCommand('Tìm cây xăng')}>
                      <Fuel size={11} /> Cây xăng
                    </button>
                    <button type="button" onClick={() => void executeVietnameseVoiceCommand('Lưu điểm này')}>
                      <Star size={11} /> Lưu điểm ★
                    </button>
                  </div>
                </div>
              )}

              {/* TAB 3: ĐIỂM HAY ĐẾN ★ • ĐỖ XE 🅿️ • KHẨN CẤP WGS-84 */}
              {activeTab === 'favorites' && (
                <div className="watch-panel-screen watch-fav-screen">
                  <div className="watch-panel-head">
                    <span>★ Hay đến & 🅿️ Đỗ xe</span>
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
                          setActiveTab('map');
                          flashWatchNotice('Đang đi về Nhà');
                        } else {
                          onSaveHome();
                          flashWatchNotice('Đã lưu Nhà riêng');
                        }
                      }}
                    >
                      <Home size={13} /> {homePlace ? 'Về Nhà' : 'Lưu Nhà'}
                    </button>
                    <button
                      type="button"
                      className="watch-hw-btn work"
                      onClick={() => {
                        if (workPlace) {
                          void onNavigateToPlace(workPlace);
                          nudgeCamera({ lat: workPlace.lat, lng: workPlace.lng }, 16.2, 0);
                          setActiveTab('map');
                          flashWatchNotice('Đang đi Cơ quan');
                        } else {
                          onSaveWork();
                          flashWatchNotice('Đã lưu Cơ quan');
                        }
                      }}
                    >
                      <Building2 size={13} /> {workPlace ? 'Cơ quan' : 'Lưu C.Q'}
                    </button>
                  </div>

                  {/* Hàng Ghim vị trí đỗ xe / Tìm lại xe 1 chạm */}
                  <div className="watch-park-row">
                    {parkedPlace ? (
                      <>
                        <button
                          type="button"
                          className="watch-park-btn find"
                          onClick={() => {
                            void onNavigateToPlace(parkedPlace);
                            nudgeCamera({ lat: parkedPlace.lat, lng: parkedPlace.lng }, 16.5, 0);
                            setActiveTab('map');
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
                      placeholder="Tên điểm hay đến..."
                      maxLength={20}
                    />
                    <button type="submit" aria-label="Lưu vị trí hiện tại">
                      <Plus size={14} />
                    </button>
                  </form>

                  <div className="watch-fav-list">
                    {favoritePlaces.length === 0 ? (
                      <div className="watch-fav-empty">
                        Nhập tên hoặc bấm <strong>+</strong> để lưu vị trí làm Điểm hay đến ★.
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
                              setActiveTab('map');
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

                  {/* Tọa độ cứu hộ khẩn cấp chuẩn WGS-84 */}
                  <button
                    type="button"
                    className="watch-sos-box"
                    onClick={copyEmergencyCoords}
                    title="Chạm để sao chép tọa độ cứu hộ WGS-84"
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

        {/* Thanh điều khiển Luôn sáng (Wake Lock), Khóa mưa & Always-On OLED */}
        <div className="watch-modal-footer watch-modal-footer-3">
          <button
            type="button"
            className={`btn-secondary watch-awake-btn ${alwaysAwake ? 'active' : ''}`}
            onClick={() => setAlwaysAwake((v) => !v)}
          >
            <Sun size={13} /> {alwaysAwake ? 'Sáng: BẬT' : 'Sáng: TẮT'}
          </button>
          <button
            type="button"
            className={`btn-secondary watch-rain-btn ${rainGuard ? 'active' : ''}`}
            onClick={() => {
              setActiveTab('map');
              setAodPreview(false);
              setRainGuard((v) => !v);
            }}
          >
            <CloudRain size={13} /> {rainGuard ? 'Mở khóa' : 'Khóa mưa'}
          </button>
          <button
            type="button"
            className={`btn-secondary ${aodPreview ? 'watch-awake-btn active' : ''}`}
            onClick={() => {
              setActiveTab('map');
              setAodPreview((v) => !v);
            }}
          >
            {aodPreview ? 'Bản đồ 3D' : 'Always-On'}
          </button>
        </div>
      </div>
    </div>
  );
};
