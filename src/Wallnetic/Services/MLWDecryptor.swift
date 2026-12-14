import Foundation
import Compression
import CryptoKit

/// Decrypts .mlw files from mylivewallpapers.com to standard MP4 video.
///
/// MLW format: AES-128-GCM encrypted MP4 container
/// Structure: [Magic Tag] [Version] [Metadata Block] [Encrypted Video Block]
enum MLWDecryptor {

    // MARK: - Keys (from MLWapp v0.1.3)

    private static let keyVideo = SymmetricKey(data: Data([
        0xd2, 0x7e, 0x15, 0x46, 0x28, 0xae, 0x2b, 0xa6,
        0xab, 0x4b, 0x97, 0x75, 0x16, 0x5f, 0xf7, 0x37
    ]))

    private static let keyDepth = SymmetricKey(data: Data([
        0xae, 0x2b, 0xd2, 0x4b, 0x97, 0xab, 0x75, 0x16,
        0x28, 0x37, 0xa6, 0x7e, 0x15, 0x46, 0xf7, 0x5f
    ]))

    private static let magicVideo = Data("MLW.VIDEO".utf8)
    private static let magicDepth = Data("MLW.DEPTH".utf8)

    enum MLWError: LocalizedError {
        case invalidMagic
        case unsupportedVersion(UInt32)
        case invalidBlockID(UInt32)
        case decryptionFailed
        case fileTooSmall
        case invalidBlockSize

        var errorDescription: String? {
            switch self {
            case .invalidMagic: return String(localized: "Not a valid MLW file")
            case .unsupportedVersion(let v): return String(localized: "Unsupported MLW version: \(v)")
            case .invalidBlockID(let id):
                let hex = String(format: "0x%08X", id)
                return String(localized: "Unexpected block ID: \(hex)")
            case .decryptionFailed: return String(localized: "AES-GCM decryption failed")
            case .fileTooSmall: return String(localized: "MLW file is too small")
            case .invalidBlockSize: return String(localized: "MLW block extends beyond the file or has an invalid size")
            }
        }
    }

    // MARK: - Public API

    /// Decrypt an MLW file to MP4 data
    static func decrypt(data: Data) throws -> Data {
        // Data slices may have a nonzero startIndex; parsing uses zero offsets.
        let data = Data(data)
        guard data.count > 80 else { throw MLWError.fileTooSmall }

        var pos = 0

        // 1. Read magic tag (null-terminated)
        guard let nullIdx = data[pos...].firstIndex(of: 0) else { throw MLWError.invalidMagic }
        let magic = data[pos..<nullIdx]
        pos = nullIdx + 1

        let key: SymmetricKey
        if magic == magicVideo {
            key = keyVideo
        } else if magic == magicDepth {
            key = keyDepth
        } else {
            throw MLWError.invalidMagic
        }

        // 2. Read version (4 bytes, big-endian)
        let version = data.uint32BE(at: pos)
        pos += 4
        guard version <= 1 else { throw MLWError.unsupportedVersion(version) }

        // 3. Skip metadata block (block ID 0x01010101)
        let metaBlockID = data.uint32BE(at: pos)
        pos += 4
        guard metaBlockID == 0x01010101 else { throw MLWError.invalidBlockID(metaBlockID) }

        let metaBlockSize = data.uint64BE(at: pos)
        pos += 8
        guard metaBlockSize <= UInt64(data.count - pos) else { throw MLWError.invalidBlockSize }
        pos += Int(metaBlockSize)
        guard data.count - pos >= 12 else { throw MLWError.invalidBlockSize }

        // 4. Read encrypted data block (block ID 0x02020202)
        let dataBlockID = data.uint32BE(at: pos)
        pos += 4
        guard dataBlockID == 0x02020202 else { throw MLWError.invalidBlockID(dataBlockID) }

        let rawDataBlockSize = data.uint64BE(at: pos)
        pos += 8
        guard rawDataBlockSize >= 32,
              rawDataBlockSize <= UInt64(data.count - pos) else { throw MLWError.invalidBlockSize }
        let dataBlockSize = Int(rawDataBlockSize)

        // Block data: [16-byte IV] [encrypted payload] [16-byte GCM tag]
        let ivData = data[pos..<pos + 12]          // Only first 12 bytes used as GCM nonce
        pos += 16                                    // Skip full 16-byte IV field

        let ciphertextEnd = pos + dataBlockSize - 32 // 16 IV + 16 tag = 32
        let ciphertext = data[pos..<ciphertextEnd]
        let tag = data[ciphertextEnd..<ciphertextEnd + 16]

        // 5. Decrypt with AES-128-GCM
        do {
            let nonce = try AES.GCM.Nonce(data: ivData)
            let sealedBox = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
            let decrypted = try AES.GCM.open(sealedBox, using: key)
            return decrypted
        } catch {
            Log.mlw.error("Decryption error: \(error.localizedDescription, privacy: .public)")
            throw MLWError.decryptionFailed
        }
    }

