import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  X,
  Compass,
  Volume2,
  VolumeX,
  Car,
  Bike,
  FlipHorizontal,
  Copy,
  Check,
  Navigation,
  ShieldAlert,
  Radio,
  Share2,
} from 'lucide-react';
import {
  formatDistance,
  haversineMeters,
  speakGuidance,
  type AppSettings,
  type DistanceUnit,
  type LatLng,
  type RoadAlertItem,
  type RoadSpeedIntel,
  type RouteStepItem,
  type TravelMode,
} from '../types';
import {
  VietTrafficSignSvg,
  VietLaneGuidanceBoardSvg,
  evaluateLaneTarget,
  type NearbySignDisplay,
} from './VietnamTrafficSigns';
import { computeGeodeticInfo, formatSosRescueMessage } from '../utils/geodesy';

interface CockpitHudModalProps {
  isOpen: boolean;
  onClose: () => void;
  speedKmh: number;
  roadIntel: RoadSpeedIntel | null;
  travelMode: TravelMode;
  onChangeTravelMode: (mode: TravelMode) => void;
  distanceUnit: DistanceUnit;
  toleranceKmh: number;
  nearbySigns: NearbySignDisplay[];
  userLocation: LatLng | null;
  center: LatLng;
  bearing: number;
  gpsAccuracyMeters: number | null;
  currentAddress: string | null;
  settings: AppSettings;
  activeStep?: RouteStepItem | null;
  distanceToTurnMeters?: number | null;
  onSelectSign?: (alert: RoadAlertItem) => void;
}

