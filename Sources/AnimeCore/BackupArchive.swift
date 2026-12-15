import Foundation
import CZlib

public enum LibraryBackupError: LocalizedError, Equatable, Sendable {
    case unsupported
    case damaged(String)
    case encrypted
    case tooLarge
    case empty

    public var errorDescription: String? {
        switch self {
        case .unsupported: return "This file isn't a Tachimanga backup. Choose a .tachibk or .tmb file."
        case .damaged(let part): return "The backup looks damaged (\(part)). Export it again from Tachimanga and try once more."
        case .encrypted: return "This backup is password protected. Export it again from Tachimanga without a password."
        case .tooLarge: return "This backup is larger than AniNext can read."
        case .empty: return "This backup has no series in it."
        }
    }
}

// MARK: Inflate

/// zlib's inflate, fed in chunks so a large entry never needs a second copy in memory.
enum BackupInflate {
    /// `windowBits` is -15 for a zip entry's raw deflate data and 31 for gzip.
    static func run(_ input: Data, windowBits: Int32, limit: UInt64,
                    sink: (UnsafeRawBufferPointer) throws -> Void) throws {
        var stream = z_stream()
        guard inflateInit2_(&stream, windowBits, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw LibraryBackupError.damaged("compression")
        }
        defer { inflateEnd(&stream) }
        var written: UInt64 = 0
        var buffer = [UInt8](repeating: 0, count: 1 << 16)
        try input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.bindMemory(to: Bytef.self).baseAddress else { throw LibraryBackupError.damaged("compression") }
            var offset = 0
            var finished = false
            while !finished {
                if stream.avail_in == 0 && offset < raw.count {
                    let count = min(raw.count - offset, Int(Int32.max / 2))
                    stream.next_in = UnsafeMutablePointer(mutating: base + offset)
                    stream.avail_in = uInt(count)
                    offset += count
                }
                let (status, produced) = buffer.withUnsafeMutableBytes { block -> (Int32, Int) in
                    stream.next_out = block.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(block.count)
                    let code = inflate(&stream, Z_NO_FLUSH)
                    return (code, block.count - Int(stream.avail_out))
                }
                written += UInt64(produced)
                guard written <= limit else { throw LibraryBackupError.tooLarge }
                if produced > 0 { try buffer.withUnsafeBytes { try sink(UnsafeRawBufferPointer(rebasing: $0.prefix(produced))) } }
                switch status {
                case Z_STREAM_END: finished = true
                case Z_OK: if produced == 0 && stream.avail_in == 0 && offset >= raw.count { throw LibraryBackupError.damaged("truncated") }
                case Z_BUF_ERROR where offset < raw.count || produced > 0: continue
                default: throw LibraryBackupError.damaged("compression")
                }
            }
        }
    }

    static func gunzip(_ data: Data, limit: UInt64) throws -> Data {
        var output = Data()
        try run(data, windowBits: MAX_WBITS + 16, limit: limit) { output.append(contentsOf: $0) }
        return output
    }
}

struct BackupCRC {
    private(set) var value: UInt32 = 0
    mutating func update(_ bytes: UnsafeRawBufferPointer) {
        guard let base = bytes.bindMemory(to: Bytef.self).baseAddress, !bytes.isEmpty else { return }
        var offset = 0
        while offset < bytes.count {
            let count = min(bytes.count - offset, Int(UInt32.max >> 1))
            value = UInt32(truncatingIfNeeded: crc32(uLong(value), base + offset, uInt(count)))
            offset += count
        }
    }
}

// MARK: Zip

/// A zip's central directory, read without extracting anything. Handles the
/// zip64 size fields and data descriptors Tachimanga writes.
struct BackupZip {
    struct Entry: Equatable {
        let name: String
        let method: UInt16
        let flags: UInt16
        let crc: UInt32
        let compressedSize: UInt64
        let size: UInt64
        let localHeader: UInt64
    }

    let data: Data
    let entries: [Entry]

