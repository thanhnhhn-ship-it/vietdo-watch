#!/usr/bin/env python3
"""
Tạo CSDL Tìm kiếm địa chỉ & POI tiếng Việt ngoại tuyến (SQLite FTS5 + R-Tree) cho Apple Watch.
Hỗ trợ tìm có dấu/không dấu và tìm quanh vị trí hiện tại dưới 15 ms.
"""
import os
import re
import sqlite3
import sys
import unicodedata
import osmium

IMPORTANT_AMENITIES = {
    "fuel": "Cây xăng",
    "charging_station": "Trạm sạc điện",
    "hospital": "Bệnh viện",
    "clinic": "Phòng khám",
    "pharmacy": "Nhà thuốc",
    "atm": "ATM",
    "bank": "Ngân hàng",
    "restaurant": "Nhà hàng",
    "cafe": "Cà phê",
    "parking": "Bãi gửi xe",
    "police": "Công an",
    "school": "Trường học",
    "university": "Đại học",
    "marketplace": "Chợ",
}


def strip_vietnamese(text: str) -> str:
    text = text.replace("đ", "d").replace("Đ", "D")
    nfkd = unicodedata.normalize("NFKD", text)
    ascii_str = "".join(c for c in nfkd if not unicodedata.combining(c))
    return re.sub(r"\s+", " ", ascii_str).strip().lower()


class VietnamSearchExtractor(osmium.SimpleHandler):
    def __init__(self, conn: sqlite3.Connection):
        super().__init__()
        self.conn = conn
        self.batch = []

    def _add(self, name: str, category: str, addr: str, lat: float, lon: float, rank: int):
        if not name or not (7.0 <= lat <= 24.0 and 102.0 <= lon <= 118.0):
            return
        self.batch.append((name, strip_vietnamese(name), category, addr, lat, lon, rank))
        if len(self.batch) >= 5000:
            self.flush()

    def flush(self):
        if not self.batch:
            return
        cur = self.conn.cursor()
        for row in self.batch:
            cur.execute(
                "INSERT INTO places(name_vi, name_ascii, category, address, lat, lon, rank) VALUES (?,?,?,?,?,?,?)",
                row
            )
            rowid = cur.lastrowid
            cur.execute(
                "INSERT INTO places_rtree(id, min_lat, max_lat, min_lon, max_lon) VALUES (?,?,?,?,?)",
                (rowid, row[4], row[4], row[5], row[5])
            )
        self.conn.commit()
        self.batch.clear()

    def node(self, n):
        if not n.location.valid():
            return
        tags = n.tags
        name = tags.get("name:vi") or tags.get("name")
        if not name:
            return

        amenity = tags.get("amenity")
        place = tags.get("place")
        addr = ", ".join(filter(None, [
            tags.get("addr:housenumber"),
            tags.get("addr:street"),
            tags.get("addr:subdistrict"),
            tags.get("addr:district"),
            tags.get("addr:city")
        ]))

        if place in ("city", "town", "suburb", "quarter", "village", "archipelago"):
            rank = 100 if place in ("city", "archipelago") else 70
            self._add(name, "Địa danh", addr, n.location.lat, n.location.lon, rank)
        elif amenity in IMPORTANT_AMENITIES:
            self._add(name, IMPORTANT_AMENITIES[amenity], addr, n.location.lat, n.location.lon, 50)


def main():
    if len(sys.argv) != 3:
        print("Cách dùng: build_vn_search_db.py <vietnam-final.osm.pbf> <vn-search.sqlite>")
        sys.exit(1)

    pbf_path, db_path = sys.argv[1], sys.argv[2]
    if os.path.exists(db_path):
        os.remove(db_path)

    conn = sqlite3.connect(db_path)
    conn.executescript("""
        PRAGMA journal_mode = OFF;
        PRAGMA synchronous = OFF;
        CREATE TABLE places (
            id INTEGER PRIMARY KEY,
            name_vi TEXT NOT NULL,
            name_ascii TEXT NOT NULL,
            category TEXT NOT NULL,
            address TEXT,
            lat REAL NOT NULL,
            lon REAL NOT NULL,
            rank INTEGER DEFAULT 10
        );
        CREATE VIRTUAL TABLE places_fts USING fts5(
            name_vi, name_ascii, category, address,
            content='places', content_rowid='id',
            tokenize='unicode61 remove_diacritics 2'
        );
        CREATE VIRTUAL TABLE places_rtree USING rtree(
            id, min_lat, max_lat, min_lon, max_lon
        );
    """)

    handler = VietnamSearchExtractor(conn)
    handler.apply_file(pbf_path, locations=True)
    handler.flush()

    conn.executescript("""
        INSERT INTO places_fts(places_fts) VALUES('rebuild');
        INSERT INTO places_fts(places_fts) VALUES('optimize');
        VACUUM;
    """)
    conn.close()
    print(f"Đã tạo CSDL tìm kiếm Offline: {db_path} ({os.path.getsize(db_path) / 1e6:.1f} MB)")


if __name__ == "__main__":
    main()
