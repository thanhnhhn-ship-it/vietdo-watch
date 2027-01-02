import React from 'react';
import {
  formatDistance,
  type DistanceUnit,
  type RoadAlertItem,
  type RoadAlertKind,
  type RoadSpeedIntel,
  type TravelMode,
} from '../types';

/** Biểu tượng Mặt Trời Trống Đồng Đông Sơn tối giản, sắc nét cho bản sắc ViệtĐồ */
export const DongSonCrestSvg: React.FC<{ size?: number; className?: string }> = ({
  size = 24,
  className = '',
}) => (
  <svg
    width={size}
    height={size}
    viewBox="0 0 32 32"
    fill="none"
    xmlns="http://www.w3.org/2000/svg"
    className={className}
    aria-hidden="true"
  >
    <circle cx="16" cy="16" r="14.5" fill="url(#vdCrestBg)" stroke="#F4C430" strokeWidth="1.5" />
    <circle cx="16" cy="16" r="11" stroke="rgba(244,196,48,0.45)" strokeWidth="0.8" strokeDasharray="2 2" />
    {/* 8 tia mặt trời Đông Sơn cách điệu */}
    <path
      d="M16 5.2L17.4 10.6L21.5 6.8L19.8 12.1L25.2 10.8L21.4 14.9L26.8 16L21.4 17.1L25.2 21.2L19.8 19.9L21.5 25.2L17.4 21.4L16 26.8L14.6 21.4L10.5 25.2L12.2 19.9L6.8 21.2L10.6 17.1L5.2 16L10.6 14.9L6.8 10.8L12.2 12.1L10.5 6.8L14.6 10.6L16 5.2Z"
      fill="#F4C430"
    />
    <circle cx="16" cy="16" r="3.1" fill="#991B1B" stroke="#FEF08A" strokeWidth="1" />
    <defs>
      <radialGradient id="vdCrestBg" cx="0" cy="0" r="1" gradientUnits="userSpaceOnUse" gradientTransform="translate(13 11) rotate(50) scale(22)">
        <stop stopColor="#DC2626" />
        <stop offset="1" stopColor="#7F1D1D" />
      </radialGradient>
    </defs>
  </svg>
);