    /// Check if a URL points to a potential MLW zip download (from mylivewallpapers.com)
    static func isMLWSource(url: URL) -> Bool {
        let host = url.host?.lowercased() ?? ""
        return host.contains("mylivewallpapers.com")
    }
}

// MARK: - Minimal ZIP Reader

/// Reads ZIP local file headers to extract files without external dependencies.
enum ZIPReader {

    private static let localFileHeaderSig: UInt32 = 0x04034b50
    // This reader extracts into memory. Never allocate an untrusted header's
    // declared size without a limit (the ZIP field can request nearly 4 GiB).
    static let maximumExtractedSize = 512 * 1024 * 1024

    private static let centralFileHeaderSig: UInt32 = 0x02014b50
    private static let endOfCentralDirectorySig: UInt32 = 0x06054b50

    /// A file in an archive. Its name is data from the archive: compare it,
    /// never use it as a path.
    struct Entry: Equatable {
        let name: String
        let method: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        /// Where the entry's local file header starts.
        let headerOffset: Int
    }

    /// The files of an archive, in its order. Read from the central
    /// directory, which always holds the sizes; an archive written as a
    /// stream leaves them out of its local headers. Data without a central
    /// directory is read header by header.
    static func entries(in data: Data) -> [Entry] {
        let data = Data(data)
        // Bytes that only look like an end record give no entries.
        if let entries = centralDirectoryEntries(in: data), !entries.isEmpty { return entries }
        return localHeaderEntries(in: data)
    }

    /// The contents of one entry; nil when it is empty, larger than
    /// `maximumExtractedSize`, damaged or packed in an unsupported way.
    static func extract(_ entry: Entry, from data: Data) -> Data? {
        let data = Data(data)
        let offset = entry.headerOffset
        guard offset >= 0, offset + 30 <= data.count, data.uint32LE(at: offset) == localFileHeaderSig else { return nil }
        // The name and extra field of the local header can differ in length
        // from those of the central directory.
        let dataStart = offset + 30 + Int(data.uint16LE(at: offset + 26)) + Int(data.uint16LE(at: offset + 28))
        guard entry.uncompressedSize > 0, entry.uncompressedSize <= maximumExtractedSize,
              entry.compressedSize > 0, entry.compressedSize <= maximumExtractedSize,
              dataStart + entry.compressedSize <= data.count else { return nil }
        let fileData = data[dataStart..<dataStart + entry.compressedSize]
        switch entry.method {
        case 0:
            // Stored (no compression)
            return entry.compressedSize == entry.uncompressedSize ? Data(fileData) : nil
        case 8:
            // Deflate — use zlib to decompress
            return inflate(Data(fileData), expectedSize: entry.uncompressedSize)
        default:
            return nil
        }
    }

    /// Extract the first file whose name ends with the given suffix
    static func extractFirst(matching suffix: String, from data: Data) -> Data? {
        let data = Data(data)
        let suffix = suffix.lowercased()
        guard let entry = entries(in: data).first(where: { $0.name.lowercased().hasSuffix(suffix) }) else { return nil }
        return extract(entry, from: data)
    }