export const CockpitHudModal: React.FC<CockpitHudModalProps> = ({
  isOpen,
  onClose,
  speedKmh,
  roadIntel,
  travelMode,
  onChangeTravelMode,
  distanceUnit,
  toleranceKmh,
  nearbySigns,
  userLocation,
  center,
  bearing,
  gpsAccuracyMeters,
  currentAddress,
  settings,
  activeStep,
  distanceToTurnMeters,
  onSelectSign,
}) => {
  const [isMirrored, setIsMirrored] = useState<boolean>(false);
  const [voiceMuted, setVoiceMuted] = useState<boolean>(!settings.voiceGuidanceEnabled);
  const [copiedGeodesy, setCopiedGeodesy] = useState<boolean>(false);
  const [showGeodesyDetail, setShowGeodesyDetail] = useState<boolean>(false);
  const wakeLockRef = useRef<{ release: () => Promise<void> } | null>(null);

  // Giữ màn hình luôn sáng khi mở HUD Cockpit
  useEffect(() => {
    if (!isOpen) return;

    let isMounted = true;
    async function requestWake() {
      try {
        if ('wakeLock' in navigator && !wakeLockRef.current) {
          const wl = await (navigator as any).wakeLock.request('screen');
          if (isMounted) {
            wakeLockRef.current = wl;
          }
        }
      } catch {
        // Trình duyệt không hỗ trợ WakeLock hoặc bị từ chối
      }
    }
    requestWake();

    return () => {
      isMounted = false;
      if (wakeLockRef.current) {
        wakeLockRef.current.release().catch(() => {});
        wakeLockRef.current = null;
      }
    };
  }, [isOpen]);

  // Tính toán giới hạn tốc độ và trạng thái cảnh báo theo đủ 4 phương tiện
  const effectiveLimitKmh =
    travelMode === 'motorbike'
      ? (roadIntel?.motorbikeLimitKmh ?? 50)
      : travelMode === 'walking' || travelMode === 'bicycle'
        ? 0
        : (roadIntel?.carLimitKmh ?? 50);

  const isMotoOnExpressway =
    (travelMode === 'motorbike' || travelMode === 'bicycle') && Boolean(roadIntel?.isExpressway);
  const displaySpeed = distanceUnit === 'imperial' ? Math.round(speedKmh * 0.621371) : Math.round(speedKmh);
  const displayLimit =
    effectiveLimitKmh > 0
      ? distanceUnit === 'imperial'
        ? Math.round(effectiveLimitKmh * 0.621371)
        : effectiveLimitKmh
      : null;

  const isOverspeed =
    effectiveLimitKmh > 0 && speedKmh > effectiveLimitKmh + Math.max(0, toleranceKmh);
  const isNearLimit =
    !isOverspeed && effectiveLimitKmh > 0 && speedKmh >= effectiveLimitKmh - 4 && speedKmh > 5;

  const modeBadgeLabel =
    travelMode === 'motorbike'
      ? 'XE MÁY'
      : travelMode === 'car'
        ? 'Ô TÔ'
        : travelMode === 'bicycle'
          ? 'XE ĐẠP'
          : 'ĐI BỘ';

  const cycleHudMode = () => {
    const order: TravelMode[] = ['motorbike', 'car', 'bicycle', 'walking'];
    onChangeTravelMode(order[(order.indexOf(travelMode) + 1) % order.length]);
  };

  // Dữ liệu trắc địa & la bàn thời gian thực
  const activeCoord = userLocation ?? center;
  const geodesy = useMemo(() => {
    return computeGeodeticInfo(activeCoord.lat, activeCoord.lng, bearing);
  }, [activeCoord.lat, activeCoord.lng, bearing]);

  if (!isOpen) return null;

  const handleCopyGeodesy = () => {
    const text = formatSosRescueMessage(geodesy, currentAddress);
    navigator.clipboard?.writeText(text);
    setCopiedGeodesy(true);
    setTimeout(() => setCopiedGeodesy(false), 2500);
  };

  const handleToggleVoice = () => {
    setVoiceMuted((prev) => {
      const next = !prev;
      if (!next) {
        speakGuidance('Đã bật hướng dẫn và cảnh báo giọng nói tiếng Việt', settings, true);
      }
      return next;
    });
  };

  return (
    <div className={`vn-cockpit-hud-overlay ${isMirrored ? 'mirrored' : ''}`}>
      {/* Thanh điều khiển trên cùng (Thao tác nhanh, không bị lật gương khi người lái cần chỉnh) */}
      <div className="vn-hud-top-bar">
        <div className="vn-hud-brand">
          <div className="vn-hud-brand-dot live-pulse" />
          <span className="vn-hud-brand-title">VIỆTĐỒ COCKPIT HUD</span>
          <span className="vn-hud-brand-sub">v8.2 • QCVN 41</span>
        </div>

        <div className="vn-hud-actions">
          {/* Nút lật gương chiếu kính lái (Windshield Mirror Mode) */}
          <button
            type="button"
            className={`vn-hud-btn ${isMirrored ? 'active' : ''}`}
            onClick={() => setIsMirrored((m) => !m)}
            title="Bật/Tắt chế độ chiếu phản chiếu kính chắn gió (HUD Mirror)"
          >
            <FlipHorizontal size={18} />
            <span className="vn-hud-btn-label">{isMirrored ? 'ĐANG CHIẾU KÍNH' : 'CHIẾU KÍNH LÁI'}</span>
          </button>

          {/* Đổi phương tiện: Xe máy / Ô tô / Xe đạp / Đi bộ */}
          <button
            type="button"
            className="vn-hud-btn"
            onClick={cycleHudMode}
            title="Đổi loại phương tiện để cập nhật cảnh báo chuẩn QCVN 41"
          >
            {travelMode === 'car' ? <Car size={18} /> : <Bike size={18} />}
            <span className="vn-hud-btn-label">{modeBadgeLabel}</span>
          </button>

          {/* Âm thanh cảnh báo */}
          <button
            type="button"
            className={`vn-hud-btn ${voiceMuted ? 'muted' : ''}`}
            onClick={handleToggleVoice}
            title={voiceMuted ? 'Bật âm thanh cảnh báo' : 'Tắt âm thanh'}
          >
            {voiceMuted ? <VolumeX size={18} /> : <Volume2 size={18} />}
          </button>

          {/* Nút đóng HUD */}
          <button type="button" className="vn-hud-btn close" onClick={onClose} title="Đóng chế độ HUD">
            <X size={20} />
          </button>
        </div>
      </div>

      {/* Nội dung HUD hiển thị phản chiếu kính lái */}
      <div className="vn-hud-viewport">
        {/* Tên đường & trạng thái định vị */}
        <div className="vn-hud-road-header">
          <div className="vn-hud-road-name">
            {roadIntel?.roadName || currentAddress || 'Đang cập nhật cung đường...'}
          </div>
          <div className="vn-hud-road-class">
            <span>{roadIntel?.roadClassLabel || 'Đường nội đô'}</span>
            {gpsAccuracyMeters !== null && (
              <span className="vn-hud-gps-tag">GPS ±{Math.round(gpsAccuracyMeters)}m</span>
            )}
            <span className="vn-hud-compass-tag">
              <Compass size={13} className="spin-inline" /> {geodesy.compassDeg}° {geodesy.compassCardinal}
            </span>
          </div>
        </div>

        {/* Hướng dẫn phân làn & Giao lộ QCVN 41 R.411 khi đang dẫn đường */}
        {activeStep && typeof distanceToTurnMeters === 'number' && distanceToTurnMeters <= 260 && (
          <div className="vn-hud-junction-strip">
            <VietLaneGuidanceBoardSvg
              lane={evaluateLaneTarget(activeStep.maneuver, activeStep.instruction, travelMode).lane}
              mode={travelMode}
              width={104}
              height={44}
            />
            <div className="vn-hud-junction-copy">
              <div className="vn-hud-junction-dist-tag">
                <strong>{formatDistance(distanceToTurnMeters, distanceUnit)}</strong>
                <span>• {evaluateLaneTarget(activeStep.maneuver, activeStep.instruction, travelMode).captionVi}</span>
              </div>
              <div className="vn-hud-junction-inst">{activeStep.instruction}</div>
            </div>
          </div>
        )}

        {/* Cụm trung tâm: Đồng hồ tốc độ khổng lồ + Biển báo P.127 / P.104 / P.110a */}
        <div className={`vn-hud-center-cluster ${isOverspeed || isMotoOnExpressway ? 'danger' : isNearLimit ? 'warn' : 'safe'}`}>
          <div className="vn-hud-speedometer">
            <div className="vn-hud-speed-value">{displaySpeed}</div>
            <div className="vn-hud-speed-unit">{distanceUnit === 'imperial' ? 'MPH' : 'KM/H'}</div>
          </div>

          <div className="vn-hud-sign-slot">
            {isMotoOnExpressway ? (
              <div className="vn-hud-sign-card danger">
                <VietTrafficSignSvg kind={travelMode === 'bicycle' ? 'no_bicycle' : 'no_motorbike'} size={82} />
                <span className="vn-hud-sign-code">
                  {travelMode === 'bicycle' ? 'P.110a CẤM XE ĐẠP' : 'P.104 CẤM XE MÁY'}
                </span>
              </div>
            ) : displayLimit ? (
              <div className="vn-hud-sign-card">
                <VietTrafficSignSvg kind="speed_sign" speedLimit={displayLimit} size={82} />
                <span className="vn-hud-sign-code">
                  {roadIntel?.isExplicitTag ? 'BIỂN P.127' : 'QĐ 38/2019'}
                </span>
              </div>
            ) : (
              <div className="vn-hud-sign-card">
                <VietTrafficSignSvg kind="traffic_light" size={76} />
                <span className="vn-hud-sign-code">
                  {travelMode === 'bicycle' ? 'LÀN XE ĐẠP' : 'AN TOÀN ĐI BỘ'}
                </span>
              </div>
            )}
          </div>
        </div>

        {/* Dải trạng thái an toàn tốc độ */}
        <div className={`vn-hud-status-banner ${isOverspeed || isMotoOnExpressway ? 'danger' : isNearLimit ? 'warn' : 'safe'}`}>
          {isMotoOnExpressway ? (
            <span>
              ⛔ NGUY HIỂM: ĐOẠN ĐƯỜNG CẤM {travelMode === 'bicycle' ? 'XE ĐẠP / XE THÔ SƠ' : 'XE MÁY'} — CHUYỂN HƯỚNG NGAY
            </span>
          ) : isOverspeed ? (
            <span className="pulse-danger">⚠️ QUÁ TỐC ĐỘ GIỚI HẠN! HÃY GIẢM GA VỀ DƯỚI {displayLimit} {distanceUnit === 'imperial' ? 'MPH' : 'KM/H'}</span>
          ) : isNearLimit ? (
            <span>⚡ CHÚ Ý: ĐANG TIỆM CẬN TỐC ĐỘ TỐI ĐA CHO PHÉP</span>
          ) : displayLimit ? (
            <span>✓ TỐC ĐỘ AN TOÀN TRONG PHẠM VI CHO PHÉP ({displayLimit} {distanceUnit === 'imperial' ? 'mph' : 'km/h'})</span>
          ) : (
            <span>✓ CHẾ ĐỘ {modeBadgeLabel} — THEO DÕI CẢNH BÁO NGẬP ÚNG, CÔNG TRƯỜNG &amp; ĐÈN TÍN HIỆU</span>
          )}
        </div>

        {/* Chuỗi biển báo & Camera giao thông sắp tới */}
        {nearbySigns.length > 0 && (
          <div className="vn-hud-alerts-strip">
            <div className="vn-hud-alerts-label">BIỂN BÁO &amp; CAMERA PHÍA TRƯỚC:</div>
            <div className="vn-hud-alerts-grid">
              {nearbySigns.slice(0, 3).map(({ alert, distanceMeters }) => (
                <div
                  key={alert.id}
                  className="vn-hud-alert-card"
                  onClick={() => onSelectSign?.(alert)}
                >
                  <VietTrafficSignSvg kind={alert.kind} speedLimit={alert.speedLimitKmh} size={36} />
                  <div className="vn-hud-alert-info">
                    <div className="vn-hud-alert-dist">
                      {formatDistance(distanceMeters, distanceUnit)}
                    </div>
                    <div className="vn-hud-alert-title">{alert.title}</div>
                    <div className="vn-hud-alert-code">{alert.signCode}</div>
                  </div>
                </div>
              ))}
            </div>
          </div>
        )}

        {/* Thanh Trắc địa & Định vị Đa chuẩn (WGS-84, VN-2000, MGRS, DEM Elevation) */}
        <div className="vn-hud-geodesy-dock">
          <div className="vn-hud-geodesy-summary">
            <div className="vn-geodesy-item">
              <span className="lbl">WGS-84:</span>
              <span className="val">{geodesy.latDec.toFixed(5)}°, {geodesy.lngDec.toFixed(5)}°</span>
            </div>
            <div className="vn-geodesy-item">
              <span className="lbl">MGRS:</span>
              <span className="val">{geodesy.mgrs}</span>
            </div>
            <div className="vn-geodesy-item">
              <span className="lbl">ĐỘ CAO DEM:</span>
              <span className="val">+{geodesy.elevationM} m</span>
            </div>
            <div className="vn-geodesy-item">
              <span className="lbl">LA BÀN:</span>
              <span className="val">{geodesy.compassDeg}° {geodesy.compassCardinal} ({geodesy.compassNameVi})</span>
            </div>
          </div>

          <div className="vn-hud-geodesy-btns">
            <button
              type="button"
              className="vn-hud-subbtn"
              onClick={() => setShowGeodesyDetail((s) => !s)}
            >
              {showGeodesyDetail ? 'Thu gọn' : 'Chi tiết trắc địa'}
            </button>
            <button
              type="button"
              className="vn-hud-subbtn highlight"
              onClick={handleCopyGeodesy}
            >
              {copiedGeodesy ? <Check size={14} /> : <Copy size={14} />}
              <span>{copiedGeodesy ? 'Đã chép' : 'Sao chép tọa độ'}</span>
            </button>
            <button
              type="button"
              className="vn-hud-subbtn vn-sos-share-btn"
              onClick={handleCopyGeodesy}
              title="Sao chép tin nhắn cứu hộ trắc địa khẩn cấp kèm WGS-84/VN-2000/MGRS"
            >
              <Share2 size={14} />
              <span>{copiedGeodesy ? 'Đã chép SOS' : '🆘 Cứu hộ SOS'}</span>
            </button>
          </div>

          {showGeodesyDetail && (
            <div className="vn-hud-geodesy-expanded">
              <div className="row">
                <strong>Độ Phút Giây (DMS):</strong> {geodesy.latDms}, {geodesy.lngDms}
              </div>
              <div className="row">
                <strong>Hệ tọa độ VN-2000:</strong> {geodesy.vn2000}
              </div>
              <div className="row">
                <strong>Múi UTM:</strong> {geodesy.zoneLabel} (Kinh tuyến trục Việt Nam)
              </div>
            </div>
          )}
        </div>

        {/* Hướng dẫn đặt kính lái */}
        {isMirrored && (
          <div className="vn-hud-mirror-hint">
            💡 <strong>Mẹo lái xe:</strong> Đặt iPhone ngửa trên mặt tablo trước vô lăng, hình ảnh sẽ phản chiếu tự nhiên, rõ nét lên kính chắn gió ban đêm.
          </div>
        )}
      </div>
    </div>
  );
};
