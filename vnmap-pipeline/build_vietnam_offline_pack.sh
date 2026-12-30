#!/usr/bin/env bash
set -euo pipefail

VERSION=$(date -u +"%Y.%m.%d")
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR="${ROOT_DIR}/work"
DISTDIR="${ROOT_DIR}/dist/${VERSION}"
mkdir -p "${WORKDIR}" "${DISTDIR}" "${WORKDIR}/valhalla_tiles"

echo "=== [1/6] Tải dữ liệu OpenStreetMap Việt Nam mới nhất ==="
curl -fL --retry 3 \
  -o "${WORKDIR}/vietnam-raw.osm.pbf" \
  "https://download.geofabrik.de/asia/vietnam-latest.osm.pbf"

echo "=== [2/6] Chuẩn hóa luật xe máy VN & gộp nhãn chủ quyền Hoàng Sa - Trường Sa ==="
docker run --rm \
  -v "${WORKDIR}:/work" \
  -v "${ROOT_DIR}/data:/data" \
  -v "${ROOT_DIR}/scripts:/scripts" \
  python:3.12-slim bash -c "
    apt-get update -qq && apt-get install -y -qq osmium-tool >/dev/null
    pip install -q osmium
    python3 /scripts/sanitize_vn_osm.py /work/vietnam-raw.osm.pbf /work/vietnam-clean.osm.pbf
    osmium merge /work/vietnam-clean.osm.pbf /data/sovereignty_vn.osm \
      -o /work/vietnam-final.osm.pbf --overwrite
  "

echo "=== [3/6] Biên dịch Bản đồ Vector PMTiles toàn Việt Nam (Planetiler) ==="
docker run --rm -e JAVA_TOOL_OPTIONS="-Xmx6g" \
  -v "${WORKDIR}:/data" \
  ghcr.io/onthegomap/planetiler:latest \
  --osm-path=/data/vietnam-final.osm.pbf \
  --output=/data/vn-full.pmtiles \
  --download \
  --maxzoom=15 \
  --force

cp "${WORKDIR}/vn-full.pmtiles" "${DISTDIR}/vn-full.pmtiles"

echo "=== [4/6] Cắt gói PMTiles theo Vùng/Thành phố cho Apple Watch ==="
for region in north central south hanoi hcm; do
  docker run --rm \
    -v "${WORKDIR}:/work" \
    -v "${ROOT_DIR}/data/regions:/regions" \
    -v "${DISTDIR}:/dist" \
    ghcr.io/protomaps/go-pmtiles:latest \
    extract /work/vn-full.pmtiles "/dist/vn-${region}.pmtiles" \
    --region="/regions/${region}.geojson" \
    --maxzoom=15
done

echo "=== [5/6] Biên dịch Đồ thị Định tuyến Valhalla (Xe máy / Ô tô / Đi bộ) ==="
docker run --rm -v "${WORKDIR}:/custom_files" \
  ghcr.io/gis-ops/docker-valhalla/valhalla:latest \
  bash -c "
    valhalla_build_config \
      --mjolnir-tile-dir /custom_files/valhalla_tiles \
      --mjolnir-tile-extract /custom_files/valhalla_tiles.tar \
      --mjolnir-timezone /custom_files/valhalla_tiles/timezones.sqlite \
      > /custom_files/valhalla.json
    valhalla_build_tiles -c /custom_files/valhalla.json /custom_files/vietnam-final.osm.pbf
    valhalla_build_extract -c /custom_files/valhalla.json -v
  "

if command -v zstd >/dev/null 2>&1; then
  zstd -19 -f "${WORKDIR}/valhalla_tiles.tar" -o "${DISTDIR}/vn-routing-valhalla.tar.zst"
else
  cp "${WORKDIR}/valhalla_tiles.tar" "${DISTDIR}/vn-routing-valhalla.tar"
fi

echo "=== [6/6] Tạo CSDL Tìm kiếm Offline Tiếng Việt (SQLite FTS5 + R-Tree) ==="
docker run --rm \
  -v "${WORKDIR}:/work" \
  -v "${DISTDIR}:/dist" \
  -v "${ROOT_DIR}/scripts:/scripts" \
  python:3.12-slim bash -c "
    pip install -q osmium
    python3 /scripts/build_vn_search_db.py /work/vietnam-final.osm.pbf /dist/vn-search.sqlite
  "

echo "=== Sinh manifest.json & mã băm SHA-256 ==="
python3 - <<EOF
import glob, hashlib, json, os
dist = "${DISTDIR}"
files = []
for path in sorted(glob.glob(os.path.join(dist, "*"))):
    name = os.path.basename(path)
    if name == "manifest.json":
        continue
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    files.append({
        "id": name.split(".")[0],
        "file": name,
        "size_bytes": os.path.getsize(path),
        "sha256": h.hexdigest()
    })
manifest = {
    "version": "${VERSION}",
    "min_watchos": "10.0",
    "sovereignty_verified": True,
    "packs": files
}
with open(os.path.join(dist, "manifest.json"), "w", encoding="utf-8") as f:
    json.dump(manifest, f, ensure_ascii=False, indent=2)
print("Hoàn tất đóng gói:", os.path.join(dist, "manifest.json"))
EOF
