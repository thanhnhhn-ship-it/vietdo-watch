import Foundation
import Compression

/// Bộ đọc tệp PMTiles v3 thuần Swift không cần giải nén toàn tệp vào RAM.
/// Tối ưu riêng cho Apple Watch: chỉ dùng FileHandle.seek đọc đúng mảnh bản đồ cần vẽ (< 15 MB RAM).
public final class PMTilesReader {
    public struct Header {
        public let rootDirOffset: UInt64
        public let rootDirLength: UInt64
        public let leafDirsOffset: UInt64
        public let leafDirsLength: UInt64
        public let tileDataOffset: UInt64
        public let tileDataLength: UInt64
        public let internalCompression: UInt8
        public let tileCompression: UInt8
        public let tileType: UInt8 // 1=MVT, 2=PNG, 3=JPEG, 4=WEBP
        public let minZoom: UInt8
        public let maxZoom: UInt8
    }

    private struct DirectoryEntry {
        let tileId: UInt64
        let offset: UInt64
        let length: UInt32
        let runLength: UInt32
    }

    public let fileURL: URL
    public let header: Header
    private let fileHandle: FileHandle
    private var rootEntries: [DirectoryEntry] = []
    private let lock = NSLock()

    public init?(fileURL: URL) {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        guard let headerData = try? handle.read(upToCount: 127), headerData.count == 127 else {
            try? handle.close()
            return nil
        }

        let magic = String(data: headerData.subdata(in: 0..<7), encoding: .ascii)
        let version = headerData[7]
        guard magic == "PMTiles", version == 3 else {
            try? handle.close()
            return nil
        }

        func readU64(_ offset: Int) -> UInt64 {
            var value: UInt64 = 0
            _ = withUnsafeMutableBytes(of: &value) { dest in
                headerData.copyBytes(to: dest, from: offset..<(offset + 8))
            }
            return UInt64(littleEndian: value)
        }

        self.fileURL = fileURL
        self.fileHandle = handle
        self.header = Header(
            rootDirOffset: readU64(8),
            rootDirLength: readU64(16),
            leafDirsOffset: readU64(40),
            leafDirsLength: readU64(48),
            tileDataOffset: readU64(56),
            tileDataLength: readU64(64),
            internalCompression: headerData[97],
            tileCompression: headerData[98],
            tileType: headerData[99],
            minZoom: headerData[100],
            maxZoom: headerData[101]
        )

        if let rootRaw = readSlice(offset: header.rootDirOffset, length: Int(header.rootDirLength)) {
            let decoded = header.internalCompression == 2 ? (GzipHelper.gunzip(rootRaw) ?? rootRaw) : rootRaw
            self.rootEntries = Self.parseDirectory(decoded)
        }
    }

    deinit {
        try? fileHandle.close()
    }

    /// Đọc dữ liệu nhị phân của mảnh bản đồ (z, x, y) bằng chỉ mục đường cong Hilbert.
    public func tileData(z: Int, x: Int, y: Int) -> Data? {
        guard z >= Int(header.minZoom), z <= Int(header.maxZoom) else { return nil }
        let targetId = Self.zxyToTileId(z: z, x: x, y: y)

        lock.lock()
        defer { lock.unlock() }

        var entries = rootEntries
        for _ in 0..<4 {
            guard let match = Self.findEntry(in: entries, tileId: targetId) else { return nil }
            if match.runLength > 0 {
                let offset = header.tileDataOffset + match.offset
                guard let raw = readSlice(offset: offset, length: Int(match.length)) else { return nil }
                return header.tileCompression == 2 ? (GzipHelper.gunzip(raw) ?? raw) : raw
            } else {
                let leafOffset = header.leafDirsOffset + match.offset
                guard let leafRaw = readSlice(offset: leafOffset, length: Int(match.length)) else { return nil }
                let decoded = header.internalCompression == 2 ? (GzipHelper.gunzip(leafRaw) ?? leafRaw) : leafRaw
                entries = Self.parseDirectory(decoded)
            }
        }
        return nil
    }

    private func readSlice(offset: UInt64, length: Int) -> Data? {
        guard length > 0 else { return nil }
        do {
            try fileHandle.seek(toOffset: offset)
            return try fileHandle.read(upToCount: length)
        } catch {
            return nil
        }
    }

