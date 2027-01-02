import React, { useState } from 'react';
import {
  X,
  Camera,
  Gauge,
  Waves,
  TrafficCone,
  CarFront,
  CheckCircle2,
  Send,
} from 'lucide-react';
import type { LatLng, RoadAlertItem } from '../types';

type ReportKind = 'camera' | 'speed_sign' | 'flood' | 'traffic_jam' | 'construction';

interface CommunityReportModalProps {
  location: LatLng;
  roadName?: string | null;
  onSubmitted: (alert: RoadAlertItem) => void;
  onClose: () => void;
}

const REPORT_OPTIONS: Array<{
  kind: ReportKind;
  label: string;
  sub: string;
  color: string;
  icon: React.ReactNode;
}> = [
  {
    kind: 'camera',
    label: 'Camera phạt nguội',
    sub: 'Camera AI đèn đỏ / bắn tốc độ',
    color: '#1d4ed8',
    icon: <Camera size={20} />,
  },
  {
    kind: 'speed_sign',
    label: 'Biển tốc độ P.127',
    sub: 'Cập nhật tốc độ mới cắm',
    color: '#b91c1c',
    icon: <Gauge size={20} />,
  },
  {
    kind: 'flood',
    label: 'Ngập úng / Trơn trượt',
    sub: 'Đường ngập nước, ổ gà nguy hiểm',
    color: '#0284c7',
    icon: <Waves size={20} />,
  },
  {
    kind: 'traffic_jam',
    label: 'Ùn tắc giao thông',
    sub: 'Kẹt xe cục bộ giờ cao điểm',
    color: '#dc2626',
    icon: <CarFront size={20} />,
  },
  {
    kind: 'construction',
    label: 'Công trường / Cấm đường',
    sub: 'Rào chắn, phân luồng tạm thời',
    color: '#d97706',
    icon: <TrafficCone size={20} />,
  },
];

const SPEED_PRESETS = [30, 40, 50, 60, 80, 100];

/** Cửa sổ Báo cáo Giao thông Cộng đồng 1 chạm giúp bản đồ, biển báo, camera & tốc độ luôn mới nhất thời gian thực */
export const CommunityReportModal: React.FC<CommunityReportModalProps> = ({
  location,
  roadName,
  onSubmitted,
  onClose,
}) => {
  const [selectedKind, setSelectedKind] = useState<ReportKind>('camera');
  const [speedPreset, setSpeedPreset] = useState<number>(50);
  const [note, setNote] = useState<string>('');
  const [isSubmitting, setIsSubmitting] = useState<boolean>(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [doneMsg, setDoneMsg] = useState<string | null>(null);

  async function handleSubmit() {
    setIsSubmitting(true);
    setErrorMsg(null);
    try {
      const resp = await fetch('/api/community-reports', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          kind: selectedKind,
          lat: location.lat,
          lng: location.lng,
          speedLimitKmh: selectedKind === 'speed_sign' ? speedPreset : undefined,
          note: note.trim() || undefined,
        }),
      });
      const data = await resp.json().catch(() => ({}));
      if (!resp.ok || !data?.report) {
        throw new Error(data?.error || 'Không gửi được báo cáo lúc này.');
      }
      const r = data.report;
      const item: RoadAlertItem = {
        id: r.id,
        kind: r.kind,
        signCode: r.signCode,
        title: r.title,
        subtitle: `${r.subtitle} • ${r.confirmations} xác nhận`,
        speedLimitKmh: r.speedLimitKmh ?? null,
        lat: r.lat,
        lng: r.lng,
        isCommunity: true,
        confirmations: r.confirmations,
        reportedAt: r.reportedAt,
      };
      setDoneMsg(data.merged ? 'Đã cộng thêm 1 xác nhận vào điểm cảnh báo!' : 'Đã cập nhật lên bản đồ thời gian thực!');
      onSubmitted(item);
      window.setTimeout(() => onClose(), 850);
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Lỗi kết nối máy chủ.');
    } finally {
      setIsSubmitting(false);
    }
  }

  return (
    <div className="watch-modal-backdrop" role="dialog" aria-modal="true" aria-label="Báo cáo giao thông thời gian thực">
      <div className="report-modal-shell">
        <div className="watch-modal-header">
          <div>
            <h3 style={{ margin: 0, fontSize: '15.5px', fontWeight: 800 }}>Cập nhật Giao thông Trực tiếp</h3>
            <p style={{ margin: '2px 0 0', fontSize: '11px', color: 'var(--text-secondary)' }}>
              {roadName || `${location.lat.toFixed(5)}, ${location.lng.toFixed(5)}`} • Chia sẻ ngay tới cộng đồng
            </p>
          </div>
          <button type="button" className="icon-btn" onClick={onClose} aria-label="Đóng báo cáo">
            <X size={18} />
          </button>
        </div>

        <div className="report-kind-grid">
          {REPORT_OPTIONS.map((opt) => (
            <button
              key={opt.kind}
              type="button"
              className={`report-kind-btn ${selectedKind === opt.kind ? 'active' : ''}`}
              onClick={() => setSelectedKind(opt.kind)}
            >
              <span className="report-kind-ico" style={{ background: opt.color }}>
                {opt.icon}
              </span>
              <span className="report-kind-copy">
                <strong>{opt.label}</strong>
                <span>{opt.sub}</span>
              </span>
            </button>
          ))}
        </div>

        {selectedKind === 'speed_sign' && (
          <div className="report-speed-presets">
            <span className="report-sub-label">Chọn tốc độ tối đa trên biển P.127:</span>
            <div className="report-speed-row">
              {SPEED_PRESETS.map((spd) => (
                <button
                  key={spd}
                  type="button"
                  className={`report-spd-chip ${speedPreset === spd ? 'active' : ''}`}
                  onClick={() => setSpeedPreset(spd)}
                >
                  {spd}
                </button>
              ))}
            </div>
          </div>
        )}

        <input
          type="text"
          className="report-note-input"
          value={note}
          onChange={(e) => setNote(e.target.value)}
          placeholder="Ghi chú ngắn (vd: Ngã tư đèn đỏ, ngập 30cm...)"
          maxLength={85}
        />

        {errorMsg && <div className="status-err" role="alert">{errorMsg}</div>}
        {doneMsg && (
          <div className="status-ok">
            <CheckCircle2 size={15} /> {doneMsg}
          </div>
        )}

        <button
          type="button"
          className="btn-start-nav"
          onClick={() => void handleSubmit()}
          disabled={isSubmitting}
          style={{ width: '100%' }}
        >
          <Send size={15} />
          {isSubmitting ? 'Đang đồng bộ lên bản đồ...' : 'Gửi cập nhật lên bản đồ ngay'}
        </button>
      </div>
    </div>
  );
};