    init(_ data: Data) throws {
        self.data = data
        let reader = ByteReader(data)
        let count = data.count
        guard count >= 22 else { throw LibraryBackupError.unsupported }
        // The end record sits in the last 64 KiB plus its own 22 bytes.
        var end = -1
        var index = count - 22
        let floor = max(0, count - 22 - 65_535)
        while index >= floor {
            if try reader.u32(index) == 0x0605_4B50 { end = index; break }
            index -= 1
        }
        guard end >= 0 else { throw LibraryBackupError.unsupported }
        var total = UInt64(try reader.u16(end + 10))
        var directorySize = UInt64(try reader.u32(end + 12))
        var directory = UInt64(try reader.u32(end + 16))
        if (total == 0xFFFF || directorySize == 0xFFFF_FFFF || directory == 0xFFFF_FFFF), end >= 20,
           try reader.u32(end - 20) == 0x0706_4B50 {
            let record = Int(clamping: try reader.u64(end - 12))
            guard try reader.u32(record) == 0x0606_4B50 else { throw LibraryBackupError.damaged("zip64 directory") }
            total = try reader.u64(record + 32)
            directorySize = try reader.u64(record + 40)
            directory = try reader.u64(record + 48)
        }
        guard total <= 100_000, directory + directorySize <= UInt64(count) else { throw LibraryBackupError.damaged("directory") }
        var entries: [Entry] = []
        var cursor = Int(directory)
        for _ in 0..<total {
            guard try reader.u32(cursor) == 0x0201_4B50 else { throw LibraryBackupError.damaged("directory") }
            let flags = try reader.u16(cursor + 8)
            let method = try reader.u16(cursor + 10)
            let crc = try reader.u32(cursor + 16)
            var compressed = UInt64(try reader.u32(cursor + 20))
            var size = UInt64(try reader.u32(cursor + 24))
            let nameLength = Int(try reader.u16(cursor + 28))
            let extraLength = Int(try reader.u16(cursor + 30))
            let commentLength = Int(try reader.u16(cursor + 32))
            var local = UInt64(try reader.u32(cursor + 42))
            let nameData = try reader.slice(cursor + 46, nameLength)
            let name = String(data: nameData, encoding: .utf8) ?? String(decoding: nameData, as: UTF8.self)
            // Zip64 extra: only the fields whose 32-bit slot is 0xFFFFFFFF, in this order.
            var extra = cursor + 46 + nameLength
            let extraEnd = extra + extraLength
            while extra + 4 <= extraEnd {
                let id = try reader.u16(extra), length = Int(try reader.u16(extra + 2))
                if id == 1 {
                    var field = extra + 4
                    if size == 0xFFFF_FFFF, field + 8 <= extra + 4 + length { size = try reader.u64(field); field += 8 }
                    if compressed == 0xFFFF_FFFF, field + 8 <= extra + 4 + length { compressed = try reader.u64(field); field += 8 }
                    if local == 0xFFFF_FFFF, field + 8 <= extra + 4 + length { local = try reader.u64(field) }
                }
                extra += 4 + length
            }
            entries.append(Entry(name: name, method: method, flags: flags, crc: crc, compressedSize: compressed, size: size, localHeader: local))
            cursor = extraEnd + commentLength
        }
        self.entries = entries
    }

    func entry(_ name: String) -> Entry? {
        entries.first { $0.name == name } ?? entries.first { ($0.name as NSString).lastPathComponent == name }
    }

    /// Writes the entry's bytes to `sink` in chunks and checks its CRC.
    func extract(_ entry: Entry, limit: UInt64, sink: (UnsafeRawBufferPointer) throws -> Void) throws {
        guard entry.flags & 1 == 0 else { throw LibraryBackupError.encrypted }
        guard entry.size <= limit else { throw LibraryBackupError.tooLarge }
        let reader = ByteReader(data)
        let header = Int(clamping: entry.localHeader)
        guard try reader.u32(header) == 0x0403_4B50 else { throw LibraryBackupError.damaged(entry.name) }
        let start = header + 30 + Int(try reader.u16(header + 26)) + Int(try reader.u16(header + 28))
        let body = try reader.slice(start, Int(clamping: entry.compressedSize))
        var crc = BackupCRC()
        var written: UInt64 = 0
        try withoutActuallyEscaping(sink) { sink in
            let check: (UnsafeRawBufferPointer) throws -> Void = { bytes in
                crc.update(bytes); written += UInt64(bytes.count); try sink(bytes)
            }
            switch entry.method {
            case 0:
                try body.withUnsafeBytes { try check($0) }
            case 8:
                try BackupInflate.run(body, windowBits: -15, limit: limit, sink: check)
            default:
                throw LibraryBackupError.damaged("\(entry.name) uses an unknown compression")
            }
        }
        guard written == entry.size, crc.value == entry.crc else { throw LibraryBackupError.damaged(entry.name) }
    }

    func data(_ entry: Entry, limit: UInt64) throws -> Data {
        var output = Data()
        output.reserveCapacity(Int(clamping: min(entry.size, limit)))
        try extract(entry, limit: limit) { output.append(contentsOf: $0) }
        return output
    }

    /// Streams the entry to a new file that only this process can read.
    func write(_ entry: Entry, to url: URL, limit: UInt64) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil,
                                             attributes: [.posixPermissions: 0o600]) else { throw LibraryBackupError.damaged("temporary file") }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try extract(entry, limit: limit) { bytes in try handle.write(contentsOf: Data(bytes)) }
    }
}