    private static func centralDirectoryEntries(in data: Data) -> [Entry]? {
        // The end record is 22 bytes plus a comment of at most 65,535.
        guard data.count >= 22 else { return nil }
        let lowest = max(0, data.count - 22 - 65_535)
        var end = data.count - 22
        while end >= lowest, data.uint32LE(at: end) != endOfCentralDirectorySig { end -= 1 }
        guard end >= lowest else { return nil }

        let count = Int(data.uint16LE(at: end + 10))
        var offset = Int(data.uint32LE(at: end + 16))
        var entries: [Entry] = []
        for _ in 0..<count {
            guard offset + 46 <= data.count, data.uint32LE(at: offset) == centralFileHeaderSig else { return nil }
            let nameLength = Int(data.uint16LE(at: offset + 28))
            let nameEnd = offset + 46 + nameLength
            guard nameEnd <= data.count else { return nil }
            entries.append(Entry(name: String(data: data[offset + 46..<nameEnd], encoding: .utf8) ?? "",
                                 method: data.uint16LE(at: offset + 10),
                                 compressedSize: Int(data.uint32LE(at: offset + 20)),
                                 uncompressedSize: Int(data.uint32LE(at: offset + 24)),
                                 headerOffset: Int(data.uint32LE(at: offset + 42))))
            offset = nameEnd + Int(data.uint16LE(at: offset + 30)) + Int(data.uint16LE(at: offset + 32))
        }
        return entries
    }

    private static func localHeaderEntries(in data: Data) -> [Entry] {
        var entries: [Entry] = []
        var offset = 0

        while offset + 30 <= data.count {
            let sig = data.uint32LE(at: offset)
            guard sig == localFileHeaderSig else { break }

            let flags = data.uint16LE(at: offset + 6)
            let compressedSize = Int(data.uint32LE(at: offset + 18))
            let nameLength = Int(data.uint16LE(at: offset + 26))
            let extraLength = Int(data.uint16LE(at: offset + 28))

            let nameStart = offset + 30
            let nameEnd = nameStart + nameLength
            guard nameEnd <= data.count else { break }

            let dataStart = nameEnd + extraLength
            guard dataStart + compressedSize <= data.count else { break }

            entries.append(Entry(name: String(data: data[nameStart..<nameEnd], encoding: .utf8) ?? "",
                                 method: data.uint16LE(at: offset + 8),
                                 compressedSize: compressedSize,
                                 uncompressedSize: Int(data.uint32LE(at: offset + 22)),
                                 headerOffset: offset))
            offset = dataStart + compressedSize

            // Skip optional data descriptor (if bit 3 of general purpose flag is set)
            if flags & 0x0008 != 0 {
                // Data descriptor: may have optional signature + crc32 + sizes
                if offset + 4 <= data.count && data.uint32LE(at: offset) == 0x08074b50 {
                    offset += 16 // sig + crc32 + compressed + uncompressed (4 bytes each)
                } else {
                    offset += 12 // crc32 + compressed + uncompressed
                }
            }
        }
        return entries
    }

    /// Inflate (decompress) deflate-compressed data using raw deflate (no zlib header)
    private static func inflate(_ data: Data, expectedSize: Int) -> Data? {
        guard !data.isEmpty, expectedSize > 0, expectedSize <= maximumExtractedSize else { return nil }
        // Use NSData's built-in decompression isn't available, use compression framework
        var decompressed = Data(count: expectedSize)
        let result = decompressed.withUnsafeMutableBytes { destPtr in
            data.withUnsafeBytes { srcPtr in
                compression_decode_buffer(
                    destPtr.bindMemory(to: UInt8.self).baseAddress!,
                    expectedSize,
                    srcPtr.bindMemory(to: UInt8.self).baseAddress!,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard result == expectedSize else { return nil }
        decompressed.count = result
        return decompressed
    }
}

// MARK: - Data Helpers (alignment-safe, byte-by-byte)

private extension Data {
    func uint16LE(at i: Int) -> UInt16 {
        UInt16(self[i]) | UInt16(self[i+1]) << 8
    }

    func uint32LE(at i: Int) -> UInt32 {
        UInt32(self[i]) | UInt32(self[i+1]) << 8 | UInt32(self[i+2]) << 16 | UInt32(self[i+3]) << 24
    }

    func uint32BE(at i: Int) -> UInt32 {
        UInt32(self[i]) << 24 | UInt32(self[i+1]) << 16 | UInt32(self[i+2]) << 8 | UInt32(self[i+3])
    }

    func uint64BE(at i: Int) -> UInt64 {
        let hi: UInt64 = UInt64(self[i]) << 56 | UInt64(self[i+1]) << 48 | UInt64(self[i+2]) << 40 | UInt64(self[i+3]) << 32
        let lo: UInt64 = UInt64(self[i+4]) << 24 | UInt64(self[i+5]) << 16 | UInt64(self[i+6]) << 8 | UInt64(self[i+7])
        return hi | lo
    }
}
