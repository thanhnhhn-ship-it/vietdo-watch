import React, { useState } from 'react';
import { X, Plus, Minus, Compass, LocateFixed } from 'lucide-react';
import { Viet3DMapCanvas } from './Viet3DMapCanvas';
import {
  DongSonCrestSvg,
  VietTrafficSignSvg,
  type NearbySignDisplay,
} from './VietnamTrafficSigns';
import {
  formatDistance,
  type AppSettings,
  type ComputedRoute,
  type LatLng,
  type PlaceItem,
  type RoadAlertItem,
  type RoadSpeedIntel,
  type TravelMode,
} from '../types';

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
  selectedPlace: PlaceItem | null;
  activeRoute: ComputedRoute | null;
  onClose: () => void;
}

/** Chế độ Mô phỏng & Xem trước Apple Watch 3D trực tiếp (bản đồ 3D thật, đồng hồ tốc độ P.127 & biển báo QCVN 41) */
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
  selectedPlace,
  activeRoute,
  onClose,
}) => {
  const [watchCenter, setWatchCenter] = useState<LatLng>(userLocation ?? center);
  const [watchZoom, setWatchZoom] = useState<number>(Math.max(zoom, 15.6));
  const [watchBearing, setWatchBearing] = useState<number>(0);
  const [watch3D, setWatch3D] = useState<boolean>(true);
  const [watchTick, setWatchTick] = useState<number>(0);

  const effectiveLimit =
    travelMode === 'motorbike'
      ? (roadIntel?.motorbikeLimitKmh ?? 50)
      : (roadIntel?.carLimitKmh ?? 50);
  const nearest = nearbySigns[0];
  const nowClock = new Date().toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' });

  const nudgeCamera = (nextCenter: LatLng, nextZoom: number, nextBearing = watchBearing) => {
    setWatchCenter(nextCenter);
    setWatchZoom(nextZoom);
    setWatchBearing(nextBearing);
    setWatchTick((t) => t + 1);
  };

  return (
    <div className="watch-modal-backdrop" role="dialog" aria-modal="true" aria-label="Chế độ xem Apple Watch 3D">
      <div className="watch-modal-shell">
        <div className="watch-modal-header">
          <div className="watch-modal-title-row">
            <DongSonCrestSvg size={22} />
            <div>
              <h3>Apple Watch 3D • ViệtĐồ</h3>
              <p>Tòa nhà 3D nổi khối • Tốc độ P.127 • QCVN 41</p>
            </div>
          </div>
          <button type="button" className="icon-btn" onClick={onClose} aria-label="Đóng xem Apple Watch 3D">
            <X size={18} />
          </button>
        </div>

        <div className="watch-case-wrap">
          {/* Vỏ khung Apple Watch Ultra Titanium với nút Digital Crown tương tác */}
          <div className="watch-bezel">
            <div className="watch-screen">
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
                  homePlace={null}
                  workPlace={null}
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

              {/* Thanh trạng thái trên cùng Apple Watch */}
              <div className="watch-hud-top">
                <span className="watch-badge-3d" onClick={() => setWatch3D((v) => !v)}>
                  {watch3D ? '3D' : '2D'}
                </span>
                <span className="watch-road-pill">
                  {roadIntel?.roadName || 'ViệtĐồ 3D'}
                </span>
                <span className="watch-clock">{nowClock}</span>
              </div>

              {/* Cụm Tốc độ P.127 + Biển báo QCVN 41 trên cổ tay */}
              <div className="watch-hud-bottom">
                <div className="watch-speed-pill">
                  <VietTrafficSignSvg kind="speed_sign" speedLimit={effectiveLimit} size={28} />
                  <div className="watch-speed-val">
                    <strong>{Math.round(speedKmh)}</strong>
                    <span>km/h</span>
                  </div>
                </div>

                {nearest && (
                  <div className="watch-alert-mini">
                    <VietTrafficSignSvg kind={nearest.alert.kind} speedLimit={nearest.alert.speedLimitKmh} size={20} />
                    <span>
                      {nearest.alert.signCode} • {formatDistance(nearest.distanceMeters, settings.distanceUnit)}
                    </span>
                  </div>
                )}

                <button
                  type="button"
                  className="watch-gps-mini"
                  onClick={() => nudgeCamera(userLocation ?? center, 16.2, 0)}
                  aria-label="Về tâm vị trí trên Watch"
                >
                  <LocateFixed size={14} />
                </button>
              </div>
            </div>

            {/* Digital Crown bên phải điều chỉnh zoom 3D mượt */}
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

        <div className="watch-modal-footer">
          <button
            type="button"
            className="btn-secondary"
            onClick={() => setWatch3D((v) => !v)}
          >
            {watch3D ? 'Chuyển góc nhìn 2D' : 'Bật góc nhìn 3D nổi khối'}
          </button>
          <button
            type="button"
            className="btn-secondary"
            onClick={() => nudgeCamera(watchCenter, watchZoom, (watchBearing + 45) % 360)}
          >
            Xoay 360° 3D
          </button>
        </div>
      </div>
    </div>
  );
};
