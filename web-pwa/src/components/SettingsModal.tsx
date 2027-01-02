import React, { useState } from 'react';
import {
  X,
  RefreshCw,
  Volume2,
  Home,
  Building2,
  Trash2,
  RotateCcw,
  CheckCircle2,
  AlertTriangle,
  Smartphone,
  ShieldCheck,
  KeyRound,
  Palette,
  Gauge,
} from 'lucide-react';
import {
  DEFAULT_SETTINGS,
  speakGuidance,
  type AppSettings,
  type LatLng,
  type LiveSyncSnapshot,
  type PlaceItem,
  type VietThemeId,
} from '../types';
import { DongSonCrestSvg } from './VietnamTrafficSigns';

interface SettingsModalProps {
  settings: AppSettings;
  onChange: (next: AppSettings) => void;
  homePlace: PlaceItem | null;
  workPlace: PlaceItem | null;
  recentCount: number;
  userLocation: LatLng;
  gpsAccuracyMeters: number | null;
  liveSync: LiveSyncSnapshot | null;
  isSyncingLive: boolean;
  onTriggerRealtimeUpdate: () => void;
  onSimulateOverspeed: () => void;
  onOpenWatch3D: () => void;
  onSaveHomeFromGPS: () => void;
  onClearHome: () => void;
  onSaveWorkFromGPS: () => void;
  onClearWork: () => void;
  onClearRecents: () => void;
  onClose: () => void;
}

const THEME_OPTIONS: Array<{
  id: VietThemeId;
  name: string;
  desc: string;
  swatches: [string, string, string];
}> = [
  {
    id: 'son_mai',
    name: 'Sơn Mài Hoàng Thành',
    desc: 'Đỏ son • Vàng kim • Ngà ấm',
    swatches: ['#b91c1c', '#d99b26', '#fdfaf4'],
  },
  {
    id: 'ngoc_bich',
    name: 'Ngọc Bích Hạ Long',
    desc: 'Xanh ngọc • Vàng đồng • Sáng',
    swatches: ['#0f766e', '#d99b26', '#f4fbf9'],
  },
  {
    id: 'pho_co_oled',
    name: 'Đêm Phố Cổ OLED',
    desc: 'Đen sơn mài • Hổ phách dịu mắt',
    swatches: ['#111418', '#f59e0b', '#b91c1c'],
  },
];

