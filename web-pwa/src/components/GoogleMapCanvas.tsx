import React, { useEffect, useState } from 'react';
import {
  APIProvider,
  Map as GoogleMap,
  AdvancedMarker,
  Pin,
  useMap,
} from '@vis.gl/react-google-maps';
import type { AppSettings, ComputedRoute, LatLng, PlaceItem } from '../types';

interface GoogleMapCanvasProps {
  apiKey: string;
  mapId: string;
  center: LatLng;
  zoom: number;
  cameraTick: number;
  settings: AppSettings;
  userLocation: LatLng | null;
  places: PlaceItem[];
  selectedPlace: PlaceItem | null;
  homePlace: PlaceItem | null;
  workPlace: PlaceItem | null;
  activeRoute: ComputedRoute | null;
  onSelectPlace: (place: PlaceItem) => void;
  onTapCoordinate: (coord: LatLng) => void;
  onCameraChange: (coord: LatLng, zoom: number) => void;
  onAuthError: (message: string) => void;
}

function MapOverlaysController({
  center,
  zoom,
  cameraTick,
  settings,
  activeRoute,
}: {
  center: LatLng;
  zoom: number;
  cameraTick: number;
  settings: AppSettings;
  activeRoute: ComputedRoute | null;
}) {
  const map = useMap();

  useEffect(() => {
    if (!map) return;
    map.panTo(center);
    map.setZoom(zoom);
  }, [map, cameraTick]);

  useEffect(() => {
    if (!map) return;
    if (!settings.showTrafficLayer) return;
    const trafficLayer = new google.maps.TrafficLayer();
    trafficLayer.setMap(map);
    return () => trafficLayer.setMap(null);
  }, [map, settings.showTrafficLayer]);

  useEffect(() => {
    if (!map || !activeRoute || activeRoute.polyline.length < 2) return;
    const path = activeRoute.polyline.map((p) => ({ lat: p.lat, lng: p.lng }));
    const casing = new google.maps.Polyline({
      path,
      strokeColor: '#1d4ed8',
      strokeOpacity: 0.35,
      strokeWeight: 9,
      geodesic: true,
      map,
    });
    const line = new google.maps.Polyline({
      path,
      strokeColor: '#2563eb',
      strokeOpacity: 0.95,
      strokeWeight: 5,
      geodesic: true,
      map,
    });

    const bounds = new google.maps.LatLngBounds();
    path.forEach((pt) => bounds.extend(pt));
    map.fitBounds(bounds, { top: 110, bottom: 260, left: 36, right: 36 });

    return () => {
      casing.setMap(null);
      line.setMap(null);
    };
  }, [map, activeRoute?.id]);

  return null;
}

export const GoogleMapCanvas: React.FC<GoogleMapCanvasProps> = ({
  apiKey,
  mapId,
  center,
  zoom,
  cameraTick,
  settings,
  userLocation,
  places,
  selectedPlace,
  homePlace,
  workPlace,
  activeRoute,
  onSelectPlace,
  onTapCoordinate,
  onCameraChange,
  onAuthError,
}) => {
  const [authFailed, setAuthFailed] = useState(false);

  useEffect(() => {
    (window as unknown as { gm_authFailure?: () => void }).gm_authFailure = () => {
      setAuthFailed(true);
      onAuthError(
        'Xác thực Google Maps thất bại (gm_authFailure). Hãy kiểm tra giới hạn HTTP referrer và API Key trong Cài đặt.'
      );
    };
  }, [onAuthError]);

  if (!apiKey || authFailed) {
    return null;
  }

  return (
    <APIProvider apiKey={apiKey} language={settings.voiceLanguage === 'en-US' ? 'en' : 'vi'} region="VN">
      <div style={{ width: '100%', height: '100%' }}>
        <GoogleMap
          defaultCenter={center}
          defaultZoom={zoom}
          mapId={mapId || 'DEMO_MAP_ID'}
          mapTypeId={settings.googleMapType}
          internalUsageAttributionIds={['gmp_git_agentskills_v1']}
          gestureHandling="greedy"
          disableDefaultUI
          style={{ width: '100%', height: '100%' }}
          onClick={(ev: any) => {
            const ll = ev.detail?.latLng;
            if (ll) onTapCoordinate({ lat: ll.lat, lng: ll.lng });
          }}
          onCameraChanged={(ev: any) => {
            const c = ev.detail?.center;
            const z = ev.detail?.zoom;
            if (c && typeof z === 'number') {
              onCameraChange({ lat: c.lat, lng: c.lng }, z);
            }
          }}
        >
          <MapOverlaysController
            center={center}
            zoom={zoom}
            cameraTick={cameraTick}
            settings={settings}
            activeRoute={activeRoute}
          />

          {userLocation && (
            <AdvancedMarker position={userLocation} title="Vị trí của bạn">
              <div className="gps-user-dot">
                <span className="gps-user-pulse" />
                <span className="gps-user-core" />
              </div>
            </AdvancedMarker>
          )}

          {homePlace && (
            <AdvancedMarker
              position={{ lat: homePlace.lat, lng: homePlace.lng }}
              title="Nhà riêng"
              onClick={() => onSelectPlace(homePlace)}
            >
              <Pin background="#16a34a" borderColor="#14532d" glyphColor="#ffffff" glyphText="N" />
            </AdvancedMarker>
          )}

          {workPlace && (
            <AdvancedMarker
              position={{ lat: workPlace.lat, lng: workPlace.lng }}
              title="Cơ quan"
              onClick={() => onSelectPlace(workPlace)}
            >
              <Pin background="#2563eb" borderColor="#1e3a8a" glyphColor="#ffffff" glyphText="C" />
            </AdvancedMarker>
          )}

          {places
            .filter((p) => p.id !== selectedPlace?.id)
            .map((place) => (
              <AdvancedMarker
                key={place.id}
                position={{ lat: place.lat, lng: place.lng }}
                title={place.name}
                onClick={() => onSelectPlace(place)}
              >
                <Pin background="#f97316" borderColor="#9a3412" glyphColor="#ffffff" />
              </AdvancedMarker>
            ))}

          {selectedPlace && (
            <AdvancedMarker
              position={{ lat: selectedPlace.lat, lng: selectedPlace.lng }}
              title={selectedPlace.name}
            >
              <Pin background="#dc2626" borderColor="#7f1d1d" glyphColor="#ffffff" scale={1.15} />
            </AdvancedMarker>
          )}
        </GoogleMap>
      </div>
    </APIProvider>
  );
};
