/// <reference types="vite/client" />

interface ImportMetaEnv {
  [key: string]: any;
}
interface ImportMeta {
  readonly env: ImportMetaEnv;
}

declare module 'lucide-react';
declare module 'maplibre-gl' {
  export type StyleSpecification = any;
  export type ExpressionSpecification = any;
  export type Map = any;
  export type Marker = any;
  export type Popup = any;
  export type LngLatBounds = any;
  export const Map: any;
  export const Marker: any;
  export const Popup: any;
  export const LngLatBounds: any;
  export function setWorkerUrl(url: string): void;
  const content: any;
  export default content;
}
declare module '@vis.gl/react-google-maps';
