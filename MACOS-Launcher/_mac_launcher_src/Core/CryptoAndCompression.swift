import Foundation
import CryptoKit
import Compression

// MARK: - SHA-256, raw DEFLATE i gunzip

private let hexLookup: [UInt8] = Array("0123456789abcdef".utf8)

private func digestToHex(_ digest: SHA256.Digest) -> String {
    var out = [UInt8]()
    out.reserveCapacity(64)
    for byte in digest {
        out.append(hexLookup[Int(byte >> 4)])
        out.append(hexLookup[Int(byte & 0x0F)])
    }
    return String(decoding: out, as: UTF8.self)
}

func sha256Data(_ data: Data) -> String {
    digestToHex(SHA256.hash(data: data))
}

func sha256File(at url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while true {
        let chunk = try autoreleasepool { try handle.read(upToCount: Tuning.shaChunkSize) }
        guard let data = chunk, !data.isEmpty else { break }
        hasher.update(data: data)
    }
    return digestToHex(hasher.finalize())
}

func inflateRawDeflate(_ compressed: Data, expectedSize: Int) -> Data? {
    guard expectedSize >= 0, expectedSize <= Int(Int32.max) - 64 else { return nil }
    if expectedSize == 0 { return Data() }
    let dstCap = expectedSize + 64
    var dst = Data(count: dstCap)
    let decodedCount: Int = compressed.withUnsafeBytes { srcBuf in
        guard let srcPtr = srcBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
        return dst.withUnsafeMutableBytes { dstBuf in
            guard let dstPtr = dstBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(
                dstPtr, dstCap,
                srcPtr, compressed.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
    }
    guard decodedCount == expectedSize else { return nil }
    dst.count = decodedCount
    return dst
}

func gunzipInMemory(_ gz: Data) throws -> Data {
    let makeErr: (String) -> NSError = { msg in
        NSError(domain: "GZIP", code: -1, userInfo: [NSLocalizedDescriptionKey: msg])
    }
    guard gz.count >= 18 else {
        throw makeErr("Za krotkie dane GZIP")
    }
    guard gz.count <= Tuning.maxGunzipSize else {
        throw makeErr("Przekroczony limit rozmiaru danych GZIP")
    }

    let payloadRange: Range<Int> = try gz.withUnsafeBytes { rawBuf in
        let bytes = rawBuf.bindMemory(to: UInt8.self)
        guard bytes[0] == 0x1F, bytes[1] == 0x8B else {
            throw makeErr("Nieprawidlowy naglowek GZIP (magic)")
        }
        guard bytes[2] == 8 else {
            throw makeErr("Nieobslugiwana metoda kompresji GZIP")
        }
        let flg = bytes[3]
        let endOfPayload = bytes.count - 8
        var idx = 10

        if (flg & 0x04) != 0 {
            guard idx + 2 <= endOfPayload else { throw makeErr("Uszkodzony naglowek GZIP (FEXTRA)") }
            let xlen = Int(bytes[idx]) | (Int(bytes[idx + 1]) << 8)
            idx += 2 + xlen
            guard idx <= endOfPayload else { throw makeErr("Uszkodzony naglowek GZIP (FEXTRA len)") }
        }
        if (flg & 0x08) != 0 {
            while idx < endOfPayload && bytes[idx] != 0 { idx += 1 }
            guard idx < endOfPayload else { throw makeErr("Uszkodzony naglowek GZIP (FNAME)") }
            idx += 1
        }
        if (flg & 0x10) != 0 {
            while idx < endOfPayload && bytes[idx] != 0 { idx += 1 }
            guard idx < endOfPayload else { throw makeErr("Uszkodzony naglowek GZIP (FCOMMENT)") }
            idx += 1
        }
        if (flg & 0x02) != 0 {
            idx += 2
            guard idx <= endOfPayload else { throw makeErr("Uszkodzony naglowek GZIP (FHCRC)") }
        }
        guard idx <= endOfPayload else {
            throw makeErr("Uszkodzony strumien GZIP")
        }
        return idx..<endOfPayload
    }

    let deflatePayload = gz.subdata(in: payloadRange)
    do {
        let out = try (deflatePayload as NSData).decompressed(using: .zlib) as Data
        guard out.count <= Tuning.maxGunzipSize else {
            throw makeErr("Rozpakowany manifest przekracza limit \(Tuning.maxGunzipSize) B")
        }
        return out
    } catch let err as NSError where err.domain == "GZIP" {
        throw err
    } catch {
        throw makeErr("Blad dekompresji .files.gz: \(error.localizedDescription)")
    }
}
