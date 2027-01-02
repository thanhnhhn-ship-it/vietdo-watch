import type { RoadAlertItem, RouteStepItem, TravelMode, VoiceCoachLevel } from '../types';

export interface VoiceCoachMeta {
  id: VoiceCoachLevel;
  label: string;
  shortLabel: string;
  description: string;
  sampleVi: string;
}

export const VOICE_COACH_LEVELS: Record<VoiceCoachLevel, VoiceCoachMeta> = {
  concise: {
    id: 'concise',
    label: 'Xe máy • Ngắn gọn (Tai nghe mũ BH)',
    shortLabel: 'Ngắn gọn',
    description: 'Câu lệnh 2–4 từ dứt khoát cho người đi xe máy đeo tai nghe mũ bảo hiểm.',
    sampleVi: '100 mét, xi-nhan, rẽ phải.',
  },
  detailed: {
    id: 'detailed',
    label: 'Ô tô • Chi tiết làn & đường',
    shortLabel: 'Chi tiết',
    description: 'Đọc đầy đủ làn đường, tên phố, ngã rẽ kế tiếp và tốc độ P.127 cho ô tô.',
    sampleVi:
      'Còn 200 mét, đi vào làn phải để rẽ phải vào đường Đinh Tiên Hoàng, sau đó đi thẳng, giới hạn 50 ki lô mét trên giờ.',
  },
  camera300: {
    id: 'camera300',
    label: 'Camera & Biển báo 300m (Đường quen)',
    shortLabel: 'Cam 300m',
    description: 'Yên tĩnh trên đường quen; chủ động cảnh báo Camera phạt nguội, biển cấm & ngập trước 300m.',
    sampleVi: 'Cảnh báo! Phía trước 300 mét có camera phạt nguội, tốc độ tối đa 50 ki lô mét trên giờ.',
  },
};

export function nextVoiceCoachLevel(current: VoiceCoachLevel): VoiceCoachLevel {
  if (current === 'concise') return 'detailed';
  if (current === 'detailed') return 'camera300';
  return 'concise';
}

function conciseActionFromInstruction(instruction: string, maneuver?: string): string {
  const s = `${maneuver || ''} ${instruction}`.toLowerCase();
  if (s.includes('quay đầu') || s.includes('uturn') || s.includes('u-turn')) return 'Quay đầu';
  if (s.includes('vòng xuyến') || s.includes('roundabout')) return 'Vào vòng xuyến';
  if (s.includes('rẽ trái') || s.includes('left')) return 'Rẽ trái';
  if (s.includes('rẽ phải') || s.includes('right')) return 'Rẽ phải';
  if (s.includes('đến') || s.includes('arrive')) return 'Sắp tới đích';
  return 'Đi thẳng';
}

function laneCaptionForStep(instruction: string, maneuver: string, mode: TravelMode): string {
  const s = `${maneuver} ${instruction}`.toLowerCase();
  if (s.includes('trái') || s.includes('left') || s.includes('quay đầu')) return 'đi vào làn trái';
  if (s.includes('phải') || s.includes('right')) return mode === 'car' ? 'đi vào làn phải' : 'áp sát làn xe máy bên phải';
  if (s.includes('vòng xuyến') || s.includes('roundabout')) return 'giảm tốc vào vòng xuyến';
  if (mode === 'car') return 'giữ làn ô tô';
  if (mode === 'bicycle') return 'đi sát lề phải';
  if (mode === 'walking') return 'đi trên vỉa hè';
  return 'giữ làn xe máy bên phải';
}

function spokenDistance(meters: number): string {
  if (meters >= 1000) return `${(meters / 1000).toFixed(1)} cây số`;
  const rounded = Math.max(20, Math.round(meters / 10) * 10);
  return `${rounded} mét`;
}

/**
 * Tạo câu dẫn đường theo đúng 3 cấp độ giọng nói tiếng Việt (v8.1).
 * Trả về `null` khi ở cấp `camera300` và đây là ngã rẽ thông thường.
 */