    // MARK: - Hilbert Curve (PMTiles v3 Spec)
    public static func zxyToTileId(z: Int, x: Int, y: Int) -> UInt64 {
        guard z > 0 else { return 0 }
        var acc: UInt64 = 0
        for level in 0..<z {
            acc += UInt64(1) << (2 * level)
        }
        let n = Int64(1) << z
        var rx: Int64 = 0
        var ry: Int64 = 0
        var d: Int64 = 0
        var tx = Int64(x)
        var ty = Int64(y)
        var s = n / 2
        while s > 0 {
            rx = (tx & s) > 0 ? 1 : 0
            ry = (ty & s) > 0 ? 1 : 0
            d += s * s * ((3 * rx) ^ ry)
            if ry == 0 {
                if rx == 1 {
                    tx = s - 1 - tx
                    ty = s - 1 - ty
                }
                let tmp = tx
                tx = ty
                ty = tmp
            }
            s /= 2
        }
        return acc + UInt64(d)
    }

    private static func findEntry(in entries: [DirectoryEntry], tileId: UInt64) -> DirectoryEntry? {
        var lo = 0
        var hi = entries.count - 1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            let entry = entries[mid]
            if tileId < entry.tileId {
                hi = mid - 1
            } else if entry.runLength > 0 && tileId < entry.tileId + UInt64(entry.runLength) {
                return entry
            } else if entry.runLength == 0 {
                let nextId = (mid + 1 < entries.count) ? entries[mid + 1].tileId : UInt64.max
                if tileId < nextId {
                    return entry
                }
                lo = mid + 1
            } else {
                lo = mid + 1
            }
        }
        return nil
    }

    private static func parseDirectory(_ data: Data) -> [DirectoryEntry] {
        var idx = 0
        func readVarint() -> UInt64 {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while idx < data.count {
                let byte = data[idx]
                idx += 1
                result |= UInt64(byte & 0x7F) << shift
                if (byte & 0x80) == 0 { break }
                shift += 7
            }
            return result
        }

        let count = Int(readVarint())
        guard count > 0, count < 500_000 else { return [] }

        var tileIds = [UInt64](repeating: 0, count: count)
        var lastId: UInt64 = 0
        for i in 0..<count {
            lastId += readVarint()
            tileIds[i] = lastId
        }

        var runLengths = [UInt32](repeating: 0, count: count)
        for i in 0..<count {
            runLengths[i] = UInt32(readVarint())
        }

        var lengths = [UInt32](repeating: 0, count: count)
        for i in 0..<count {
            lengths[i] = UInt32(readVarint())
        }

        var offsets = [UInt64](repeating: 0, count: count)
        for i in 0..<count {
            let v = readVarint()
            if v == 0 && i > 0 {
                offsets[i] = offsets[i - 1] + UInt64(lengths[i - 1])
            } else {
                offsets[i] = v - 1
            }
        }

        return (0..<count).map { i in
            DirectoryEntry(tileId: tileIds[i], offset: offsets[i], length: lengths[i], runLength: runLengths[i])
        }
    }
}

/// Giải nén Gzip (RFC 1952) bằng Apple Compression framework gốc (tương thích 100% watchOS & iOS, không cần thư viện ngoài).
public enum GzipHelper {
    public static func gunzip(_ data: Data) -> Data? {
        guard data.count > 18, data[0] == 0x1F, data[1] == 0x8B, data[2] == 0x08 else {
            return nil
        }

        let flags = data[3]
        var offset = 10

        // FEXTRA
        if (flags & 0x04) != 0 {
            guard offset + 2 <= data.count else { return nil }
            let extraLen = Int(data[offset]) | (Int(data[offset + 1]) << 8)
            offset += 2 + extraLen
        }
        // FNAME
        if (flags & 0x08) != 0 {
            while offset < data.count && data[offset] != 0 { offset += 1 }
            offset += 1
        }
        // FCOMMENT
        if (flags & 0x10) != 0 {
            while offset < data.count && data[offset] != 0 { offset += 1 }
            offset += 1
        }
        // FHCRC
        if (flags & 0x02) != 0 {
            offset += 2
        }

        let payloadEnd = data.count - 8
        guard offset < payloadEnd else { return nil }
        let deflatePayload = data.subdata(in: offset..<payloadEnd)

        var capacity = max(deflatePayload.count * 4, 4096)
        for _ in 0..<4 {
            let dest = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
            defer { dest.deallocate() }

            let decodedCount = deflatePayload.withUnsafeBytes { rawBuf -> Int in
                guard let srcPtr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compression_decode_buffer(
                    dest,
                    capacity,
                    srcPtr,
                    deflatePayload.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }

            if decodedCount > 0 && decodedCount < capacity {
                return Data(bytes: dest, count: decodedCount)
            }
            capacity *= 4
        }
        return nil
    }
}