/** Bộ biển báo giao thông chuẩn Quy chuẩn Việt Nam QCVN 41:2019/BGTVT */
export const VietTrafficSignSvg: React.FC<{
  kind: RoadAlertKind | 'no_motorbike';
  speedLimit?: number | null;
  size?: number;
}> = ({ kind, speedLimit, size = 32 }) => {
  if (kind === 'speed_sign') {
    const num = speedLimit || 50;
    return (
      <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true">
        <circle cx="20" cy="20" r="18.5" fill="#FFFFFF" stroke="#D91E18" strokeWidth="3.8" />
        <text
          x="20"
          y="25.5"
          textAnchor="middle"
          fill="#111827"
          fontSize={num >= 100 ? '13.5' : '16.5'}
          fontWeight="800"
          fontFamily="Be Vietnam Pro, system-ui, sans-serif"
        >
          {num}
        </text>
      </svg>
    );
  }

  if (kind === 'no_motorbike') {
    return (
      <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true">
        <circle cx="20" cy="20" r="18.5" fill="#FFFFFF" stroke="#D91E18" strokeWidth="3.8" />
        <circle cx="13.5" cy="25.5" r="3.4" stroke="#111827" strokeWidth="2.1" />
        <circle cx="26.5" cy="25.5" r="3.4" stroke="#111827" strokeWidth="2.1" />
        <path d="M13.5 25.5L18.5 18.5H23.5L26.5 25.5M18 15.5H22.5" stroke="#111827" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
        <line x1="9" y1="9" x2="31" y2="31" stroke="#D91E18" strokeWidth="3.4" strokeLinecap="round" />
      </svg>
    );
  }

  if (kind === 'barrier') {
    // Biển P.102 - Cấm đi ngược chiều / Đường hạn chế
    return (
      <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true">
        <circle cx="20" cy="20" r="18.5" fill="#D91E18" stroke="#FFFFFF" strokeWidth="1.5" />
        <rect x="8.5" y="16.5" width="23" height="7" rx="1.6" fill="#FFFFFF" />
      </svg>
    );
  }

  if (kind === 'camera') {
    // Biển chỉ dẫn Camera phạt nguội / Giám sát tốc độ
    return (
      <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true">
        <rect x="2" y="2" width="36" height="36" rx="8" fill="#1E40AF" stroke="#FFFFFF" strokeWidth="2" />
        <rect x="9" y="14" width="16" height="11" rx="2.5" fill="#FFFFFF" />
        <path d="M25 17.5L31.5 14V25L25 21.5V17.5Z" fill="#FDE047" />
        <circle cx="17" cy="19.5" r="3" fill="#1E40AF" />
        {speedLimit ? (
          <text x="20" y="33.5" textAnchor="middle" fill="#FDE047" fontSize="8.5" fontWeight="800">
            {speedLimit}
          </text>
        ) : null}
      </svg>
    );
  }

  if (kind === 'toll') {
    // Biển trạm thu phí BOT / ETC
    return (
      <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true">
        <rect x="2" y="2" width="36" height="36" rx="8" fill="#0F766E" stroke="#F4C430" strokeWidth="2" />
        <text x="20" y="17.5" textAnchor="middle" fill="#FDE047" fontSize="10" fontWeight="800">
          BOT
        </text>
        <path d="M9 26H31M14 26V21.5H26V26" stroke="#FFFFFF" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
    );
  }

  if (kind === 'traffic_light') {
    // Biển W.209 - Giao nhau có tín hiệu đèn (Tam giác vàng viền đỏ chuẩn VN)
    return (
      <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true">
        <path d="M20 3.5L37 34.5H3L20 3.5Z" fill="#FACC15" stroke="#D91E18" strokeWidth="3.2" strokeLinejoin="round" />
        <rect x="16.5" y="13.5" width="7" height="17" rx="2" fill="#111827" />
        <circle cx="20" cy="17" r="1.8" fill="#EF4444" />
        <circle cx="20" cy="22" r="1.8" fill="#FACC15" />
        <circle cx="20" cy="27" r="1.8" fill="#22C55E" />
      </svg>
    );
  }

  if (kind === 'no_bicycle') {
    // Biển P.110a - Cấm xe đạp / xe thô sơ
    return (
      <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true">
        <circle cx="20" cy="20" r="18.5" fill="#FFFFFF" stroke="#D91E18" strokeWidth="3.8" />
        <circle cx="13" cy="25" r="3.6" stroke="#111827" strokeWidth="2" />
        <circle cx="27" cy="25" r="3.6" stroke="#111827" strokeWidth="2" />
        <path d="M13 25L18.5 17.5H23L27 25M18.5 17.5L21 25" stroke="#111827" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" />
        <line x1="9" y1="9" x2="31" y2="31" stroke="#D91E18" strokeWidth="3.4" strokeLinecap="round" />
      </svg>
    );
  }

  if (kind === 'flood') {
    // Biển W.222 - Đường trơn / Ngập úng
    return (
      <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true">
        <path d="M20 3.5L37 34.5H3L20 3.5Z" fill="#38BDF8" stroke="#0369A1" strokeWidth="3.2" strokeLinejoin="round" />
        <path d="M10 26C12.5 23.5 15 23.5 17.5 26C20 28.5 22.5 28.5 25 26C27 24 28.5 24 30 26" stroke="#082F49" strokeWidth="2.6" strokeLinecap="round" />
        <path d="M13 20.5C15 18.5 17 18.5 19 20.5C21 22.5 23 22.5 25 20.5" stroke="#082F49" strokeWidth="2.3" strokeLinecap="round" />
      </svg>
    );
  }

  if (kind === 'traffic_jam') {
    // Cảnh báo Ùn tắc giao thông cục bộ
    return (
      <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true">
        <rect x="2" y="2" width="36" height="36" rx="8" fill="#B91C1C" stroke="#FDE047" strokeWidth="2.2" />
        <text x="20" y="18" textAnchor="middle" fill="#FDE047" fontSize="10" fontWeight="900">
          TẮC
        </text>
        <path d="M9 27H31M12 23H28" stroke="#FFFFFF" strokeWidth="2.6" strokeLinecap="round" />
      </svg>
    );
  }

  if (kind === 'school_zone') {
    // Biển W.225 - Chú ý trẻ em / Trường học
    return (
      <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true">
        <path d="M20 3.5L37 34.5H3L20 3.5Z" fill="#FACC15" stroke="#D91E18" strokeWidth="3.2" strokeLinejoin="round" />
        <circle cx="17.5" cy="17" r="2.2" fill="#111827" />
        <path d="M17.5 19.8V26.2M17.5 21.5L14 24.5M17.5 21.5L21 23.8M17.5 26.2L15.2 31M17.5 26.2L20 31" stroke="#111827" strokeWidth="2.1" strokeLinecap="round" />
        <circle cx="23.5" cy="20" r="1.7" fill="#111827" />
        <path d="M23.5 22.3V27.2M23.5 27.2L21.8 31M23.5 27.2L25.2 31" stroke="#111827" strokeWidth="1.9" strokeLinecap="round" />
      </svg>
    );
  }

  if (kind === 'railway') {
    // Biển W.210 - Giao nhau với đường sắt có rào chắn
    return (
      <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true">
        <path d="M20 3.5L37 34.5H3L20 3.5Z" fill="#FACC15" stroke="#D91E18" strokeWidth="3.2" strokeLinejoin="round" />
        <path d="M11 22H29M11 27.5H29M14 19V30M20 19V30M26 19V30" stroke="#111827" strokeWidth="2.2" strokeLinecap="round" />
      </svg>
    );
  }

  // Biển W.227 - Công trường đang thi công (mặc định cho construction)
  return (
    <svg width={size} height={size} viewBox="0 0 40 40" fill="none" aria-hidden="true">
      <path d="M20 3.5L37 34.5H3L20 3.5Z" fill="#FACC15" stroke="#D91E18" strokeWidth="3.2" strokeLinejoin="round" />
      <circle cx="21.5" cy="16.5" r="2.1" fill="#111827" />
      <path d="M20 19.5L16.5 25.5M20 19.5L23.5 24.5L21 30.5M14 29.5L19.5 26.5M11.5 30.5H17.5L15 27.5L11.5 30.5Z" stroke="#111827" strokeWidth="2.1" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
};

/** Tạo HTML SVG nhỏ gọn cho marker biển báo QCVN 41 trực tiếp trên bản đồ */
export function getTrafficSignMarkerHtml(alert: RoadAlertItem): string {
  switch (alert.kind) {
    case 'speed_sign': {
      const spd = alert.speedLimitKmh || 50;
      return `<div class="vn-map-sign sign-p127"><span>${spd}</span></div>`;
    }
    case 'camera':
      return `<div class="vn-map-sign sign-cam" title="${alert.title}"><svg width="16" height="16" viewBox="0 0 24 24" fill="none"><rect x="3" y="7" width="12" height="10" rx="2" fill="#fff"/><path d="M15 10l6-3v10l-6-3v-4z" fill="#fde047"/></svg></div>`;
    case 'no_motorbike':
      return `<div class="vn-map-sign sign-p127" title="${alert.title}"><span style="font-size:8px;color:#b91c1c">P104</span></div>`;
    case 'no_bicycle':
      return `<div class="vn-map-sign sign-p127" title="${alert.title}"><span style="font-size:8px;color:#b91c1c">P110</span></div>`;
    case 'flood':
      return `<div class="vn-map-sign sign-bot" style="background:#0284c7" title="${alert.title}">NGẬP</div>`;
    case 'traffic_jam':
      return `<div class="vn-map-sign sign-bot" style="background:#b91c1c" title="${alert.title}">TẮC</div>`;
    case 'construction':
      return `<div class="vn-map-sign sign-tri" title="${alert.title}"><svg width="26" height="24" viewBox="0 0 40 36"><path d="M20 3L37 33H3L20 3Z" fill="#FACC15" stroke="#D91E18" stroke-width="3.6" stroke-linejoin="round"/><text x="20" y="28" text-anchor="middle" fill="#111827" font-size="15" font-weight="900">!</text></svg></div>`;
    case 'school_zone':
      return `<div class="vn-map-sign sign-tri" title="${alert.title}"><svg width="26" height="24" viewBox="0 0 40 36"><path d="M20 3L37 33H3L20 3Z" fill="#FACC15" stroke="#D91E18" stroke-width="3.6" stroke-linejoin="round"/><circle cx="17" cy="17" r="2.2" fill="#111827"/><circle cx="23.5" cy="19.5" r="1.8" fill="#111827"/><path d="M17 20v9M23.5 22v7" stroke="#111827" stroke-width="2.4" stroke-linecap="round"/></svg></div>`;
    case 'traffic_light':
      return `<div class="vn-map-sign sign-tri" title="${alert.title}"><svg width="26" height="24" viewBox="0 0 40 36"><path d="M20 3L37 33H3L20 3Z" fill="#FACC15" stroke="#D91E18" stroke-width="3.6" stroke-linejoin="round"/><rect x="17" y="12" width="6" height="17" rx="1.8" fill="#111827"/><circle cx="20" cy="15.5" r="1.6" fill="#EF4444"/><circle cx="20" cy="20.5" r="1.6" fill="#FACC15"/><circle cx="20" cy="25.5" r="1.6" fill="#22C55E"/></svg></div>`;
    case 'railway':
      return `<div class="vn-map-sign sign-tri" title="${alert.title}"><svg width="26" height="24" viewBox="0 0 40 36"><path d="M20 3L37 33H3L20 3Z" fill="#FACC15" stroke="#D91E18" stroke-width="3.6" stroke-linejoin="round"/><path d="M12 21h16M12 26h16M15 18v11M20 18v11M25 18v11" stroke="#111827" stroke-width="2.2" stroke-linecap="round"/></svg></div>`;
    case 'toll':
      return `<div class="vn-map-sign sign-bot" title="${alert.title}">BOT</div>`;
    case 'barrier':
    default:
      return `<div class="vn-map-sign sign-p102" title="${alert.title}"><span></span></div>`;
  }
}

export interface NearbySignDisplay {
  alert: RoadAlertItem;
  distanceMeters: number;
}

interface SpeedAndSignsHudProps {
  speedKmh: number;
  roadIntel: RoadSpeedIntel | null;
  travelMode: TravelMode;
  distanceUnit: DistanceUnit;
  toleranceKmh: number;
  showSpeedHud: boolean;
  showTrafficSignsHud: boolean;
  nearbySigns: NearbySignDisplay[];
  isSimulatingAlert: boolean;
  isLifted: boolean;
  onTapSpeedPod: () => void;
  onSelectSign: (alert: RoadAlertItem) => void;
}

export const SpeedAndSignsHud: React.FC<SpeedAndSignsHudProps> = ({
  speedKmh,
  roadIntel,
  travelMode,
  distanceUnit,
  toleranceKmh,
  showSpeedHud,
  showTrafficSignsHud,
  nearbySigns,
  isSimulatingAlert,
  isLifted,
  onTapSpeedPod,
  onSelectSign,
}) => {
  if (!showSpeedHud && (!showTrafficSignsHud || nearbySigns.length === 0)) {
    return null;
  }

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

  const hudClass = [
    'vn-driving-hud',
    isLifted ? 'lifted' : '',
    isOverspeed || isMotoOnExpressway ? 'state-danger' : isNearLimit ? 'state-warn' : '',
  ]
    .filter(Boolean)
    .join(' ');

  return (
    <div className={hudClass} aria-live="polite">
      {/* Cụm Biển tốc độ P.127 + Đồng hồ tốc độ GPS */}
      {showSpeedHud && travelMode !== 'walking' && (
        <button
          type="button"
          className="vn-speed-pod"
          onClick={onTapSpeedPod}
          aria-label="Cảnh báo tốc độ giới hạn Việt Nam"
          title="Chạm để kiểm tra cảnh báo tốc độ"
        >
          <div className="vn-sign-p127-wrap">
            {isMotoOnExpressway ? (
              <VietTrafficSignSvg kind="no_motorbike" size={46} />
            ) : (
              <VietTrafficSignSvg kind="speed_sign" speedLimit={displayLimit ?? 50} size={46} />
            )}
            <span className="vn-sign-tag">
              {isMotoOnExpressway ? 'P.104' : roadIntel?.isExplicitTag ? 'P.127' : 'TT38'}
            </span>
          </div>

          <div className="vn-speed-readout">
            <div className="vn-speed-num">{displaySpeed}</div>
            <div className="vn-speed-unit">{distanceUnit === 'imperial' ? 'mph' : 'km/h'}</div>
          </div>

          {(isOverspeed || isMotoOnExpressway) && (
            <div className="vn-overspeed-badge">
              {isMotoOnExpressway ? 'CẤM XE MÁY' : isSimulatingAlert ? 'MÔ PHỎNG VƯỢT TỐC' : 'QUÁ TỐC ĐỘ!'}
            </div>
          )}
        </button>
      )}

      {/* Chuỗi biển báo QCVN 41 sắp tới quanh vị trí hiện tại */}
      {showTrafficSignsHud && nearbySigns.length > 0 && (
        <div className="vn-signs-stack" aria-label="Biển báo giao thông phía trước">
          {nearbySigns.slice(0, 2).map(({ alert, distanceMeters }) => (
            <button
              key={alert.id}
              type="button"
              className={`vn-sign-chip sign-kind-${alert.kind}`}
              onClick={() => onSelectSign(alert)}
            >
              <VietTrafficSignSvg kind={alert.kind} speedLimit={alert.speedLimitKmh} size={28} />
              <div className="vn-sign-chip-text">
                <div className="vn-sign-chip-code">
                  <strong>{alert.signCode}</strong>
                  <span>• {formatDistance(distanceMeters, distanceUnit)}</span>
                </div>
                <div className="vn-sign-chip-title">{alert.title}</div>
              </div>
            </button>
          ))}
        </div>
      )}
    </div>
  );
};

// ============================================================================
// Biển chỉ dẫn phân làn QCVN 41:2019/BGTVT (Biển R.411 & R.412) & Vòng xuyến
// ============================================================================

export interface LaneGuidanceAnalysis {
  lane: 'left' | 'center' | 'right';
  isRoundabout: boolean;
  roundaboutExit: number;
  captionVi: string;
  showSignal: boolean;
  signalDirection: 'left' | 'right' | 'none';
}

export function evaluateLaneTarget(maneuver: string, instruction: string, mode: TravelMode): LaneGuidanceAnalysis {
  const text = `${maneuver || ''} ${instruction || ''}`.toLowerCase();
  const isRoundabout = text.includes('vòng xuyến') || text.includes('bùng binh') || text.includes('roundabout');
  let roundaboutExit = 1;
  const exitMatch = text.match(/lối ra (?:thứ|số)\s*(\d+)/i) || text.match(/exit\s*(\d+)/i);
  if (exitMatch) roundaboutExit = Math.max(1, Math.min(6, parseInt(exitMatch[1], 10)));

  if (text.includes('quay đầu') || text.includes('uturn') || text.includes('u-turn')) {
    return {
      lane: 'left',
      isRoundabout: false,
      roundaboutExit: 1,
      captionVi: mode === 'car' ? 'Làn trái trong cùng • Xi-nhan quay đầu' : 'Sát dải phân cách • Xi-nhan quay đầu',
      showSignal: true,
      signalDirection: 'left',
    };
  }

  if (isRoundabout) {
    return {
      lane: roundaboutExit > 2 ? 'left' : 'center',
      isRoundabout: true,
      roundaboutExit,
      captionVi: `Vào vòng xuyến • Chuẩn bị lối ra thứ ${roundaboutExit}`,
      showSignal: true,
      signalDirection: roundaboutExit > 2 ? 'left' : 'right',
    };
  }

  if (text.includes('rẽ trái') || text.includes('chếch trái') || text.includes('nhánh trái') || text.includes('left')) {
    return {
      lane: 'left',
      isRoundabout: false,
      roundaboutExit: 1,
      captionVi: mode === 'car' ? 'Đi vào làn trái • Bật xi-nhan trái' : 'Làn rẽ trái • Quan sát gương & xi-nhan',
      showSignal: true,
      signalDirection: 'left',
    };
  }

  if (text.includes('rẽ phải') || text.includes('chếch phải') || text.includes('nhánh phải') || text.includes('right')) {
    return {
      lane: 'right',
      isRoundabout: false,
      roundaboutExit: 1,
      captionVi: mode === 'car' ? 'Đi vào làn phải • Bật xi-nhan phải' : 'Làn xe máy bên phải • Xi-nhan phải',
      showSignal: true,
      signalDirection: 'right',
    };
  }

  return {
    lane: 'center',
    isRoundabout: false,
    roundaboutExit: 1,
    captionVi: mode === 'car' ? 'Giữ làn ô tô đi thẳng' : mode === 'motorbike' ? 'Đi thẳng làn xe máy' : 'Đi sát lề phải an toàn',
    showSignal: false,
    signalDirection: 'none',
  };
}

/** Biển đồ họa QCVN 41:2019 Biển R.411: "Hướng đi trên từng làn đường" */
export const VietLaneGuidanceBoardSvg: React.FC<{
  lane: 'left' | 'center' | 'right';
  mode: TravelMode;
  width?: number;
  height?: number;
}> = ({ lane, mode, width = 114, height = 48 }) => {
  const isLeft = lane === 'left';
  const isCenter = lane === 'center';
  const isRight = lane === 'right';

  return (
    <svg
      width={width}
      height={height}
      viewBox="0 0 114 48"
      fill="none"
      xmlns="http://www.w3.org/2000/svg"
      className="vn-lane-board-svg"
      aria-hidden="true"
    >
      <defs>
        <filter id="laneActiveGlow" x="-20%" y="-20%" width="140%" height="140%">
          <feDropShadow dx="0" dy="0" stdDeviation="2.5" floodColor="#22C55E" floodOpacity="0.8" />
        </filter>
        <linearGradient id="laneBlueBg" x1="0" y1="0" x2="114" y2="48" gradientUnits="userSpaceOnUse">
          <stop stopColor="#1E3A8A" />
          <stop offset="1" stopColor="#172554" />
        </linearGradient>
      </defs>

      {/* Thân biển báo R.411 màu xanh dương chuẩn QCVN 41 viền trắng */}
      <rect x="1.5" y="1.5" width="111" height="45" rx="7" fill="url(#laneBlueBg)" stroke="#FFFFFF" strokeWidth="2" />

      {/* Vạch kẻ phân làn nét đứt màu trắng */}
      <line x1="38" y1="4" x2="38" y2="44" stroke="#FFFFFF" strokeWidth="1.2" strokeDasharray="3 2" strokeOpacity="0.45" />
      <line x1="76" y1="4" x2="76" y2="44" stroke="#FFFFFF" strokeWidth="1.2" strokeDasharray="3 2" strokeOpacity="0.45" />

      {/* Làn 1 (Trái): Mũi tên Rẽ trái */}
      <g opacity={isLeft ? 1 : 0.32} filter={isLeft ? 'url(#laneActiveGlow)' : undefined}>
        <path
          d="M26 36V22C26 18.5 23.5 16.5 19.5 16.5H12M12 16.5L16.5 12M12 16.5L16.5 21"
          stroke={isLeft ? '#4ADE80' : '#FFFFFF'}
          strokeWidth={isLeft ? 3.2 : 2.2}
          strokeLinecap="round"
          strokeLinejoin="round"
        />
        {isLeft && (
          <rect x="3.5" y="40" width="33" height="4" rx="2" fill="#4ADE80" />
        )}
      </g>

      {/* Làn 2 (Giữa): Mũi tên Đi thẳng */}
      <g opacity={isCenter ? 1 : 0.32} filter={isCenter ? 'url(#laneActiveGlow)' : undefined}>
        <path
          d="M57 36V13M57 13L51 19M57 13L63 19"
          stroke={isCenter ? '#4ADE80' : '#FFFFFF'}
          strokeWidth={isCenter ? 3.2 : 2.2}
          strokeLinecap="round"
          strokeLinejoin="round"
        />
        {isCenter && (
          <rect x="40" y="40" width="34" height="4" rx="2" fill="#4ADE80" />
        )}
      </g>

      {/* Làn 3 (Phải): Mũi tên Rẽ phải */}
      <g opacity={isRight ? 1 : 0.32} filter={isRight ? 'url(#laneActiveGlow)' : undefined}>
        <path
          d="M88 36V22C88 18.5 90.5 16.5 94.5 16.5H102M102 16.5L97.5 12M102 16.5L97.5 21"
          stroke={isRight ? '#4ADE80' : '#FFFFFF'}
          strokeWidth={isRight ? 3.2 : 2.2}
          strokeLinecap="round"
          strokeLinejoin="round"
        />
        {isRight && (
          <rect x="78" y="40" width="33" height="4" rx="2" fill="#4ADE80" />
        )}
      </g>

      {/* Nhãn hiệu QCVN 41 & Biểu tượng loại xe */}
      <text x="6" y="11" fill="#FEF08A" fontSize="7" fontWeight="800" fontFamily="sans-serif">
        R.411 {mode === 'car' ? 'Ô TÔ' : 'XE MÁY'}
      </text>
    </svg>
  );
};

/** Biển đồ họa QCVN 41:2019 Biển W.206 / R.303: Vòng xuyến & Lối ra cụ thể */
export const VietRoundaboutGlyphSvg: React.FC<{
  exitNumber: number;
  size?: number;
}> = ({ exitNumber, size = 48 }) => (
  <svg
    width={size}
    height={size}
    viewBox="0 0 48 48"
    fill="none"
    xmlns="http://www.w3.org/2000/svg"
    className="vn-roundabout-svg"
    aria-hidden="true"
  >
    <circle cx="24" cy="24" r="22" fill="#1E3A8A" stroke="#FFFFFF" strokeWidth="2" />
    {/* Vòng xuyến trung tâm */}
    <circle cx="24" cy="24" r="10" stroke="#FDE047" strokeWidth="2.5" strokeDasharray="5 3" />
    {/* Mũi tên vào từ dưới */}
    <path d="M24 41V30M24 30L21 34M24 30L27 34" stroke="#FFFFFF" strokeWidth="2.4" strokeLinecap="round" strokeLinejoin="round" />
    {/* Chỉ báo lối ra được chọn */}
    <circle cx="24" cy="24" r="7" fill="#DC2626" stroke="#FEF08A" strokeWidth="1.2" />
    <text x="24" y="27.5" textAnchor="middle" fill="#FFFFFF" fontSize="9.5" fontWeight="900" fontFamily="sans-serif">
      {exitNumber}
    </text>
  </svg>
);

/** Khối Hướng dẫn Phân làn & Mô phỏng Giao lộ 3D thời gian thực (v8.2) */
export const JunctionGuidanceCard: React.FC<{
  instruction: string;
  maneuver: string;
  distanceMeters: number;
  travelMode: TravelMode;
  distanceUnit: DistanceUnit;
  onSpeak?: () => void;
}> = ({ instruction, maneuver, distanceMeters, travelMode, distanceUnit, onSpeak }) => {
  const analysis = evaluateLaneTarget(maneuver, instruction, travelMode);
  const isUrgent = distanceMeters <= 50;
  const isNear = distanceMeters <= 130;

  return (
    <div className={`vn-junction-guidance-card ${isUrgent ? 'urgent' : isNear ? 'near' : 'cruising'}`}>
      <div className="vn-junction-head">
        <div className="vn-junction-tag">
          <span className="vn-junction-dot" />
          <strong>GIAO LỘ 3D • QCVN 41</strong>
        </div>
        {analysis.showSignal && isNear && (
          <div className="vn-signal-blink-badge">
            ⚡ XI-NHAN {analysis.signalDirection === 'left' ? 'TRÁI ↰' : 'PHẢI ↱'}
          </div>
        )}
      </div>

      <div className="vn-junction-body">
        <div className="vn-junction-visual">
          {analysis.isRoundabout ? (
            <VietRoundaboutGlyphSvg exitNumber={analysis.roundaboutExit} size={48} />
          ) : (
            <VietLaneGuidanceBoardSvg lane={analysis.lane} mode={travelMode} width={112} height={46} />
          )}
        </div>

        <div className="vn-junction-info">
          <div className="vn-junction-dist-row">
            <span className={`vn-junction-dist ${isUrgent ? 'urgent' : ''}`}>
              {formatDistance(distanceMeters, distanceUnit)}
            </span>
            <span className="vn-junction-caption">{analysis.captionVi}</span>
          </div>
          <div className="vn-junction-instruction">{instruction}</div>
        </div>

        {onSpeak && (
          <button
            type="button"
            className="vn-junction-speak-btn"
            onClick={onSpeak}
            title="Đọc lại phân làn giọng nói tiếng Việt"
            aria-label="Đọc lại hướng dẫn phân làn"
          >
            🔊
          </button>
        )}
      </div>

      {/* Thanh tiến độ khoảng cách ngã rẽ */}
      <div className="vn-junction-progress-track">
        <div
          className="vn-junction-progress-fill"
          style={{
            width: `${Math.max(10, Math.min(100, Math.round((1 - Math.min(distanceMeters, 250) / 250) * 100)))}%`,
          }}
        />
      </div>
    </div>
  );
};