export function buildVoiceCoachTurnPrompt(params: {
  level: VoiceCoachLevel;
  step: RouteStepItem;
  nextStep?: RouteStepItem | null;
  distanceMeters: number;
  speedLimitKmh: number;
  mode: TravelMode;
  manualRepeat?: boolean;
}): string | null {
  const { level, step, nextStep, distanceMeters, speedLimitKmh, mode, manualRepeat } = params;
  const distStr = spokenDistance(distanceMeters);
  const shortAct = conciseActionFromInstruction(step.instruction, step.maneuver);
  const needsSignal =
    (mode === 'motorbike' || mode === 'car') &&
    distanceMeters <= 140 &&
    (shortAct === 'Rẽ trái' || shortAct === 'Rẽ phải' || shortAct === 'Quay đầu');

  if (level === 'concise') {
    if (distanceMeters <= 45) return `${shortAct}.`;
    if (needsSignal) return `${distStr}, xi-nhan, ${shortAct.toLowerCase()}.`;
    return `${distStr}, ${shortAct.toLowerCase()}.`;
  }

  if (level === 'detailed') {
    const parts: string[] = [];
    if (distanceMeters > 45) parts.push(`Còn ${distStr}`);
    parts.push(laneCaptionForStep(step.instruction, step.maneuver, mode));
    parts.push(step.instruction);
    if (nextStep?.instruction) {
      parts.push(`sau đó ${nextStep.instruction.toLowerCase()}`);
    }
    if (speedLimitKmh > 0 && (mode === 'car' || mode === 'motorbike')) {
      parts.push(`giới hạn ${speedLimitKmh} ki lô mét trên giờ`);
    }
    return `${parts.join(', ')}.`;
  }

  // camera300: Yên tĩnh đường quen — chỉ nói khi người dùng bấm đọc lại hoặc sát đích/quay đầu gấp
  if (manualRepeat) {
    return `${distStr}, ${step.instruction}`;
  }
  if (shortAct === 'Sắp tới đích') {
    return step.instruction;
  }
  if (distanceMeters <= 45 && shortAct === 'Quay đầu') {
    return 'Quay đầu.';
  }
  return null;
}

/**
 * Tạo câu cảnh báo chủ động trước 300m cho Camera phạt nguội, Biển tốc độ P.127, Cấm xe máy/đạp, Ngập, Ùn tắc.
 */
export function buildVoiceCoachSafetyAlert(
  alert: RoadAlertItem,
  distanceMeters: number,
  level: VoiceCoachLevel
): string {
  const distStr = spokenDistance(distanceMeters);
  switch (alert.kind) {
    case 'camera':
      if (alert.speedLimitKmh) {
        return level === 'concise'
          ? `Camera ${distStr}, giới hạn ${alert.speedLimitKmh}.`
          : `Cảnh báo! Phía trước ${distStr} có camera phạt nguội, tốc độ tối đa ${alert.speedLimitKmh} ki lô mét trên giờ.`;
      }
      return level === 'concise'
        ? `Camera phạt nguội ${distStr}.`
        : `Cảnh báo! Phía trước ${distStr} có camera phạt nguội, chú ý tốc độ và đèn tín hiệu.`;
    case 'no_motorbike':
      return level === 'concise'
        ? 'Cấm xe máy phía trước!'
        : `Cảnh báo khẩn! Phía trước ${distStr} có biển P 104 cấm xe máy, vui lòng chuyển hướng.`;
    case 'no_bicycle':
      return level === 'concise'
        ? 'Cấm xe đạp phía trước!'
        : `Chú ý! Phía trước ${distStr} cấm xe đạp và xe thô sơ, vui lòng đi đường gom.`;
    case 'speed_sign':
      if (alert.speedLimitKmh) {
        return level === 'concise'
          ? `Biển ${alert.speedLimitKmh} sau ${distStr}.`
          : `Chú ý! Sau ${distStr} có biển giới hạn tốc độ ${alert.speedLimitKmh} ki lô mét trên giờ.`;
      }
      return `Chú ý biển giới hạn tốc độ sau ${distStr}.`;
    case 'flood':
      return level === 'concise'
        ? `Ngập nước ${distStr}.`
        : `Cảnh báo! Cộng đồng vừa báo điểm ngập úng cách ${distStr}, giảm tốc độ và tránh vùng nước sâu.`;
    case 'traffic_jam':
      return level === 'concise'
        ? `Ùn tắc ${distStr}.`
        : `Thông báo! Phía trước ${distStr} đang ùn tắc giao thông, cân nhắc đổi tuyến.`;
    case 'railway':
      return `Chú ý giao nhau với đường sắt sau ${distStr}.`;
    case 'school_zone':
      return `Khu vực trường học sau ${distStr}, giảm tốc độ.`;
    default:
      return `Chú ý ${alert.title} cách ${distStr}.`;
  }
}

export function buildVoiceCoachOverspeedPrompt(
  currentKmh: number,
  limitKmh: number,
  level: VoiceCoachLevel
): string {
  if (level === 'concise') {
    return `Quá tốc độ ${limitKmh}!`;
  }
  return `Cảnh báo! Bạn đang đi ${Math.round(currentKmh)} ki lô mét trên giờ, vượt giới hạn ${limitKmh}. Vui lòng giảm tốc độ.`;
}
