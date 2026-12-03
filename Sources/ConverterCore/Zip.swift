import Foundation
import Compression

/// The little zip support a .vfp needs: read stored or deflated entries, write stored ones
/// (VOX Factory projects are uncompressed zips, and svp2vfp.py writes them with ZIP_STORED).
public struct ZipReader {
    public struct Entry { public let name: String; let method: UInt16; let compressedSize: Int; let size: Int; let localOffset: Int }
    let data: Data
    public let entries: [Entry]

    public init(path: String) throws {
        data = try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
        entries = try ZipReader.centralDirectory(data)
    }
    public var names: [String] { entries.map(\.name) }

    static func u16(_ d: Data, _ o: Int) -> Int { Int(d[d.startIndex + o]) | Int(d[d.startIndex + o + 1]) << 8 }
    static func u32(_ d: Data, _ o: Int) -> Int { u16(d, o) | u16(d, o + 2) << 16 }

    static func centralDirectory(_ d: Data) throws -> [Entry] {
        let bad = ConverterError("zip 파일이 아닙니다 (not a zip file)")
        guard d.count >= 22 else { throw bad }
        var eocd = -1
        var i = d.count - 22
        let stop = max(0, d.count - 22 - 65535)
        while i >= stop {
            if u32(d, i) == 0x06054B50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw bad }
        let count = u16(d, eocd + 10)
        var p = u32(d, eocd + 16)
        var out: [Entry] = []
        for _ in 0..<count {
            guard p + 46 <= d.count, u32(d, p) == 0x02014B50 else { throw bad }
            let flags = u16(d, p + 8), method = UInt16(u16(d, p + 10))
            let csize = u32(d, p + 20), size = u32(d, p + 24)
            let nlen = u16(d, p + 28), elen = u16(d, p + 30), clen = u16(d, p + 32)
            let local = u32(d, p + 42)
            let raw = d.subdata(in: d.startIndex + p + 46 ..< d.startIndex + p + 46 + nlen)
            let name = (flags & 0x800) != 0 ? String(decoding: raw, as: UTF8.self)
                                             : (String(data: raw, encoding: .utf8) ?? String(decoding: raw, as: UTF8.self))
            out.append(Entry(name: name, method: method, compressedSize: csize, size: size, localOffset: local))
            p += 46 + nlen + elen + clen
        }
        return out
    }

    public func read(_ name: String) throws -> Data {
        guard let e = entries.first(where: { $0.name == name }) else { throw ConverterError("zip 안에 \(name)이(가) 없습니다") }
        let d = data
        let lo = e.localOffset
        guard ZipReader.u32(d, lo) == 0x04034B50 else { throw ConverterError("zip 항목이 손상되었습니다: \(name)") }
        let start = lo + 30 + ZipReader.u16(d, lo + 26) + ZipReader.u16(d, lo + 28)
        let body = d.subdata(in: d.startIndex + start ..< d.startIndex + start + e.compressedSize)
        switch e.method {
        case 0: return body
        case 8:
            if e.size == 0 { return Data() }
            var out = Data(count: e.size)
            let n = out.withUnsafeMutableBytes { dst in
                body.withUnsafeBytes { src in
                    compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, e.size,
                                              src.bindMemory(to: UInt8.self).baseAddress!, body.count, nil, COMPRESSION_ZLIB)
                }
            }
            guard n == e.size else { throw ConverterError("zip 항목의 압축을 풀 수 없습니다: \(name)") }
            return out
        default:
            throw ConverterError("지원하지 않는 zip 압축 방식(\(e.method))입니다: \(name)")
        }
    }
}

public struct ZipWriter {
    private var out = Data()
    private var central = Data()
    private var count = 0

    public init() {}

    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
            for byte in b {
                c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8)
            }
        }
        return c ^ 0xFFFF_FFFF
    }
    static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }
    static func dosTime(_ date: Date?) -> (UInt16, UInt16) {
        guard let date else { return (0, (0 << 9) | (1 << 5) | 1) }      // 1980-01-01 00:00, Python's ZipInfo default
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let t = UInt16(c.hour! << 11 | c.minute! << 5 | c.second! / 2)
        let d = UInt16((max(c.year!, 1980) - 1980) << 9 | c.month! << 5 | c.day!)
        return (t, d)
    }

    /// add a stored entry; a name ending in "/" is a directory
    public mutating func add(_ name: String, _ data: Data = Data(), date: Date? = Date(), mode: UInt32 = 0o600) {
        let isDir = name.hasSuffix("/")
        let nameBytes = Data(name.utf8)
        let flags: UInt16 = name.utf8.contains(where: { $0 >= 0x80 }) ? 0x800 : 0
        let crc = isDir ? 0 : ZipWriter.crc32(data)
        let (t, d) = ZipWriter.dosTime(date)
        let attr: UInt32 = isDir ? ((0o40775 << 16) | 0x10) : ((0o100000 | mode) << 16)
        let offset = UInt32(out.count)

        var local = Data()
        local.le32(0x04034B50); local.le16(20); local.le16(flags); local.le16(0)
        local.le16(t); local.le16(d); local.le32(crc)
        local.le32(UInt32(data.count)); local.le32(UInt32(data.count))
        local.le16(UInt16(nameBytes.count)); local.le16(0)
        out += local; out += nameBytes; out += data

        var c = Data()
        c.le32(0x02014B50); c.le16(0x0314); c.le16(20); c.le16(flags); c.le16(0)
        c.le16(t); c.le16(d); c.le32(crc)
        c.le32(UInt32(data.count)); c.le32(UInt32(data.count))
        c.le16(UInt16(nameBytes.count)); c.le16(0); c.le16(0); c.le16(0); c.le16(0)
        c.le32(attr); c.le32(offset)
        central += c; central += nameBytes
        count += 1
    }

    public func finish() -> Data {
        var d = out
        let cdOffset = UInt32(d.count)
        d += central
        var e = Data()
        e.le32(0x06054B50); e.le16(0); e.le16(0)
        e.le16(UInt16(count)); e.le16(UInt16(count))
        e.le32(UInt32(central.count)); e.le32(cdOffset); e.le16(0)
        d += e
        return d
    }
}

extension Data {
    mutating func le16(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func le32(_ v: UInt32) { le16(UInt16(v & 0xFFFF)); le16(UInt16(v >> 16)) }
}

/// an error with a message for the user
public struct ConverterError: LocalizedError, CustomStringConvertible {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
    public var description: String { message }
}