private struct ByteReader {
    let data: Data
    init(_ data: Data) { self.data = data }
    private func bytes(_ offset: Int, _ count: Int) throws -> Data.SubSequence {
        guard offset >= 0, count >= 0, offset <= data.count - count else { throw LibraryBackupError.damaged("zip") }
        let start = data.startIndex + offset
        return data[start..<(start + count)]
    }
    func u16(_ offset: Int) throws -> UInt16 {
        let b = try bytes(offset, 2); let s = b.startIndex
        return UInt16(b[s]) | UInt16(b[s + 1]) << 8
    }
    func u32(_ offset: Int) throws -> UInt32 {
        let b = try bytes(offset, 4); let s = b.startIndex
        return (0..<4).reduce(UInt32(0)) { $0 | UInt32(b[s + $1]) << (8 * UInt32($1)) }
    }
    func u64(_ offset: Int) throws -> UInt64 {
        let b = try bytes(offset, 8); let s = b.startIndex
        return (0..<8).reduce(UInt64(0)) { $0 | UInt64(b[s + $1]) << (8 * UInt64($1)) }
    }
    func slice(_ offset: Int, _ count: Int) throws -> Data { Data(try bytes(offset, count)) }
}

// MARK: Protobuf

/// The handful of protobuf wire types a Mihon/Tachimanga backup uses. Field
/// numbers stay integers; unknown fields are skipped.
struct BackupProto {
    enum Value {
        case varint(UInt64)
        case fixed32(UInt32)
        case fixed64(UInt64)
        case bytes(Data)
    }
    private(set) var fields: [Int: [Value]] = [:]

    init(_ data: Data) throws {
        var parsed: [Int: [Value]] = [:]
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            var offset = 0
            func varint() throws -> UInt64 {
                var result: UInt64 = 0
                for index in 0..<10 {
                    guard offset < bytes.count else { throw LibraryBackupError.damaged("protobuf") }
                    let byte = bytes[offset]; offset += 1
                    result |= UInt64(byte & 0x7F) << (7 * UInt64(index))
                    if byte & 0x80 == 0 { return result }
                }
                throw LibraryBackupError.damaged("protobuf")
            }
            func take(_ count: Int) throws -> Data {
                guard count >= 0, count <= bytes.count - offset else { throw LibraryBackupError.damaged("protobuf") }
                defer { offset += count }
                return Data(UnsafeRawBufferPointer(rebasing: raw[offset..<(offset + count)]))
            }
            while offset < bytes.count {
                let key = try varint()
                let field = Int(truncatingIfNeeded: key >> 3)
                guard field > 0 else { throw LibraryBackupError.damaged("protobuf") }
                switch key & 7 {
                case 0: parsed[field, default: []].append(.varint(try varint()))
                case 1:
                    let data = try take(8)
                    parsed[field, default: []].append(.fixed64(data.enumerated().reduce(UInt64(0)) { $0 | UInt64($1.element) << (8 * UInt64($1.offset)) }))
                case 2:
                    let length = try varint()
                    guard length <= UInt64(Int.max) else { throw LibraryBackupError.damaged("protobuf") }
                    parsed[field, default: []].append(.bytes(try take(Int(length))))
                case 5:
                    let data = try take(4)
                    parsed[field, default: []].append(.fixed32(data.enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) }))
                default: throw LibraryBackupError.damaged("protobuf")
                }
            }
        }
        fields = parsed
    }

    func int64(_ field: Int) -> Int64? {
        guard case .varint(let value)? = fields[field]?.last else { return nil }
        return Int64(bitPattern: value)
    }
    func int(_ field: Int) -> Int? { int64(field).map { Int(truncatingIfNeeded: $0) } }
    func bool(_ field: Int) -> Bool? { int64(field).map { $0 != 0 } }
    func float(_ field: Int) -> Float? {
        switch fields[field]?.last {
        case .fixed32(let bits)?: return Float(bitPattern: bits)
        case .fixed64(let bits)?: return Float(Double(bitPattern: bits))
        default: return nil
        }
    }
    func string(_ field: Int) -> String? {
        guard case .bytes(let data)? = fields[field]?.last else { return nil }
        return String(data: data, encoding: .utf8)
    }
    func strings(_ field: Int) -> [String] {
        (fields[field] ?? []).compactMap { value in
            if case .bytes(let data) = value { return String(data: data, encoding: .utf8) }
            return nil
        }
    }
    func messages(_ field: Int) throws -> [BackupProto] {
        try (fields[field] ?? []).compactMap { value in
            if case .bytes(let data) = value { return try BackupProto(data) }
            return nil
        }
    }
    /// Repeated integers, written either one per field or packed.
    func int64s(_ field: Int) -> [Int64] {
        (fields[field] ?? []).flatMap { value -> [Int64] in
            switch value {
            case .varint(let number): return [Int64(bitPattern: number)]
            case .bytes(let data):
                var result: [Int64] = [], current: UInt64 = 0, shift: UInt64 = 0
                for byte in data {
                    guard shift < 64 else { return result }
                    current |= UInt64(byte & 0x7F) << shift
                    if byte & 0x80 == 0 { result.append(Int64(bitPattern: current)); current = 0; shift = 0 } else { shift += 7 }
                }
                return result
            default: return []
            }
        }
    }
}
