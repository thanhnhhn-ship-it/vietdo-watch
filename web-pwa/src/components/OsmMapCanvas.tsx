import React, { useEffect, useRef } from 'react';
import L from 'leaflet';
import {
  SOVEREIGNTY_LABELS,
  type AppSettings,
  type ComputedRoute,
  type LatLng,
  type PlaceItem,
  type RoadAlertItem,
} from '../types';
import { getTrafficSignMarkerHtml } from './VietnamTrafficSigns';

interface OsmMapCanvasProps {
  center: LatLng;
  zoom: number;
  cameraTick: number;
  tileVersion: number;
  settings: AppSettings;
  userLocation: LatLng | null;
  gpsAccuracyMeters: number | null;
  places: PlaceItem[];
  roadAlerts: RoadAlertItem[];
  selectedPlace: PlaceItem | null;
  homePlace: PlaceItem | null;
  workPlace: PlaceItem | null;
  activeRoute: ComputedRoute | null;
  onSelectPlace: (place: PlaceItem) => void;
  onTapCoordinate: (coord: LatLng) => void;
  onCameraChange: (coord: LatLng, zoom: number) => void;
}

interface TileLayerSpec {
  url: string;
  minZoom?: number;
  maxZoom?: number;
  maxNativeZoom?: number;
  opacity?: number;
  detectRetina?: boolean;
  keepBuffer?: number;
  updateWhenIdle?: boolean;
  tileSize?: number;
  zoomOffset?: number;
  className?: string;
}

function appendCacheBust(url: string, tileVersion: number): string {
  if (tileVersion <= 0) return url;
  return `${url}${url.includes('?') ? '&' : '?'}rt=${tileVersion}`;
}

function getTileLayerSpecs(
  settings: AppSettings,
  tileVersion: number
): {
  layers: TileLayerSpec[];
  isDarkFilter: boolean;
} {
  const engine = settings.mapEngine;

  switch (engine) {
    case 'osm_dark':
      return {
        layers: [
          {
            url: appendCacheBust('https://tile.openstreetmap.org/{z}/{x}/{y}.png', tileVersion),
            maxZoom: 19,
            maxNativeZoom: 19,
            detectRetina: true,
          },
        ],
        isDarkFilter: true,
      };
    case 'satellite':
      return {
        layers: [
          {
            // Nền 30cm Retina tải tức thì (~50ms) — không bao giờ bị mờ hay chờ khi kéo/phóng
            url: appendCacheBust(
              'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
              tileVersion
            ),
            maxZoom: 19,
            maxNativeZoom: 19,
            detectRetina: true,
            keepBuffer: 4,
          },
          {
            // Lớp Fusion Thông minh 30cm + Sentinel-2 2026 (giữ 30cm siêu nét cho nhà/phố + cập nhật công trình/đường mới cuối 2026)
            url: appendCacheBust('/api/sentinel-tile/{z}/{x}/{y}.webp', tileVersion),
            minZoom: 12,
            maxZoom: 19,
            maxNativeZoom: 17,
            tileSize: 512,
            zoomOffset: -1,
            opacity: 1,
            detectRetina: false,
            keepBuffer: 1,
            updateWhenIdle: true,
          },
          {
            // Lớp đường giao thông, cao tốc & cầu mới sắc nét
            url: appendCacheBust(
              'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Transportation/MapServer/tile/{z}/{y}/{x}',
              tileVersion
            ),
            maxZoom: 19,
            maxNativeZoom: 17,
            opacity: 0.74,
            detectRetina: false,
            keepBuffer: 2,
          },
          {
            // Lớp nhãn địa danh, tên phố & phường/xã Việt Nam rõ nét
            url: appendCacheBust(
              'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
              tileVersion
            ),
            maxZoom: 19,
            maxNativeZoom: 17,
            opacity: 0.96,
            detectRetina: false,
            keepBuffer: 2,
          },
        ],
        isDarkFilter: false,
      };
    case 'topo':
      return {
        layers: [
          {
            url: appendCacheBust('https://tile.opentopomap.org/{z}/{x}/{y}.png', tileVersion),
            maxZoom: 17,
            maxNativeZoom: 17,
            detectRetina: false,
          },
        ],
        isDarkFilter: false,
      };
    default:
      return {
        layers: [
          {
            url: appendCacheBust('https://tile.openstreetmap.org/{z}/{x}/{y}.png', tileVersion),
            maxZoom: 19,
            maxNativeZoom: 19,
            detectRetina: true,
          },
        ],
        isDarkFilter: false,
      };
  }
}