export const SettingsModal: React.FC<SettingsModalProps> = ({
  settings,
  onChange,
  homePlace,
  workPlace,
  recentCount,
  userLocation,
  gpsAccuracyMeters,
  liveSync,
  isSyncingLive,
  onTriggerRealtimeUpdate,
  onSimulateOverspeed,
  onOpenWatch3D,
  onSaveHomeFromGPS,
  onClearHome,
  onSaveWorkFromGPS,
  onClearWork,
  onClearRecents,
  onClose,
}) => {
  const [showKey, setShowKey] = useState(false);
  const [testingKey, setTestingKey] = useState(false);
  const [testResult, setTestResult] = useState<{ ok: boolean; msg: string } | null>(null);

  const patch = <K extends keyof AppSettings>(key: K, value: AppSettings[K]) => {
    onChange({ ...settings, [key]: value });
  };

  const formattedSyncTime = liveSync?.syncedAt
    ? new Date(liveSync.syncedAt).toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit', second: '2-digit' })
    : 'Chưa đồng bộ';

  const handleTestKey = async () => {
    const key = settings.googleMapsApiKey.trim();
    if (!key) {
      setTestResult({ ok: false, msg: 'Chưa nhập API Key (bạn vẫn dùng đầy đủ bản đồ miễn phí không cần Key).' });
      return;
    }
    setTestingKey(true);
    setTestResult(null);
    try {
      const resp = await fetch('/api/places/autocomplete', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-User-Maps-Key': key,
        },
        body: JSON.stringify({ input: 'Hoan Kiem', center: userLocation, languageCode: 'vi' }),
      });
      const data = await resp.json().catch(() => ({}));
      if (resp.ok) {
        const count = Array.isArray(data?.suggestions) ? data.suggestions.length : 0;
        setTestResult({ ok: true, msg: `Kết nối Google Places thành công (${count} gợi ý).` });
      } else {
        setTestResult({ ok: false, msg: data?.error || `Lỗi HTTP ${resp.status}` });
      }
    } catch {
      setTestResult({ ok: false, msg: 'Không thể kết nối máy chủ kiểm tra.' });
    } finally {
      setTestingKey(false);
    }
  };

  return (
    <div className="modal-backdrop" role="dialog" aria-modal="true" aria-label="Cài đặt chi tiết">
      <div className="modal-sheet">
        <div className="modal-header">
          <div className="modal-header-brand">
            <DongSonCrestSvg size={26} />
            <div>
              <h2>ViệtĐồ • Cài đặt &amp; Cá nhân hóa</h2>
              <div className="modal-header-sub">Bản sắc Việt • Cảnh báo QCVN 41</div>
            </div>
          </div>
          <button className="icon-btn" onClick={onClose} aria-label="Đóng cài đặt">
            <X size={20} />
          </button>
        </div>

        <div className="modal-body">
          {/* 1. Cá nhân hóa Bản sắc Việt */}
          <section className="settings-card highlight-card">
            <div className="card-title-row">
              <Palette size={18} />
              <h3>Cá nhân hóa Bản sắc Việt</h3>
            </div>

            <div className="theme-picker-grid">
              {THEME_OPTIONS.map((t) => (
                <button
                  key={t.id}
                  type="button"
                  className={`theme-card-btn ${settings.vietTheme === t.id ? 'active' : ''}`}
                  onClick={() => patch('vietTheme', t.id)}
                >
                  <div className="theme-swatches">
                    {t.swatches.map((hex) => (
                      <span key={hex} className="theme-swatch-dot" style={{ backgroundColor: hex }} />
                    ))}
                  </div>
                  <div className="theme-card-name">{t.name}</div>
                  <div className="theme-card-desc">{t.desc}</div>
                </button>
              ))}
            </div>

            <div className="personalize-inputs">
              <label className="field-label">
                Tên hiển thị / Lời chào
                <input
                  type="text"
                  maxLength={24}
                  value={settings.driverName}
                  onChange={(e) => patch('driverName', e.target.value)}
                  placeholder="VD: Anh Thanh, Bác tài..."
                />
              </label>

              <label className="field-label">
                Biển số xe (tùy chọn)
                <input
                  type="text"
                  maxLength={14}
                  value={settings.vehiclePlate}
                  onChange={(e) => patch('vehiclePlate', e.target.value.toUpperCase())}
                  placeholder="VD: 30K-888.88"
                />
              </label>
            </div>
          </section>

          {/* 2. Cảnh báo Tốc độ & Biển báo Giao thông Việt Nam (QCVN 41) */}
          <section className="settings-card">
            <div className="card-title-row">
              <Gauge size={18} />
              <h3>Cảnh báo Tốc độ &amp; Biển báo (QCVN 41)</h3>
            </div>

            <label className="toggle-row">
              <span>Hiển thị đồng hồ tốc độ &amp; biển giới hạn P.127</span>
              <input
                type="checkbox"
                checked={settings.showSpeedHud}
                onChange={(e) => patch('showSpeedHud', e.target.checked)}
              />
            </label>

            <label className="toggle-row">
              <span>Hiển thị thẻ biển báo sắp tới (Camera, Trường học, W.227...)</span>
              <input
                type="checkbox"
                checked={settings.showTrafficSignsHud}
                onChange={(e) => patch('showTrafficSignsHud', e.target.checked)}
              />
            </label>

            <label className="toggle-row">
              <span>Hiển thị biểu tượng biển báo trực tiếp trên bản đồ</span>
              <input
                type="checkbox"
                checked={settings.showRoadAlerts}
                onChange={(e) => patch('showRoadAlerts', e.target.checked)}
              />
            </label>

            <label className="toggle-row">
              <span>Cảnh báo bằng giọng nói khi vượt tốc độ</span>
              <input
                type="checkbox"
                checked={settings.speedVoiceWarningEnabled}
                onChange={(e) => patch('speedVoiceWarningEnabled', e.target.checked)}
              />
            </label>

            <label className="field-label">
              Ngưỡng dung sai cảnh báo quá tốc độ
              <select
                value={settings.speedToleranceKmh}
                onChange={(e) => patch('speedToleranceKmh', Number(e.target.value))}
              >
                <option value={0}>Nghiêm ngặt (+0 km/h — báo ngay khi vượt)</option>
                <option value={3}>Tiêu chuẩn Việt Nam (+3 km/h)</option>
                <option value={5}>Thoải mái (+5 km/h)</option>
              </select>
            </label>

            <button
              type="button"
              className="btn-secondary"
              onClick={() => {
                onClose();
                onSimulateOverspeed();
              }}
            >
              <AlertTriangle size={15} /> Chạy thử cảnh báo vượt tốc độ (5 giây)
            </button>
          </section>

          {/* 3. Trung tâm Cập nhật Độ chính xác Bản đồ Thời gian thực (Miễn phí, KHÔNG cần API Key) */}
          <section className="settings-card">
            <div className="card-title-row">
              <ShieldCheck size={18} />
              <h3>Đồng bộ Bản đồ &amp; Vệ tinh Thời gian thực</h3>
            </div>

            <div className="live-metrics-grid">
              <div className="metric-pill">
                <span className="metric-label">Đồng bộ gần nhất</span>
                <strong>{formattedSyncTime}</strong>
              </div>
              <div className="metric-pill">
                <span className="metric-label">Độ chính xác GPS</span>
                <strong>{gpsAccuracyMeters ? `±${Math.round(gpsAccuracyMeters)} m` : 'Đang hiệu chuẩn'}</strong>
              </div>
              <div className="metric-pill">
                <span className="metric-label">Mặt đường &amp; Thời tiết</span>
                <strong>{liveSync?.weather ? `${liveSync.weather.tempC}°C • ${liveSync.weather.label}` : 'Sẵn sàng'}</strong>
              </div>
              <div className="metric-pill">
                <span className="metric-label">Ảnh vệ tinh 2026</span>
                <strong>
                  {liveSync?.satellite?.sentinelCaptureDate
                    ? `Chụp ${liveSync.satellite.sentinelCaptureDate}`
                    : 'Sentinel-2 mới nhất'}
                </strong>
              </div>
            </div>

            {liveSync?.currentAddress && (
              <p className="hint-text">
                <strong>Vị trí hiện tại:</strong> {liveSync.currentAddress}
              </p>
            )}

            <button
              className="btn-primary-full"
              type="button"
              onClick={onTriggerRealtimeUpdate}
              disabled={isSyncingLive}
            >
              <RefreshCw size={16} className={isSyncingLive ? 'spin-svg' : ''} />
              {isSyncingLive ? 'Đang làm mới GPS, vệ tinh 2026 & biển báo...' : 'Cập nhật độ chính xác bản đồ ngay'}
            </button>

            <label className="field-label">
              Tự động cập nhật dữ liệu thời gian thực
              <select
                value={settings.autoRefreshMinutes}
                onChange={(e) => patch('autoRefreshMinutes', Number(e.target.value))}
              >
                <option value={0}>Tắt (chỉ cập nhật khi bấm tay)</option>
                <option value={2}>Mỗi 2 phút (Siêu nhạy khi đang di chuyển)</option>
                <option value={5}>Mỗi 5 phút (Cân bằng pin &amp; độ chính xác)</option>
                <option value={10}>Mỗi 10 phút (Tiết kiệm pin)</option>
              </select>
            </label>

            <label className="toggle-row">
              <span>Hiển thị dải vệ tinh &amp; thời tiết nhanh</span>
              <input
                type="checkbox"
                checked={settings.showWeatherStrip}
                onChange={(e) => patch('showWeatherStrip', e.target.checked)}
              />
            </label>
          </section>

          {/* 4. Hiển thị 3D Sống động & Lớp bản đồ miễn phí */}
          <section className="settings-card">
            <h3>Hiển thị 3D Sống động &amp; Lớp Bản đồ</h3>

            <label className="field-label">
              Kiểu bản đồ (100% miễn phí, không cần API Key)
              <select
                value={settings.mapEngine}
                onChange={(e) => patch('mapEngine', e.target.value as AppSettings['mapEngine'])}
              >
                <option value="satellite">Vệ tinh 2026 3D (Fusion 30cm + Tòa nhà 3D)</option>
                <option value="osm_voyager">Đường phố Việt Nam 3D (Tòa nhà nổi khối)</option>
                <option value="osm_dark">Ban đêm OLED 3D (Tòa nhà ánh vàng dịu mắt)</option>
                <option value="topo">Địa hình &amp; Đèo núi 3D Việt Nam</option>
                {settings.googleMapsApiKey.trim() && (
                  <option value="google_maps">Google Maps (dùng API Key cá nhân)</option>
                )}
              </select>
            </label>

            <label className="toggle-row">
              <span>Bật chế độ bản đồ 3D nghiêng góc &amp; bầu trời</span>
              <input
                type="checkbox"
                checked={settings.enable3DMode}
                onChange={(e) => patch('enable3DMode', e.target.checked)}
              />
            </label>

            <label className="toggle-row">
              <span>Hiển thị tòa nhà 3D nổi khối Việt Nam</span>
              <input
                type="checkbox"
                checked={settings.show3DBuildings}
                onChange={(e) => patch('show3DBuildings', e.target.checked)}
              />
            </label>

            <label className="toggle-row">
              <span>Hiển thị địa hình đồi núi 3D thực tế</span>
              <input
                type="checkbox"
                checked={settings.show3DTerrain}
                onChange={(e) => patch('show3DTerrain', e.target.checked)}
              />
            </label>

            {settings.enable3DMode && (
              <label className="field-label">
                Góc nghiêng camera 3D: <strong>{settings.pitch3DDegrees}°</strong>
                <input
                  type="range"
                  min={40}
                  max={68}
                  step={2}
                  value={settings.pitch3DDegrees}
                  onChange={(e) => patch('pitch3DDegrees', Number(e.target.value))}
                />
              </label>
            )}

            <label className="toggle-row">
              <span>Luôn hiển thị nhãn Hoàng Sa &amp; Trường Sa (VN)</span>
              <input
                type="checkbox"
                checked={settings.showSovereigntyLabels}
                onChange={(e) => patch('showSovereigntyLabels', e.target.checked)}
              />
            </label>

            <button
              type="button"
              className="btn-secondary"
              onClick={() => {
                onClose();
                onOpenWatch3D();
              }}
            >
              Mở chế độ xem trước Apple Watch 3D
            </button>
          </section>

          {/* 3. Định tuyến & Dẫn đường thông minh */}
          <section className="settings-card">
            <h3>Định tuyến &amp; Dẫn đường Thông minh</h3>

            <label className="field-label">
              Phương tiện mặc định
              <select
                value={settings.defaultTravelMode}
                onChange={(e) => patch('defaultTravelMode', e.target.value as AppSettings['defaultTravelMode'])}
              >
                <option value="motorbike">Xe máy (Tối ưu ngõ nhỏ VN)</option>
                <option value="car">Ô tô (Ưu tiên trục chính, BOT)</option>
                <option value="bicycle">Xe đạp (Đường bằng, tránh cao tốc)</option>
                <option value="walking">Đi bộ (Vỉa hè, công viên, đếm bước)</option>
              </select>
            </label>

            <label className="toggle-row">
              <span>Tránh đường cao tốc (ưu tiên xe máy)</span>
              <input
                type="checkbox"
                checked={settings.avoidHighways}
                onChange={(e) => patch('avoidHighways', e.target.checked)}
              />
            </label>

            <label className="toggle-row">
              <span>Tránh trạm thu phí (BOT)</span>
              <input
                type="checkbox"
                checked={settings.avoidTolls}
                onChange={(e) => patch('avoidTolls', e.target.checked)}
              />
            </label>

            <label className="toggle-row">
              <span>Tránh tuyến phà</span>
              <input
                type="checkbox"
                checked={settings.avoidFerries}
                onChange={(e) => patch('avoidFerries', e.target.checked)}
              />
            </label>

            <label className="field-label">
              Đơn vị đo khoảng cách &amp; tốc độ
              <select
                value={settings.distanceUnit}
                onChange={(e) => patch('distanceUnit', e.target.value as AppSettings['distanceUnit'])}
              >
                <option value="metric">Mét / Kilômét (km/h)</option>
                <option value="imperial">Feet / Dặm (mph)</option>
              </select>
            </label>

            <label className="toggle-row">
              <span>Tự động tính lại đường khi lệch tuyến</span>
              <input
                type="checkbox"
                checked={settings.autoRerouteEnabled}
                onChange={(e) => patch('autoRerouteEnabled', e.target.checked)}
              />
            </label>

            {settings.autoRerouteEnabled && (
              <label className="field-label">
                Ngưỡng phát hiện lệch tuyến
                <select
                  value={settings.rerouteThresholdMeters}
                  onChange={(e) => patch('rerouteThresholdMeters', Number(e.target.value))}
                >
                  <option value={35}>Nhạy (35 m)</option>
                  <option value={55}>Cân bằng (55 m)</option>
                  <option value={80}>Rộng (80 m)</option>
                </select>
              </label>
            )}

            <label className="toggle-row">
              <span>Giữ màn hình iPhone luôn sáng khi dẫn đường</span>
              <input
                type="checkbox"
                checked={settings.keepScreenAwake}
                onChange={(e) => patch('keepScreenAwake', e.target.checked)}
              />
            </label>

            <label className="toggle-row">
              <span>🔋 Chế độ Đi phượt tiết kiệm pin (Endurance)</span>
              <input
                type="checkbox"
                checked={settings.enduranceBatteryMode}
                onChange={(e) => patch('enduranceBatteryMode', e.target.checked)}
              />
            </label>
            <p className="hint-text" style={{ marginTop: -4 }}>
              Giảm tần số GPS &amp; làm mới nền trên đường dài, tự bật lại độ nét cao khi sát ngã rẽ — kéo dài ~2x thời lượng pin iPhone &amp; Apple Watch.
            </p>
          </section>

          {/* 4. Giọng nói chỉ đường 3 cấp độ */}
          <section className="settings-card">
            <div className="card-title-row">
              <Volume2 size={18} />
              <h3>Giọng nói Chỉ đường 3 Cấp độ</h3>
            </div>

            <label className="toggle-row">
              <span>Bật giọng đọc chỉ đường</span>
              <input
                type="checkbox"
                checked={settings.voiceGuidanceEnabled}
                onChange={(e) => patch('voiceGuidanceEnabled', e.target.checked)}
              />
            </label>

            <label className="field-label">
              Cấp độ giọng nói tiếng Việt (v8.2)
              <select
                value={settings.voiceCoachLevel}
                onChange={(e) => patch('voiceCoachLevel', e.target.value as AppSettings['voiceCoachLevel'])}
              >
                <option value="concise">Cấp 1: Xe máy • Ngắn gọn (Tai nghe mũ BH)</option>
                <option value="detailed">Cấp 2: Ô tô • Chi tiết làn &amp; tên phố</option>
                <option value="camera300">Cấp 3: Camera &amp; Biển báo trước 300m</option>
              </select>
            </label>
            <p className="hint-text" style={{ marginTop: -4 }}>
              {settings.voiceCoachLevel === 'concise'
                ? 'Câu lệnh 2–4 từ dứt khoát ("100m, xi-nhan, rẽ phải") tối ưu cho tai nghe mũ bảo hiểm.'
                : settings.voiceCoachLevel === 'detailed'
                  ? 'Đọc đầy đủ làn đường, tên phố, ngã rẽ kế tiếp và tốc độ P.127 cho người lái ô tô.'
                  : 'Yên tĩnh trên đường quen; chủ động báo Camera phạt nguội, biển cấm P.104/P.127 & điểm ngập trước 300m.'}
            </p>

            <label className="field-label">
              Ngôn ngữ giọng đọc
              <select
                value={settings.voiceLanguage}
                onChange={(e) => patch('voiceLanguage', e.target.value as AppSettings['voiceLanguage'])}
              >
                <option value="vi-VN">Tiếng Việt (vi-VN)</option>
                <option value="en-US">English (en-US)</option>
              </select>
            </label>

            <label className="field-label">
              Tốc độ giọng đọc: <strong>{settings.voiceSpeechRate.toFixed(2)}x</strong>
              <input
                type="range"
                min={0.85}
                max={1.25}
                step={0.05}
                value={settings.voiceSpeechRate}
                onChange={(e) => patch('voiceSpeechRate', Number(e.target.value))}
              />
            </label>

            <label className="toggle-row">
              <span>Báo trước ngã rẽ 300m / 120m / 35m</span>
              <input
                type="checkbox"
                checked={settings.announceDistanceThresholds}
                onChange={(e) => patch('announceDistanceThresholds', e.target.checked)}
              />
            </label>

            <button
              className="btn-secondary"
              type="button"
              onClick={() => {
                const sample =
                  settings.voiceLanguage === 'en-US'
                    ? 'In 100 meters, turn right onto Dinh Tien Hoang Street.'
                    : settings.voiceCoachLevel === 'concise'
                      ? '100 mét, xi-nhan, rẽ phải.'
                      : settings.voiceCoachLevel === 'detailed'
                        ? 'Còn 200 mét, đi vào làn phải để rẽ phải vào đường Đinh Tiên Hoàng, sau đó đi thẳng, giới hạn 50 ki lô mét trên giờ.'
                        : 'Cảnh báo! Phía trước 300 mét có camera phạt nguội, tốc độ tối đa 50 ki lô mét trên giờ.';
                speakGuidance(sample, settings, true);
              }}
            >
              Nghe thử cấp độ giọng nói đang chọn
            </button>
          </section>

          {/* 5. Địa điểm Cá nhân & Dữ liệu */}
          <section className="settings-card">
            <h3>Địa điểm Cá nhân &amp; Dữ liệu</h3>

            <div className="saved-place-row">
              <div>
                <div className="saved-title">
                  <Home size={15} color="#16a34a" /> Nhà riêng
                </div>
                <div className="saved-sub">{homePlace ? homePlace.address : 'Chưa lưu'}</div>
              </div>
              <div className="btn-row-compact">
                <button className="small-btn" type="button" onClick={onSaveHomeFromGPS}>
                  Lưu GPS
                </button>
                {homePlace && (
                  <button className="small-btn danger" type="button" onClick={onClearHome}>
                    Xóa
                  </button>
                )}
              </div>
            </div>

            <div className="saved-place-row">
              <div>
                <div className="saved-title">
                  <Building2 size={15} color="#2563eb" /> Cơ quan
                </div>
                <div className="saved-sub">{workPlace ? workPlace.address : 'Chưa lưu'}</div>
              </div>
              <div className="btn-row-compact">
                <button className="small-btn" type="button" onClick={onSaveWorkFromGPS}>
                  Lưu GPS
                </button>
                {workPlace && (
                  <button className="small-btn danger" type="button" onClick={onClearWork}>
                    Xóa
                  </button>
                )}
              </div>
            </div>

            <div className="btn-row">
              <button
                className="btn-danger"
                type="button"
                onClick={onClearRecents}
                disabled={recentCount === 0}
              >
                <Trash2 size={14} /> Xóa lịch sử ({recentCount})
              </button>
              <button
                className="btn-danger"
                type="button"
                onClick={() => onChange({ ...DEFAULT_SETTINGS })}
              >
                <RotateCcw size={14} /> Đặt lại mặc định
              </button>
            </div>
          </section>

          {/* 6. Hướng dẫn thêm ra màn hình chính iPhone */}
          <section className="settings-card">
            <div className="card-title-row">
              <Smartphone size={18} />
              <h3>Mở như App gốc trên iPhone</h3>
            </div>
            <p className="hint-text">
              Trên Safari iPhone: chạm <strong>Chia sẻ (↑)</strong> → <strong>Thêm vào MH chính</strong>. Mọi bản cập nhật mới sẽ tự động hiển thị mà không cần PC.
            </p>
          </section>

          {/* 7. Tùy chọn nâng cao (Không bắt buộc) */}
          <section className="settings-card">
            <details>
              <summary className="details-summary">
                <KeyRound size={15} /> Tùy chọn nâng cao (Không bắt buộc)
              </summary>
              <div className="details-body">
                <label className="field-label">
                  Máy chủ Valhalla tùy chỉnh
                  <input
                    type="url"
                    value={settings.valhallaBaseUrl}
                    onChange={(e) => patch('valhallaBaseUrl', e.target.value)}
                  />
                </label>

                <label className="field-label">
                  Google Maps API Key (chỉ cần nếu bạn có khóa riêng)
                  <div className="input-row">
                    <input
                      type={showKey ? 'text' : 'password'}
                      value={settings.googleMapsApiKey}
                      onChange={(e) => patch('googleMapsApiKey', e.target.value)}
                      placeholder="Để trống để dùng chế độ miễn phí..."
                      autoComplete="off"
                    />
                    <button className="small-btn" type="button" onClick={() => setShowKey((v) => !v)}>
                      {showKey ? 'Ẩn' : 'Hiện'}
                    </button>
                  </div>
                </label>

                {settings.googleMapsApiKey.trim() && (
                  <button className="btn-secondary" type="button" onClick={handleTestKey} disabled={testingKey}>
                    {testingKey ? 'Đang kiểm tra...' : 'Kiểm tra kết nối API Key'}
                  </button>
                )}

                {testResult && (
                  <div className={testResult.ok ? 'status-ok' : 'status-err'} role="alert">
                    {testResult.ok ? <CheckCircle2 size={16} /> : <AlertTriangle size={16} />}
                    <span>{testResult.msg}</span>
                  </div>
                )}
              </div>
            </details>
          </section>

          {/* 8. Giới thiệu & Bản quyền */}
          <section className="settings-card">
            <h3>Giới thiệu &amp; Bản quyền</h3>
            <p className="hint-text">
              <strong>ViệtĐồ 3D v8.2 • WatchOS Ultra Pro</strong> — Góc nhìn giao lộ 3D Smart Junction, Biển gộp làn R.411/R.412 QCVN 41:2019, Cứu hộ khẩn cấp SOS Trắc địa (WGS-84/VN-2000), Giọng nói tiếng Việt 3 cấp độ, Watch Live HUD 0đ &amp; Fold 6 Car Cockpit.
              <br />
              Bản quyền tác giả: <strong>Phạm Ngọc Thanh (Agribank)</strong>.
              <br />
              Chủ quyền biển đảo: Quần đảo Hoàng Sa &amp; Quần đảo Trường Sa (Việt Nam).
              <br />
              Nguồn dữ liệu 3D &amp; vệ tinh: OpenStreetMap, OpenFreeMap 3D (2026), ESA Copernicus Sentinel-2 (2026), Esri World Imagery, AWS Terrain DEM, OpenTopoMap, Open-Meteo.
            </p>
            <div className="btn-row">
              <a className="btn-secondary" href="/privacy" target="_blank" rel="noreferrer">
                Chính sách Quyền riêng tư
              </a>
              <a className="btn-secondary" href="/support" target="_blank" rel="noreferrer">
                Hỗ trợ &amp; Hướng dẫn
              </a>
            </div>
          </section>
        </div>
      </div>
    </div>
  );
};
