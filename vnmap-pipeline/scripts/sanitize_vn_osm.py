#!/usr/bin/env python3
"""
Chuẩn hóa dữ liệu OpenStreetMap Việt Nam trước khi biên dịch PMTiles & Valhalla:
- Bắt buộc gắn motorcycle=no, moped=no, mofa=no cho các tuyến cao tốc / đường cạn cấm xe máy tại VN.
- Đảm bảo ưu tiên tên tiếng Việt (name:vi) cho đường phố và địa danh.
"""
import os
import sys
import osmium


class VietnamOSMSanitizer(osmium.SimpleHandler):
    def __init__(self, writer: osmium.SimpleWriter):
        super().__init__()
        self.writer = writer

    def node(self, n):
        self.writer.add_node(n)

    def way(self, w):
        tags = dict(w.tags)
        highway = tags.get("highway", "")
        motorroad = tags.get("motorroad", "")

        # Luật giao thông đường bộ Việt Nam: cấm xe máy đi vào cao tốc / đường dành riêng cho ô tô
        if highway in ("motorway", "motorway_link") or motorroad == "yes":
            tags["motorcycle"] = "no"
            tags["moped"] = "no"
            tags["mofa"] = "no"

        if "name:vi" in tags and tags["name:vi"].strip():
            tags["name"] = tags["name:vi"].strip()

        mutable_way = w.replace(tags=tags)
        self.writer.add_way(mutable_way)

    def relation(self, r):
        self.writer.add_relation(r)


def main():
    if len(sys.argv) != 3:
        print("Cách dùng: sanitize_vn_osm.py <input.osm.pbf> <output.osm.pbf>")
        sys.exit(1)

    src, dst = sys.argv[1], sys.argv[2]
    if os.path.exists(dst):
        os.remove(dst)

    writer = osmium.SimpleWriter(dst)
    try:
        handler = VietnamOSMSanitizer(writer)
        handler.apply_file(src)
    finally:
        writer.close()

    print(f"Đã chuẩn hóa luật giao thông VN: {dst}")


if __name__ == "__main__":
    main()