export const OsmMapCanvas: React.FC<OsmMapCanvasProps> = ({
  center,
  zoom,
  cameraTick,
  tileVersion,
  settings,
  userLocation,
  gpsAccuracyMeters,
  places,
  roadAlerts,
  selectedPlace,
  homePlace,
  workPlace,
  activeRoute,
  onSelectPlace,
  onTapCoordinate,
  onCameraChange,
}) => {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<L.Map | null>(null);
  const activeTileLayersRef = useRef<L.TileLayer[]>([]);
  const overlaysRef = useRef<L.LayerGroup | null>(null);
  const lastFittedRouteIdRef = useRef<string | null>(null);
  const callbacksRef = useRef({ onSelectPlace, onTapCoordinate, onCameraChange });
  callbacksRef.current = { onSelectPlace, onTapCoordinate, onCameraChange };

  useEffect(() => {
    if (!containerRef.current || mapRef.current) return;
    const map = L.map(containerRef.current, {
      center: [center.lat, center.lng],
      zoom,
      zoomControl: false,
      attributionControl: false,
      preferCanvas: true,
    });
    overlaysRef.current = L.layerGroup().addTo(map);

    map.on('click', (e: L.LeafletMouseEvent) => {
      callbacksRef.current.onTapCoordinate({ lat: e.latlng.lat, lng: e.latlng.lng });
    });

    map.on('moveend', () => {
      const c = map.getCenter();
      callbacksRef.current.onCameraChange({ lat: c.lat, lng: c.lng }, map.getZoom());
    });

    mapRef.current = map;
    return () => {
      map.remove();
      mapRef.current = null;
      activeTileLayersRef.current = [];
      overlaysRef.current = null;
    };
  }, []);

  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    activeTileLayersRef.current.forEach((layer) => {
      map.removeLayer(layer);
    });
    activeTileLayersRef.current = [];

    const { layers, isDarkFilter } = getTileLayerSpecs(settings, tileVersion);
    activeTileLayersRef.current = layers.map((spec) =>
      L.tileLayer(spec.url, {
        minZoom: spec.minZoom ?? 0,
        maxZoom: spec.maxZoom ?? 19,
        maxNativeZoom: spec.maxNativeZoom,
        tileSize: spec.tileSize ?? 256,
        zoomOffset: spec.zoomOffset ?? 0,
        opacity: spec.opacity ?? 1,
        detectRetina: spec.detectRetina ?? false,
        updateWhenZooming: false,
        updateWhenIdle: spec.updateWhenIdle ?? false,
        keepBuffer: spec.keepBuffer ?? 3,
        className: spec.className ?? '',
      }).addTo(map)
    );

    const container = containerRef.current;
    if (container) {
      container.classList.toggle('osm-dark-tiles', isDarkFilter);
    }
  }, [settings.mapEngine, tileVersion]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    map.setView([center.lat, center.lng], zoom, { animate: true });
  }, [cameraTick]);

  useEffect(() => {
    const map = mapRef.current;
    const group = overlaysRef.current;
    if (!map || !group) return;
    group.clearLayers();

    if (settings.showSovereigntyLabels) {
      SOVEREIGNTY_LABELS.forEach((lbl) => {
        const icon = L.divIcon({
          className: 'vn-sovereignty-marker',
          html: lbl.isArchipelago
            ? `<div class="vn-sov-pill"><span class="vn-sov-dot"></span>${lbl.title}</div>`
            : `<div class="vn-sea-label">${lbl.title}</div>`,
          iconSize: [0, 0],
        });
        L.marker([lbl.lat, lbl.lng], { icon, interactive: false }).addTo(group);
      });
    }

    if (settings.showRoadAlerts && roadAlerts.length > 0) {
      roadAlerts.forEach((alert) => {
        const icon = L.divIcon({
          className: 'pin-wrapper',
          html: getTrafficSignMarkerHtml(alert),
          iconSize: [28, 28],
          iconAnchor: [14, 14],
        });
        const popupHtml = `
          <div class="vn-sign-popup">
            <div class="vn-sign-popup-head">
              <span class="vn-sign-popup-code">${alert.signCode || 'VN'}</span>
              <strong>${alert.title}</strong>
            </div>
            ${alert.subtitle ? `<div class="vn-sign-popup-sub">${alert.subtitle}</div>` : ''}
          </div>
        `;
        L.marker([alert.lat, alert.lng], { icon })
          .bindPopup(popupHtml, { closeButton: false, className: 'vn-leaflet-popup' })
          .addTo(group);
      });
    }

    if (activeRoute && activeRoute.polyline.length >= 2) {
      const latlngs = activeRoute.polyline.map((p) => [p.lat, p.lng] as [number, number]);
      const routeMainColor =
        settings.vietTheme === 'ngoc_bich'
          ? '#0f766e'
          : settings.vietTheme === 'pho_co_oled'
            ? '#f59e0b'
            : '#c81e1e';
      const routeHaloColor =
        settings.vietTheme === 'pho_co_oled' ? '#fef08a' : '#f4c430';

      L.polyline(latlngs, { color: routeHaloColor, weight: 10, opacity: 0.42 }).addTo(group);
      const line = L.polyline(latlngs, { color: routeMainColor, weight: 5.5, opacity: 0.96 }).addTo(group);
      if (lastFittedRouteIdRef.current !== activeRoute.id) {
        lastFittedRouteIdRef.current = activeRoute.id;
        map.fitBounds(line.getBounds(), { paddingTopLeft: [32, 120], paddingBottomRight: [32, 260] });
      }
    }

    if (homePlace) {
      const icon = L.divIcon({
        className: 'pin-wrapper',
        html: `<div class="map-pin pin-home">N</div>`,
        iconSize: [28, 28],
        iconAnchor: [14, 14],
      });
      L.marker([homePlace.lat, homePlace.lng], { icon })
        .on('click', () => callbacksRef.current.onSelectPlace(homePlace))
        .addTo(group);
    }

    if (workPlace) {
      const icon = L.divIcon({
        className: 'pin-wrapper',
        html: `<div class="map-pin pin-work">C</div>`,
        iconSize: [28, 28],
        iconAnchor: [14, 14],
      });
      L.marker([workPlace.lat, workPlace.lng], { icon })
        .on('click', () => callbacksRef.current.onSelectPlace(workPlace))
        .addTo(group);
    }

    places
      .filter((p) => p.id !== selectedPlace?.id)
      .forEach((place) => {
        const icon = L.divIcon({
          className: 'pin-wrapper',
          html: `<div class="map-pin pin-poi"></div>`,
          iconSize: [20, 20],
          iconAnchor: [10, 10],
        });
        L.marker([place.lat, place.lng], { icon })
          .on('click', () => callbacksRef.current.onSelectPlace(place))
          .addTo(group);
      });

    if (selectedPlace) {
      const icon = L.divIcon({
        className: 'pin-wrapper',
        html: `<div class="map-pin pin-selected"></div>`,
        iconSize: [28, 28],
        iconAnchor: [14, 14],
      });
      L.marker([selectedPlace.lat, selectedPlace.lng], { icon }).addTo(group);
    }

    if (userLocation) {
      if (gpsAccuracyMeters && gpsAccuracyMeters > 0 && gpsAccuracyMeters <= 300) {
        L.circle([userLocation.lat, userLocation.lng], {
          radius: gpsAccuracyMeters,
          color: '#b91c1c',
          weight: 1.2,
          fillColor: '#f4c430',
          fillOpacity: 0.14,
          interactive: false,
        }).addTo(group);
      }
      const icon = L.divIcon({
        className: 'pin-wrapper',
        html: `<div class="gps-user-dot"><span class="gps-user-pulse"></span><span class="gps-user-core"></span></div>`,
        iconSize: [26, 26],
        iconAnchor: [13, 13],
      });
      L.marker([userLocation.lat, userLocation.lng], { icon, interactive: false }).addTo(group);
    }
  }, [
    settings.showSovereigntyLabels,
    settings.showRoadAlerts,
    settings.vietTheme,
    roadAlerts,
    activeRoute,
    homePlace,
    workPlace,
    places,
    selectedPlace,
    userLocation,
    gpsAccuracyMeters,
  ]);

  return <div ref={containerRef} style={{ width: '100%', height: '100%' }} />;
};
