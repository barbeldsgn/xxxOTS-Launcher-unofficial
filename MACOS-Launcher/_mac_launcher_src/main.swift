import SwiftUI
import AppKit
import Foundation
import Combine
import CryptoKit
import Compression
import Darwin

// MARK: - Strojenie i stale

private enum Tuning {
    static let userAgent = "XXXOTS-Mac-Launcher/3.0"
    static let emptySHA256 = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    static let maxLogLines = 250
    static let minRefreshDelay: TimeInterval = 0.55
    static let completedBannerDuration: TimeInterval = 1.4
    static let batchMaxGapBytes: Int64 = 65_536
    static let batchMaxSizeBytes: Int64 = 8_388_608
    static let maxConcurrentDownloads = 6
    static let maxManifestFileSize: Int64 = 4_294_967_296
    static let maxGunzipSize = 268_435_456
    static let maxRelativePathLength = 1024
    static let httpRequestTimeout: TimeInterval = 45
    static let httpResourceTimeout: TimeInterval = 900
    static let resolveTimeout: TimeInterval = 20
    static let defaultShellTimeout: TimeInterval = 120
    static let ninjaShellTimeout: TimeInterval = 1800
    static let dittoShellTimeout: TimeInterval = 600
    static let codesignVerifyTimeout: TimeInterval = 60
    static let runningFallbackInterval: TimeInterval = 15.0
    static let runningFallbackTolerance: TimeInterval = 3.0
    static let runningDebounceDelay: TimeInterval = 0.2
    static let updateLogTailBytes: UInt64 = 65_536
    static let shaChunkSize = 1024 * 1024
    static let streamDecodeBufferSize = 262_144
    static let progressThrottleInterval: TimeInterval = 0.1
    static let retryBackoffs: [TimeInterval] = [0.6, 1.8]
    static let launchActivateDelay: TimeInterval = 0.45
}

// MARK: - Modele JSON i logow

struct LauncherConfigJSON: Decodable {
    let otclient: OTClientConfigJSON
}

struct OTClientConfigJSON: Decodable {
    let version: String
    let url: String
    let sha256: String
    let filesUrl: String?
    let filesSha256: String?
    let executable: String?
    let folder: String?
    let sizeMb: Int?
}

struct FileManifestJSON: Decodable {
    let emptyDirs: [String]?
    let files: [RemoteFileEntry]
}

struct RemoteFileEntry: Decodable {
    let p: String
    let s: Int
    let h: String
    let o: Int64
    let c: Int
    let m: Int
}

struct VersionStateJSON: Codable {
    var version: String
    var updatedAt: String?
}

struct AppPatchOptions: Codable, Equatable {
    var fixMouseScaling: Bool = true
    var customMcForceExit: Bool = true
    var swapCtrlCmd: Bool = true
    var keepCmdTextShortcuts: Bool = true
    var blockCtrlArrows: Bool = true
    var autoCloseOnPlay: Bool = false
    var reactivateOnClientsClosed: Bool = true
    var relaunchOnClientsClosed: Bool = false
    var enableAnimations: Bool = true
    var defaultServerId: String = "long"

    enum CodingKeys: String, CodingKey {
        case fixMouseScaling, customMcForceExit, swapCtrlCmd, keepCmdTextShortcuts, blockCtrlArrows, autoCloseOnPlay, reactivateOnClientsClosed, relaunchOnClientsClosed, enableAnimations, defaultServerId
    }

    init(
        fixMouseScaling: Bool = true,
        customMcForceExit: Bool = true,
        swapCtrlCmd: Bool = true,
        keepCmdTextShortcuts: Bool = true,
        blockCtrlArrows: Bool = true,
        autoCloseOnPlay: Bool = false,
        reactivateOnClientsClosed: Bool = true,
        relaunchOnClientsClosed: Bool = false,
        enableAnimations: Bool = true,
        defaultServerId: String = "long"
    ) {
        self.fixMouseScaling = fixMouseScaling
        self.customMcForceExit = customMcForceExit
        self.swapCtrlCmd = swapCtrlCmd
        self.keepCmdTextShortcuts = keepCmdTextShortcuts
        self.blockCtrlArrows = blockCtrlArrows
        self.autoCloseOnPlay = autoCloseOnPlay
        self.reactivateOnClientsClosed = reactivateOnClientsClosed
        self.relaunchOnClientsClosed = relaunchOnClientsClosed
        self.enableAnimations = enableAnimations
        self.defaultServerId = (defaultServerId == "ultra") ? "ultra" : "long"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fixMouseScaling = try c.decodeIfPresent(Bool.self, forKey: .fixMouseScaling) ?? true
        customMcForceExit = try c.decodeIfPresent(Bool.self, forKey: .customMcForceExit) ?? true
        swapCtrlCmd = try c.decodeIfPresent(Bool.self, forKey: .swapCtrlCmd) ?? true
        keepCmdTextShortcuts = try c.decodeIfPresent(Bool.self, forKey: .keepCmdTextShortcuts) ?? true
        blockCtrlArrows = try c.decodeIfPresent(Bool.self, forKey: .blockCtrlArrows) ?? true
        autoCloseOnPlay = try c.decodeIfPresent(Bool.self, forKey: .autoCloseOnPlay) ?? false
        reactivateOnClientsClosed = try c.decodeIfPresent(Bool.self, forKey: .reactivateOnClientsClosed) ?? true
        relaunchOnClientsClosed = try c.decodeIfPresent(Bool.self, forKey: .relaunchOnClientsClosed) ?? false
        enableAnimations = try c.decodeIfPresent(Bool.self, forKey: .enableAnimations) ?? true
        let rawDef = try c.decodeIfPresent(String.self, forKey: .defaultServerId) ?? "long"
        defaultServerId = (rawDef == "ultra") ? "ultra" : "long"
    }
}

struct ProtectionRuleSet: Codable, Equatable {
    var version: Int = 1
    var doNotDelete: [String] = []
    var doNotModify: [String] = []

    enum CodingKeys: String, CodingKey {
        case version
        case doNotDelete = "do_not_delete"
        case doNotModify = "do_not_modify"
    }

    init(version: Int = 1, doNotDelete: [String] = [], doNotModify: [String] = []) {
        self.version = version
        self.doNotDelete = doNotDelete
        self.doNotModify = doNotModify
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        doNotDelete = try c.decodeIfPresent([String].self, forKey: .doNotDelete) ?? []
        doNotModify = try c.decodeIfPresent([String].self, forKey: .doNotModify) ?? []
    }

    var totalCount: Int { doNotDelete.count + doNotModify.count }

    static let builtInDefaults = ProtectionRuleSet(
        version: 1,
        doNotDelete: [
            "*.app",
            "*.app/**",
            "mac_options.cfg",
            "config.otml",
            "config.ini",
            "hotkeys/**",
            "characterdata/**",
            "minimap/**",
            "**/*.otmm",
            "**/*.otcm",
            "**/*lootlist*",
            "mods/xxxotsrc.lua",
            "mods/xxx_qol/**",
            "mods/xxx_window_title/**",
            "data/images/clienticon.png"
        ],
        doNotModify: [
            "*.app",
            "*.app/**",
            "mac_options.cfg",
            "config.otml",
            "config.ini",
            "hotkeys/**",
            "characterdata/**",
            "minimap/**",
            "**/*.otmm",
            "**/*.otcm",
            "**/*lootlist*",
            "mods/xxxotsrc.lua",
            "data/images/clienticon.png"
        ]
    )
}

private func normalizeProtectionPattern(_ raw: String) -> String {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "\\", with: "/")
    while s.hasPrefix("./") { s.removeFirst(2) }
    while s.hasPrefix("/") { s.removeFirst() }
    while s.hasSuffix("/") { s.removeLast() }
    return s
}

private func matchesProtectionGlob(_ relPath: String, pattern rawPattern: String) -> Bool {
    let normPath = normalizeProtectionPattern(relPath).lowercased()
    let normPat = normalizeProtectionPattern(rawPattern).lowercased()
    if normPat.isEmpty || normPath.isEmpty { return false }

    if normPath == normPat || normPath.hasPrefix(normPat + "/") {
        return true
    }

    var regexStr = "^"
    let chars = Array(normPat)
    var i = 0
    while i < chars.count {
        let ch = chars[i]
        if ch == "*" {
            if i + 1 < chars.count && chars[i + 1] == "*" {
                if i + 2 < chars.count && chars[i + 2] == "/" {
                    regexStr += "(?:.*/)?"
                    i += 3
                    continue
                } else {
                    regexStr += ".*"
                    i += 2
                    continue
                }
            } else {
                regexStr += "[^/]*"
                i += 1
                continue
            }
        } else if ch == "?" {
            regexStr += "[^/]"
            i += 1
            continue
        } else {
            regexStr += NSRegularExpression.escapedPattern(for: String(ch))
            i += 1
        }
    }
    regexStr += "(?:/.*)?$"

    guard let rx = try? NSRegularExpression(pattern: regexStr, options: [.caseInsensitive]) else {
        return false
    }
    let range = NSRange(normPath.startIndex..<normPath.endIndex, in: normPath)
    return rx.firstMatch(in: normPath, options: [], range: range) != nil
}

struct MacMetaJSON: Codable {
    var exeSha256: [String: String] = [:]
    var lastUpdated: [String: String] = [:]
}

struct LogLine: Identifiable {
    let id: Int
    let text: String
}

struct ServerProfile: Identifiable {
    let id: String
    let title: String
    let displayName: String
    let subtitleLine1: String
    let subtitleLine2: String
    let launcherJsonURL: String
    let defaultFolderName: String
    let appName: String
    let legacyAppNames: [String]
    let bundleId: String
    let stateFileName: String
    let isUltra: Bool
}

struct ServerRuntimeState {
    var localVersion: String = "brak"
    var lastUpdatedText: String = "—"
    var remoteConfig: OTClientConfigJSON? = nil
    var remoteManifest: FileManifestJSON? = nil
    var hasAppBundle: Bool = false
    var hasClientFiles: Bool = false
    var deltaFilesCount: Int = 0
    var deltaDownloadBytes: Int64 = 0
    var cppExeChangedWarning: Bool = false
    var isChecking: Bool = false
    var errorText: String? = nil

    var needsUpdate: Bool {
        if !hasClientFiles { return true }
        if let r = remoteConfig, localVersion != r.version || deltaFilesCount > 0 {
            return true
        }
        return false
    }
}

struct RangeBatch {
    var start: Int64
    var end: Int64
    var entries: [RemoteFileEntry]
}

// MARK: - Formatery dat (watkowo bezpieczne)

private enum DateFormatters {
    private static let lock = NSLock()
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    private static let logFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = posixLocale
        df.dateFormat = "HH:mm:ss"
        return df
    }()

    private static let stateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = posixLocale
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df
    }()

    private static let updateLogFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = posixLocale
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return df
    }()

    static func logTime(_ date: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }
        return logFormatter.string(from: date)
    }

    static func stateTime(_ date: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }
        return stateFormatter.string(from: date)
    }

    static func updateLogTime(_ date: Date = Date()) -> String {
        lock.lock()
        defer { lock.unlock() }
        return updateLogFormatter.string(from: date)
    }
}

// MARK: - Klient HTTP z obsluga Range i anulowaniem

private final class RangeHTTPClient: NSObject, URLSessionDataDelegate {
    private struct ExpectedRange {
        let start: Int64
        let end: Int64
    }

    private final class TaskState {
        let semaphore = DispatchSemaphore(value: 0)
        var buffer = Data()
        var customError: Error? = nil
        var error: Error? = nil
        let expectedRange: ExpectedRange?
        let maxBytes: Int64
        let isResolveOnly: Bool
        var resolvedURL: URL
        let onBytesReceived: ((Int64) -> Void)?

        init(
            url: URL,
            expectedRange: ExpectedRange?,
            maxBytes: Int64,
            isResolveOnly: Bool,
            onBytesReceived: ((Int64) -> Void)?
        ) {
            self.resolvedURL = url
            self.expectedRange = expectedRange
            self.maxBytes = maxBytes
            self.isResolveOnly = isResolveOnly
            self.onBytesReceived = onBytesReceived
        }
    }

    private let lock = NSLock()
    private var tasks: [Int: (task: URLSessionDataTask, state: TaskState)] = [:]
    private var cancelled = false
    private let delegateQueue: OperationQueue
    private var session: URLSession!

    override init() {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.name = "com.xxxots.launcher.http.delegate"
        self.delegateQueue = q
        super.init()

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = Tuning.httpRequestTimeout
        cfg.timeoutIntervalForResource = Tuning.httpResourceTimeout
        cfg.httpMaximumConnectionsPerHost = Tuning.maxConcurrentDownloads
        cfg.waitsForConnectivity = false
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: cfg, delegate: self, delegateQueue: q)
    }

    deinit {
        session?.invalidateAndCancel()
    }

    func resetCancellation() {
        lock.lock()
        cancelled = false
        lock.unlock()
    }

    func cancelAll() {
        lock.lock()
        cancelled = true
        let active = tasks.values.map { $0.task }
        lock.unlock()
        for t in active {
            t.cancel()
        }
    }

    func fetch(
        url: URL,
        range: (start: Int64, end: Int64)? = nil,
        maxBytes: Int64 = Int64(Tuning.maxGunzipSize),
        allowWhenCancelled: Bool = false,
        onBytesReceived: ((Int64) -> Void)? = nil
    ) throws -> Data {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Tuning.httpRequestTimeout)
        req.setValue(Tuning.userAgent, forHTTPHeaderField: "User-Agent")
        let expRange: ExpectedRange?
        if let r = range {
            req.setValue("bytes=\(r.start)-\(r.end)", forHTTPHeaderField: "Range")
            expRange = ExpectedRange(start: r.start, end: r.end)
        } else {
            expRange = nil
        }

        let state = TaskState(
            url: url,
            expectedRange: expRange,
            maxBytes: maxBytes,
            isResolveOnly: false,
            onBytesReceived: onBytesReceived
        )

        lock.lock()
        if !allowWhenCancelled && cancelled {
            lock.unlock()
            throw URLError(.cancelled)
        }
        let task = session.dataTask(with: req)
        tasks[task.taskIdentifier] = (task, state)
        lock.unlock()

        task.resume()
        state.semaphore.wait()

        if let err = state.error {
            throw err
        }
        return state.buffer
    }

    func resolve(_ url: URL) -> URL {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Tuning.resolveTimeout)
        req.setValue(Tuning.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("bytes=0-0", forHTTPHeaderField: "Range")

        let state = TaskState(
            url: url,
            expectedRange: nil,
            maxBytes: 1,
            isResolveOnly: true,
            onBytesReceived: nil
        )

        lock.lock()
        if cancelled {
            lock.unlock()
            return url
        }
        let task = session.dataTask(with: req)
        tasks[task.taskIdentifier] = (task, state)
        lock.unlock()

        task.resume()
        state.semaphore.wait()
        return state.resolvedURL
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        lock.lock()
        let state = tasks[dataTask.taskIdentifier]?.state
        lock.unlock()
        guard let state = state else {
            completionHandler(.cancel)
            return
        }

        if state.isResolveOnly {
            if let finalURL = response.url {
                state.resolvedURL = finalURL
            }
            completionHandler(.cancel)
            return
        }

        guard let http = response as? HTTPURLResponse else {
            state.customError = NSError(domain: "HTTP", code: -1, userInfo: [NSLocalizedDescriptionKey: "Nieprawidłowa odpowiedź serwera"])
            completionHandler(.cancel)
            return
        }

        if let exp = state.expectedRange {
            guard http.statusCode == 206 else {
                if (400...599).contains(http.statusCode) {
                    state.customError = NSError(domain: "HTTP", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
                } else {
                    state.customError = NSError(domain: "RANGE", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Oczekiwano HTTP 206, otrzymano \(http.statusCode)"])
                }
                completionHandler(.cancel)
                return
            }
            let rawRange = (http.value(forHTTPHeaderField: "Content-Range") ?? "")
                .trimmingCharacters(in: .whitespaces)
                .lowercased()
            let expectedPrefix = "bytes \(exp.start)-\(exp.end)/"
            guard rawRange.hasPrefix(expectedPrefix) else {
                state.customError = NSError(domain: "RANGE", code: -3, userInfo: [NSLocalizedDescriptionKey: "Niezgodny Content-Range: \(rawRange)"])
                completionHandler(.cancel)
                return
            }
        } else {
            guard (200...299).contains(http.statusCode) else {
                state.customError = NSError(domain: "HTTP", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
                completionHandler(.cancel)
                return
            }
        }

        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        let state = tasks[dataTask.taskIdentifier]?.state
        lock.unlock()
        guard let state = state, !state.isResolveOnly else { return }

        let nextCount = Int64(state.buffer.count) + Int64(data.count)
        if nextCount > state.maxBytes {
            state.customError = NSError(domain: "RANGE", code: -4, userInfo: [NSLocalizedDescriptionKey: "Przekroczono maksymalny rozmiar odpowiedzi (\(state.maxBytes) B)"])
            dataTask.cancel()
            return
        }
        state.buffer.append(data)
        state.onBytesReceived?(Int64(data.count))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let entry = tasks.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        guard let state = entry?.state else { return }

        if state.isResolveOnly {
            if let finalURL = task.response?.url {
                state.resolvedURL = finalURL
            }
            state.semaphore.signal()
            return
        }

        if let custom = state.customError {
            state.error = custom
        } else if let err = error {
            state.error = err
        }
        state.semaphore.signal()
    }
}

// MARK: - Akumulator postepu pobierania (watkowo bezpieczny)

private final class ProgressAccumulator {
    private let lock = NSLock()
    private var downloadedBytes: Int64 = 0
    private var writtenFiles: Int
    private var firstError: Error? = nil
    private var lastPublishUptime: TimeInterval = 0
    private let totalBytes: Int64
    private let totalFiles: Int
    private let startTime: Date
    private let onPublish: (Double, Int64, Int64, Double, String) -> Void

    init(
        totalBytes: Int64,
        totalFiles: Int,
        initialWrittenFiles: Int = 0,
        startTime: Date = Date(),
        onPublish: @escaping (Double, Int64, Int64, Double, String) -> Void
    ) {
        self.totalBytes = totalBytes
        self.totalFiles = totalFiles
        self.writtenFiles = initialWrittenFiles
        self.startTime = startTime
        self.onPublish = onPublish
    }

    func hasError() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return firstError != nil
    }

    func getError() -> Error? {
        lock.lock()
        defer { lock.unlock() }
        return firstError
    }

    func recordError(_ error: Error) {
        lock.lock()
        if firstError == nil { firstError = error }
        lock.unlock()
    }

    func currentWrittenFiles() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return writtenFiles
    }

    func addBytes(_ delta: Int64, forcePublish: Bool = false) {
        lock.lock()
        downloadedBytes = max(0, downloadedBytes + delta)
        let now = ProcessInfo.processInfo.systemUptime
        let shouldPublish = forcePublish || (now - lastPublishUptime >= Tuning.progressThrottleInterval)
        if !shouldPublish {
            lock.unlock()
            return
        }
        lastPublishUptime = now
        let curB = min(downloadedBytes, totalBytes)
        let curF = writtenFiles
        lock.unlock()
        emit(curB: curB, curF: curF)
    }

    func incrementWrittenFiles(forcePublish: Bool = false) {
        lock.lock()
        writtenFiles += 1
        let now = ProcessInfo.processInfo.systemUptime
        let shouldPublish = forcePublish || (now - lastPublishUptime >= Tuning.progressThrottleInterval)
        if !shouldPublish {
            lock.unlock()
            return
        }
        lastPublishUptime = now
        let curB = min(downloadedBytes, totalBytes)
        let curF = writtenFiles
        lock.unlock()
        emit(curB: curB, curF: curF)
    }

    func publishFinal() {
        lock.lock()
        let curB = min(downloadedBytes, totalBytes)
        let curF = writtenFiles
        lock.unlock()
        emit(curB: curB, curF: curF)
    }

    private func emit(curB: Int64, curF: Int) {
        let elapsed = max(0.05, Date().timeIntervalSince(startTime))
        let speed = (Double(curB) / 1_048_576.0) / elapsed
        let frac = totalBytes > 0 ? Double(curB) / Double(totalBytes) : 1.0
        let label = "Delta: \(formatBytes(curB)) / \(formatBytes(totalBytes)) (\(curF)/\(totalFiles))"
        onPublish(min(max(frac, 0), 1), curB, totalBytes, speed, label)
    }
}

// MARK: - Pomocnicze (SHA-256, raw DEFLATE, gunzip, sciezki, zasoby, animacje, okno)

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

func sanitizeRelativePath(_ raw: String) -> String? {
    guard !raw.contains("\0") else { return nil }
    let replaced = raw.replacingOccurrences(of: "\\", with: "/")
    let rawSegments = replaced.split(separator: "/", omittingEmptySubsequences: false)
    var clean: [String] = []
    clean.reserveCapacity(rawSegments.count)

    for segSub in rawSegments {
        let seg = String(segSub)
        if seg.isEmpty || seg == "." { continue }
        if seg == ".." || seg.contains("\0") { return nil }
        if clean.isEmpty && seg.count >= 2 {
            let first = seg[seg.startIndex]
            let second = seg[seg.index(after: seg.startIndex)]
            if second == ":" && first.isASCII && first.isLetter {
                return nil
            }
        }
        clean.append(seg)
    }

    guard !clean.isEmpty else { return nil }
    let joined = clean.joined(separator: "/")
    guard !joined.isEmpty, joined.count <= Tuning.maxRelativePathLength else { return nil }
    return joined
}

func isInside(_ child: URL, root: URL) -> Bool {
    let rootPath = root.standardizedFileURL.path
    let childPath = child.standardizedFileURL.path
    let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
    return childPath.hasPrefix(prefix)
}

func formatBytes(_ bytes: Int64) -> String {
    if bytes < 1024 { return "\(bytes) B" }
    let kb = Double(bytes) / 1024.0
    if kb < 1024.0 { return String(format: "%.0f KB", kb) }
    let mb = kb / 1024.0
    return String(format: "%.2f MB", mb)
}

func formatWindowsCount(_ n: Int) -> String {
    if n == 1 { return "1 okno" }
    if n >= 2 && n <= 4 { return "\(n) okna" }
    return "\(n) okien"
}

func bundleImage(_ name: String) -> NSImage? {
    guard let resPath = Bundle.main.resourcePath else { return nil }
    return NSImage(contentsOfFile: "\(resPath)/assets/\(name)")
}

struct LauncherAnimationsEnabledKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    var launcherAnimationsEnabled: Bool {
        get { self[LauncherAnimationsEnabledKey.self] }
        set { self[LauncherAnimationsEnabledKey.self] = newValue }
    }
}

struct LauncherButtonHoverModifier: ViewModifier {
    let glowColor: Color
    let isEnabled: Bool
    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let active = isHovered && isEnabled
        content
            .scaleEffect(active && animOn ? 1.045 : 1.0)
            .brightness(active ? 0.08 : 0.0)
            .shadow(
                color: active ? glowColor.opacity(animOn ? 0.50 : 0.18) : .clear,
                radius: active ? 7 : 0,
                y: active ? 1 : 0
            )
            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.68) : nil, value: active)
            .onHover { isHovered = $0 }
    }
}

extension View {
    func launcherHover(_ glowColor: Color = .white, enabled: Bool = true) -> some View {
        modifier(LauncherButtonHoverModifier(glowColor: glowColor, isEnabled: enabled))
    }
}

struct SpinningSymbolView: View {
    let systemName: String
    let size: CGFloat
    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var angle: Double = 0

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size, weight: .bold))
            .rotationEffect(.degrees(animOn ? angle : 0))
            .id(animOn)
            .onAppear {
                guard animOn else { angle = 0; return }
                angle = 0
                withAnimation(.linear(duration: 0.85).repeatForever(autoreverses: false)) {
                    angle = 360
                }
            }
    }
}

struct SpinningAssetView: View {
    let image: NSImage
    let size: CGFloat
    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var angle: Double = 0

    var body: some View {
        Image(nsImage: image)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .rotationEffect(.degrees(animOn ? angle : 0))
            .id(animOn)
            .onAppear {
                guard animOn else { angle = 0; return }
                angle = 0
                withAnimation(.linear(duration: 0.95).repeatForever(autoreverses: false)) {
                    angle = 360
                }
            }
    }
}

final class PassThroughTitleField: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct WindowConfigurator: NSViewRepresentable {
    let onVisibilityChange: (Bool) -> Void

    final class Coordinator {
        var onVisibilityChange: (Bool) -> Void
        private var tokens: [NSObjectProtocol] = []
        private weak var observedWindow: NSWindow?

        init(onVisibilityChange: @escaping (Bool) -> Void) {
            self.onVisibilityChange = onVisibilityChange
        }

        func attach(to win: NSWindow) {
            if observedWindow === win { return }
            detach()
            observedWindow = win
            let nc = NotificationCenter.default
            let reportVisibility: () -> Void = { [weak self, weak win] in
                guard let self = self, let win = win else { return }
                let visible = win.occlusionState.contains(.visible) && !win.isMiniaturized
                DispatchQueue.main.async {
                    self.onVisibilityChange(visible)
                }
            }
            let names: [Notification.Name] = [
                NSWindow.didChangeOcclusionStateNotification,
                NSWindow.didMiniaturizeNotification,
                NSWindow.didDeminiaturizeNotification
            ]
            for name in names {
                let tok = nc.addObserver(forName: name, object: win, queue: .main) { _ in
                    reportVisibility()
                }
                tokens.append(tok)
            }
            reportVisibility()
        }

        func detach() {
            let nc = NotificationCenter.default
            for tok in tokens {
                nc.removeObserver(tok)
            }
            tokens.removeAll()
            observedWindow = nil
        }

        deinit {
            detach()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onVisibilityChange: onVisibilityChange)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator
        DispatchQueue.main.async {
            guard let win = view.window else { return }
            Self.configureWindow(win)
            coordinator.attach(to: win)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                Self.centerOnMouseScreen(win)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onVisibilityChange = onVisibilityChange
        if let win = nsView.window {
            context.coordinator.attach(to: win)
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    private static func configureWindow(_ win: NSWindow) {
        let titleText = "XXXOTS Launcher for MacOS"
        win.title = titleText
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = false
        win.styleMask.remove(.fullSizeContentView)
        win.isMovableByWindowBackground = true
        win.backgroundColor = .black
        win.appearance = NSAppearance(named: .darkAqua)
        win.isRestorable = false
        win.setFrameAutosaveName("")

        if let closeBtn = win.standardWindowButton(.closeButton),
           let titlebarView = closeBtn.superview {
            if titlebarView.subviews.first(where: { $0 is PassThroughTitleField }) == nil {
                let lbl = PassThroughTitleField(labelWithString: titleText)
                lbl.translatesAutoresizingMaskIntoConstraints = false
                lbl.alignment = .center
                lbl.lineBreakMode = .byTruncatingMiddle
                lbl.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
                lbl.textColor = NSColor.white.withAlphaComponent(0.88)
                titlebarView.addSubview(lbl)
                NSLayoutConstraint.activate([
                    lbl.centerXAnchor.constraint(equalTo: titlebarView.centerXAnchor),
                    lbl.centerYAnchor.constraint(equalTo: titlebarView.centerYAnchor),
                    lbl.leadingAnchor.constraint(greaterThanOrEqualTo: titlebarView.leadingAnchor, constant: 76),
                    lbl.trailingAnchor.constraint(lessThanOrEqualTo: titlebarView.trailingAnchor, constant: -76)
                ])
            }
        }
        centerOnMouseScreen(win)
    }

    static func centerOnMouseScreen(_ win: NSWindow) {
        let mouseLoc = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) })
            ?? win.screen
            ?? NSScreen.main
        guard let screen = targetScreen else { return }
        let vis = screen.visibleFrame
        let size = win.frame.size
        let x = floor(vis.origin.x + (vis.size.width - size.width) * 0.5)
        let y = floor(vis.origin.y + (vis.size.height - size.height) * 0.5)
        win.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

// MARK: - Glowny kontroler launchera

final class LauncherModel: ObservableObject {
    private let baseDir: String = Bundle.main.bundleURL.deletingLastPathComponent().path
    private let devCppDir: String
    private var devBuildDir: String { "\(devCppDir)/build/macos-release" }
    private var devAppSrc: String { "\(devCppDir)/OTClient.app" }
    let isDevEnvironment: Bool

    private var embeddedZipURL: URL? {
        guard let res = Bundle.main.resourceURL else { return nil }
        let z = res.appendingPathComponent("OTClientTemplate.app.zip")
        return FileManager.default.fileExists(atPath: z.path) ? z : nil
    }

    private var embeddedAppURL: URL? {
        guard let res = Bundle.main.resourceURL else { return nil }
        let a = res.appendingPathComponent("OTClientTemplate.app")
        return FileManager.default.fileExists(atPath: a.path) ? a : nil
    }

    let profiles: [ServerProfile] = [
        ServerProfile(
            id: "long",
            title: "XXXOTS",
            displayName: "XXXOTS Long",
            subtitleLine1: "No Resets • NO-PVP",
            subtitleLine2: "Klient OTClient (LONG)",
            launcherJsonURL: "https://raw.githubusercontent.com/Naroxx/xxxots/main/config/launcher.json",
            defaultFolderName: "XXXOTS-OTClient",
            appName: "XXXOTS Long.app",
            legacyAppNames: ["XXXOTS-OTClient.app"],
            bundleId: "com.xxxots.otclient.long",
            stateFileName: "launcher_otc_xxx.json",
            isUltra: false
        ),
        ServerProfile(
            id: "ultra",
            title: "XXXOTS ULTRA",
            displayName: "XXXOTS ULTRA",
            subtitleLine1: "Fast Attack • -50% CD • PVP",
            subtitleLine2: "Klient OTClient (ULTRA)",
            launcherJsonURL: "https://raw.githubusercontent.com/Naroxx/xxxotsultra/main/config/launcher.json",
            defaultFolderName: "XXXOTSULTRA-OTClient",
            appName: "XXXOTS ULTRA.app",
            legacyAppNames: ["ULTRA-XXXOTS-OTClient.app"],
            bundleId: "com.xxxots.otclient.ultra",
            stateFileName: "launcher_otc_ultra.json",
            isUltra: true
        )
    ]

    @Published var selectedId: String = "long"
    @Published var states: [String: ServerRuntimeState] = [:] {
        didSet {
            folderLock.lock()
            var next: [String: String] = [:]
            for (id, st) in states {
                if let folder = st.remoteConfig?.folder {
                    next[id] = folder
                }
            }
            folderNameMirror = next
            folderLock.unlock()
        }
    }
    @Published var runningCounts: [String: Int] = [:]
    @Published var isBusy = false {
        didSet {
            busyLock.lock()
            isBusyMirror = isBusy
            busyLock.unlock()
        }
    }
    @Published var activeBusyProfileId: String? = nil
    @Published var recentlyCompletedId: String? = nil
    @Published var progressValue: Double = 0
    @Published var progressLabel: String = ""
    @Published var downloadBytesDone: Int64 = 0
    @Published var downloadBytesTotal: Int64 = 0
    @Published var downloadSpeedMBps: Double = 0
    @Published var showLogs = false
    @Published var showAppOptions = false
    @Published var appOptions = AppPatchOptions() {
        didSet {
            optionsLock.lock()
            optionsMirror = appOptions
            optionsLock.unlock()
        }
    }
    @Published var localProtection = ProtectionRuleSet() {
        didSet {
            protectionLock.lock()
            protectionMirror = localProtection
            protectionLock.unlock()
        }
    }
    @Published var logs: [LogLine] = []
    @Published var windowIsVisible = true

    private let httpClient = RangeHTTPClient()
    private var nextLogId: Int = 1

    private let folderLock = NSLock()
    private var folderNameMirror: [String: String] = [:]

    private let invalidFolderLogLock = NSLock()
    private var loggedInvalidFolders: Set<String> = []

    private let optionsLock = NSLock()
    private var optionsMirror = AppPatchOptions()

    private let protectionLock = NSLock()
    private var protectionMirror = ProtectionRuleSet()

    private let busyLock = NSLock()
    private var isBusyMirror = false

    private let buildLock = NSRecursiveLock()
    private let metaLock = NSLock()

    private let cancelLock = NSLock()
    private var cancelRequested = false

    private let processLock = NSLock()
    private var activeProcess: Process? = nil

    private let generationLock = NSLock()
    private var refreshGeneration: [String: UInt64] = [:]

    private var workspaceTokens: [NSObjectProtocol] = []
    private var runningFallbackTimer: Timer? = nil
    private var pendingRunningWorkItem: DispatchWorkItem? = nil
    private var previousTotalRunningCount: Int = 0

    var selectedProfile: ServerProfile {
        profiles.first(where: { $0.id == selectedId }) ?? profiles[0]
    }

    var selectedState: ServerRuntimeState {
        states[selectedId] ?? ServerRuntimeState()
    }

    var isAnyChecking: Bool {
        profiles.contains { states[$0.id]?.isChecking == true }
    }

    init() {
        let resolvedDevDir = ProcessInfo.processInfo.environment["XXXOTS_DEV_CPP_DIR"]
            ?? (NSHomeDirectory() + "/Downloads/canary-macos-release/otclient-4.2")
        self.devCppDir = resolvedDevDir
        self.isDevEnvironment = FileManager.default.fileExists(atPath: "\(resolvedDevDir)/build/macos-release")

        for p in profiles {
            states[p.id] = ServerRuntimeState()
            runningCounts[p.id] = 0
        }
        let modeTag = isDevEnvironment ? "TRYB DEV + PORTABLE" : "TRYB PORTABLE"
        log("XXXOTS Native macOS Launcher v3.0 (\(modeTag) • SkyLight 0ms • myszka bezpieczna)")
        if !isBaseDirWritable() {
            log("OSTRZEŻENIE: Folder launchera znajduje się w AppTranslocation lub brak w nim praw zapisu (\(baseDir)).")
            log("Przenieś launcher do zwykłego folderu (np. Applications / Pulpit) i wykonaj w Terminalu: xattr -cr \"\(Bundle.main.bundleURL.path)\"")
        }
        loadAppOptions()
        loadProtectionRules()
        selectedId = (appOptions.defaultServerId == "ultra") ? "ultra" : "long"
        updateRunningCounts(notifyOnAllClosed: false)
        setupRunningObservers()
        refreshAll()
    }

    deinit {
        runningFallbackTimer?.invalidate()
        pendingRunningWorkItem?.cancel()
        let wsnc = NSWorkspace.shared.notificationCenter
        for tok in workspaceTokens {
            wsnc.removeObserver(tok)
        }
    }

    private func setupRunningObservers() {
        let wsnc = NSWorkspace.shared.notificationCenter
        let scheduleCheck: (Notification) -> Void = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.pendingRunningWorkItem?.cancel()
                let item = DispatchWorkItem { [weak self] in
                    self?.updateRunningCounts()
                }
                self.pendingRunningWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + Tuning.runningDebounceDelay, execute: item)
            }
        }
        workspaceTokens.append(wsnc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: nil, using: scheduleCheck))
        workspaceTokens.append(wsnc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: nil, using: scheduleCheck))

        let timer = Timer.scheduledTimer(withTimeInterval: Tuning.runningFallbackInterval, repeats: true) { [weak self] _ in
            self?.updateRunningCounts()
        }
        timer.tolerance = Tuning.runningFallbackTolerance
        runningFallbackTimer = timer
    }

    private func isBaseDirWritable() -> Bool {
        !baseDir.contains("/AppTranslocation/") && FileManager.default.isWritableFile(atPath: baseDir)
    }

    private func currentOptions() -> AppPatchOptions {
        optionsLock.lock()
        defer { optionsLock.unlock() }
        return optionsMirror
    }

    private func isBusyNow() -> Bool {
        busyLock.lock()
        defer { busyLock.unlock() }
        return isBusyMirror
    }

    private func sanitizeFolderName(_ raw: String?, fallback: String) -> String {
        guard let raw = raw else { return fallback }
        let isInvalid = raw.isEmpty
            || raw == "."
            || raw == ".."
            || raw.contains("/")
            || raw.contains("\\")
            || raw.contains(":")
            || raw.contains("\0")
        if isInvalid {
            var shouldLog = false
            invalidFolderLogLock.lock()
            if !loggedInvalidFolders.contains(raw) {
                loggedInvalidFolders.insert(raw)
                shouldLog = true
            }
            invalidFolderLogLock.unlock()
            if shouldLog {
                log("OSTRZEŻENIE: Nieprawidłowa nazwa folderu '\(raw)' — używam '\(fallback)'.")
            }
            return fallback
        }
        return raw
    }

    private func updateRunningCounts(notifyOnAllClosed: Bool = true) {
        var total = 0
        for p in profiles {
            let count = NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).count
            total += count
            if runningCounts[p.id] != count {
                runningCounts[p.id] = count
            }
        }
        let hadRunning = previousTotalRunningCount > 0
        previousTotalRunningCount = total
        if notifyOnAllClosed && hadRunning && total == 0 && currentOptions().reactivateOnClientsClosed {
            bringLauncherToFrontAndCenter()
        }
    }

    private func bringLauncherToFrontAndCenter() {
        DispatchQueue.main.async {
            NSApp.unhide(nil)
            let targetWin = NSApp.windows.first(where: { $0.title == "XXXOTS Launcher for MacOS" })
                ?? NSApp.windows.first(where: { $0.canBecomeKey })
                ?? NSApp.windows.first
            if let win = targetWin {
                if win.isMiniaturized {
                    win.deminiaturize(nil)
                }
                WindowConfigurator.centerOnMouseScreen(win)
                win.makeKeyAndOrderFront(nil)
                win.orderFrontRegardless()
            }
            NSApp.activate()
            NSRunningApplication.current.activate()
        }
    }

    private var optionsMetaURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent("launcher_mac_options.json")
    }

    private var localProtectionURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent("protection_rules.local.json")
    }

    private func currentLocalProtection() -> ProtectionRuleSet {
        protectionLock.lock()
        let snap = protectionMirror
        protectionLock.unlock()
        return snap
    }

    private func loadAppOptions() {
        if let data = try? Data(contentsOf: optionsMetaURL),
           let loaded = try? JSONDecoder().decode(AppPatchOptions.self, from: data) {
            appOptions = loaded
        }
    }

    private func loadProtectionRules() {
        if let data = try? Data(contentsOf: localProtectionURL),
           let loaded = try? JSONDecoder().decode(ProtectionRuleSet.self, from: data) {
            localProtection = loaded
        }
    }

    func saveLocalProtectionRules(_ rules: ProtectionRuleSet) {
        var clean = ProtectionRuleSet(version: 1, doNotDelete: [], doNotModify: [])
        var seenDel = Set<String>()
        for r in rules.doNotDelete {
            let norm = normalizeProtectionPattern(r)
            if !norm.isEmpty && seenDel.insert(norm.lowercased()).inserted {
                clean.doNotDelete.append(norm)
            }
        }
        var seenMod = Set<String>()
        for r in rules.doNotModify {
            let norm = normalizeProtectionPattern(r)
            if !norm.isEmpty && seenMod.insert(norm.lowercased()).inserted {
                clean.doNotModify.append(norm)
            }
        }
        localProtection = clean

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try enc.encode(clean)
            try data.write(to: localProtectionURL, options: .atomic)
            log("Zapisano protection_rules.local.json (nie zmieniaj: \(clean.doNotModify.count), nie usuwaj: \(clean.doNotDelete.count)).")
        } catch {
            log("BŁĄD zapisu protection_rules.local.json: \(error.localizedDescription)")
        }
    }

    func openLocalProtectionFile(fallbackRules: ProtectionRuleSet? = nil) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: localProtectionURL.path) {
            saveLocalProtectionRules(fallbackRules ?? localProtection)
        }
        NSWorkspace.shared.open(localProtectionURL)
    }

    func saveAndApplyAppOptions() {
        let optsSnapshot = appOptions
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try enc.encode(optsSnapshot)
            try data.write(to: optionsMetaURL, options: .atomic)
            log("Zapisano ustawienia (mysz=\(optsSnapshot.fixMouseScaling ? "ON" : "OFF"), MC/XLog=\(optsSnapshot.customMcForceExit ? "ON" : "OFF"), Ctrl↔Cmd=\(optsSnapshot.swapCtrlCmd ? "ON" : "OFF"), ⌘A/C/V=\(optsSnapshot.keepCmdTextShortcuts ? "ON" : "OFF"), Ctrl+Strzałki=\(optsSnapshot.blockCtrlArrows ? "ON" : "OFF"), autoClose=\(optsSnapshot.autoCloseOnPlay ? "ON" : "OFF"), relaunch=\(optsSnapshot.relaunchOnClientsClosed ? "ON" : "OFF"), reactivate=\(optsSnapshot.reactivateOnClientsClosed ? "ON" : "OFF"), def=\(optsSnapshot.defaultServerId))")
        } catch {
            log("BŁĄD zapisu launcher_mac_options.json: \(error.localizedDescription)")
        }

        for p in profiles {
            writeRuntimeOptionsConfig(for: p)
        }

        DispatchQueue.global(qos: .userInitiated).async {
            if self.isBusyNow() {
                self.log("Inna operacja w toku — pomijam weryfikację/przebudowę .app po zmianie opcji.")
                return
            }
            let fm = FileManager.default
            for p in self.profiles {
                if self.isBusyNow() {
                    self.log("Inna operacja w toku — pomijam weryfikację/przebudowę \(p.appName).")
                    return
                }
                let dir = self.folderURL(for: p)
                if fm.fileExists(atPath: dir.appendingPathComponent("init.lua").path) {
                    _ = self.ensureHealthyApp(for: p, rebuildLog: "Przebudowa \(p.appName) po zmianie opcji...")
                    self.writeRuntimeOptionsConfig(for: p)
                }
            }
        }
    }

    private func writeRuntimeOptionsConfig(for p: ServerProfile) {
        let dir = folderURL(for: p)
        guard FileManager.default.fileExists(atPath: dir.path) else { return }
        let opts = currentOptions()
        let cfg = """
fix_mouse_scaling=\(opts.fixMouseScaling ? 1 : 0)
custom_mc_force_exit=\(opts.customMcForceExit ? 1 : 0)
swap_ctrl_cmd=\(opts.swapCtrlCmd ? 1 : 0)
keep_cmd_text_shortcuts=\(opts.keepCmdTextShortcuts ? 1 : 0)
block_ctrl_arrows=\(opts.blockCtrlArrows ? 1 : 0)
"""
        do {
            try cfg.write(to: dir.appendingPathComponent("mac_options.cfg"), atomically: true, encoding: .utf8)
        } catch {
            log("BŁĄD zapisu mac_options.cfg (\(p.title)): \(error.localizedDescription)")
        }
    }

    private func log(_ msg: String) {
        let lineText = "[\(DateFormatters.logTime())] \(msg)"
        DispatchQueue.main.async {
            let entry = LogLine(id: self.nextLogId, text: lineText)
            self.nextLogId += 1
            self.logs.append(entry)
            if self.logs.count > Tuning.maxLogLines {
                self.logs.removeFirst(self.logs.count - Tuning.maxLogLines)
            }
        }
    }

    private func isCancelled() -> Bool {
        cancelLock.lock()
        defer { cancelLock.unlock() }
        return cancelRequested
    }

    private func resetCancelState() {
        cancelLock.lock()
        cancelRequested = false
        cancelLock.unlock()
        httpClient.resetCancellation()
    }

    func cancelActive() {
        cancelLock.lock()
        cancelRequested = true
        cancelLock.unlock()
        httpClient.cancelAll()
        processLock.lock()
        let proc = activeProcess
        processLock.unlock()
        if let proc = proc, proc.isRunning {
            proc.terminate()
        }
        log("Przerywanie aktualizacji...")
    }

    func folderURL(for p: ServerProfile) -> URL {
        folderLock.lock()
        let rawFolder = folderNameMirror[p.id]
        folderLock.unlock()
        let name = sanitizeFolderName(rawFolder, fallback: p.defaultFolderName)
        return URL(fileURLWithPath: baseDir).appendingPathComponent(name)
    }

    private func appURL(for p: ServerProfile) -> URL {
        folderURL(for: p).appendingPathComponent(p.appName)
    }

    private func stateFileURL(for p: ServerProfile) -> URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent(p.stateFileName)
    }

    private var metaFileURL: URL {
        URL(fileURLWithPath: baseDir).appendingPathComponent("launcher_mac_meta.json")
    }

    private func loadMacMetaUnlocked() -> MacMetaJSON {
        guard let data = try? Data(contentsOf: metaFileURL),
              let m = try? JSONDecoder().decode(MacMetaJSON.self, from: data) else {
            return MacMetaJSON()
        }
        return m
    }

    private func readMacMeta() -> MacMetaJSON {
        metaLock.lock()
        defer { metaLock.unlock() }
        return loadMacMetaUnlocked()
    }

    private func updateMeta(_ block: (inout MacMetaJSON) -> Void) {
        metaLock.lock()
        defer { metaLock.unlock() }
        var meta = loadMacMetaUnlocked()
        block(&meta)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try enc.encode(meta)
            try data.write(to: metaFileURL, options: .atomic)
        } catch {
            log("BŁĄD zapisu launcher_mac_meta.json: \(error.localizedDescription)")
        }
    }

    private func readTailString(at url: URL, maxBytes: UInt64 = Tuning.updateLogTailBytes) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let endOffset = try? handle.seekToEnd() else { return nil }
        let startOffset = endOffset > maxBytes ? (endOffset - maxBytes) : 0
        do {
            try handle.seek(toOffset: startOffset)
            guard let data = try handle.readToEnd() else { return nil }
            return String(decoding: data, as: UTF8.self)
        } catch {
            return nil
        }
    }

    private func loadLocalState(for p: ServerProfile) -> (version: String, updatedAt: String) {
        let meta = readMacMeta()
        var ver = "brak"
        var upd = meta.lastUpdated[p.id] ?? ""

        if let data = try? Data(contentsOf: stateFileURL(for: p)),
           let st = try? JSONDecoder().decode(VersionStateJSON.self, from: data) {
            ver = st.version
            if upd.isEmpty, let u = st.updatedAt, !u.isEmpty { upd = u }
        }

        if upd.isEmpty {
            let logURL = URL(fileURLWithPath: baseDir).appendingPathComponent("launcher_update.log")
            let tokens = p.isUltra ? ["ultra"] : ["long", "xxx"]
            if let txt = readTailString(at: logURL) {
                for line in txt.split(separator: "\n").reversed() {
                    let lower = line.lowercased()
                    if tokens.contains(where: { lower.contains($0) }) && line.count >= 16 {
                        upd = String(line.prefix(16))
                        break
                    }
                }
            }
        }
        if upd.isEmpty {
            let initURL = folderURL(for: p).appendingPathComponent("init.lua")
            if let attrs = try? FileManager.default.attributesOfItem(atPath: initURL.path),
               let dt = attrs[.modificationDate] as? Date {
                upd = DateFormatters.stateTime(dt)
            }
        }
        return (ver, upd.isEmpty ? "—" : upd)
    }

    private func saveLocalVersion(_ version: String, for p: ServerProfile) {
        let nowStr = DateFormatters.stateTime()

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try enc.encode(VersionStateJSON(version: version, updatedAt: nowStr))
            try data.write(to: stateFileURL(for: p), options: .atomic)
        } catch {
            log("BŁĄD zapisu \(p.stateFileName): \(error.localizedDescription)")
        }
        updateMeta { meta in
            meta.lastUpdated[p.id] = nowStr
        }
    }

    private func appendUpdateLog(_ entry: String) {
        let logURL = URL(fileURLWithPath: baseDir).appendingPathComponent("launcher_update.log")
        let line = "\(DateFormatters.updateLogTime())  \(entry)\n"
        guard let data = line.data(using: .utf8) else { return }
        do {
            if FileManager.default.fileExists(atPath: logURL.path) {
                let h = try FileHandle(forWritingTo: logURL)
                defer { try? h.close() }
                _ = try h.seekToEnd()
                try h.write(contentsOf: data)
            } else {
                try data.write(to: logURL, options: .atomic)
            }
        } catch {
            log("OSTRZEŻENIE: nie udało się zapisać launcher_update.log: \(error.localizedDescription)")
        }
    }

    @discardableResult
    private func runShell(_ args: [String], timeout: TimeInterval = Tuning.defaultShellTimeout) -> (Int32, String) {
        guard !args.isEmpty else { return (-1, "Brak argumentów") }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: args[0])
        task.arguments = Array(args.dropFirst())
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        let readHandle = pipe.fileHandleForReading
        let writeHandle = pipe.fileHandleForWriting

        defer {
            try? readHandle.close()
            try? writeHandle.close()
        }

        let exitSem = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in
            exitSem.signal()
        }

        processLock.lock()
                if isCancelled() {
                    processLock.unlock()
                    return (-3, "Anulowano")
                }
                do {
                    try task.run()
                    activeProcess = task
                    processLock.unlock()
                } catch {
                    processLock.unlock()
                    return (-1, error.localizedDescription)
                }

        defer {
            processLock.lock()
            if activeProcess === task { activeProcess = nil }
            processLock.unlock()
        }

        try? writeHandle.close()

        var outputData = Data()
        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            outputData = (try? readHandle.readToEnd()) ?? Data()
            readGroup.leave()
        }

        let waitResult = exitSem.wait(timeout: .now() + timeout)
        if waitResult == .timedOut {
            if task.isRunning {
                task.terminate()
            }
            _ = exitSem.wait(timeout: .now() + 2.0)
            if task.isRunning {
                kill(task.processIdentifier, SIGKILL)
            }
            _ = readGroup.wait(timeout: .now() + 2.0)
            return (-2, "Przekroczono limit czasu")
        }

        _ = readGroup.wait(timeout: .now() + 5.0)
        return (task.terminationStatus, String(data: outputData, encoding: .utf8) ?? "")
    }

    // MARK: - Weryfikacja integralnosci .app (Self-Heal)

    private func verifyAppBundleHealth(for p: ServerProfile) -> Bool {
        buildLock.lock()
        defer { buildLock.unlock() }

        let fm = FileManager.default
        let app = appURL(for: p)
        let bin = app.appendingPathComponent("Contents/MacOS/OTClient").path
        let plistURL = app.appendingPathComponent("Contents/Info.plist")

        guard fm.fileExists(atPath: app.path),
              fm.isExecutableFile(atPath: bin),
              fm.fileExists(atPath: plistURL.path) else {
            return false
        }

        do {
            let plistData = try Data(contentsOf: plistURL)
            guard let dict = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
                return false
            }
            guard (dict["CFBundleDisplayName"] as? String) == p.displayName else {
                return false
            }
            let gmRaw = dict["LSSupportsGameMode"]
            let gameModeEnabled: Bool
            if let b = gmRaw as? Bool {
                gameModeEnabled = b
            } else if let s = gmRaw as? String {
                gameModeEnabled = (s.lowercased() == "true")
            } else {
                gameModeEnabled = false
            }
            guard gameModeEnabled else {
                return false
            }
        } catch {
            return false
        }

        let (csCode, _) = runShell(
            ["/usr/bin/codesign", "--verify", "--deep", "--strict", app.path],
            timeout: Tuning.codesignVerifyTimeout
        )
        return csCode == 0
    }

    @discardableResult
    private func ensureHealthyApp(for p: ServerProfile, rebuildLog: String) -> Bool {
        buildLock.lock()
        defer { buildLock.unlock() }
        if isCancelled() { return false }
        if verifyAppBundleHealth(for: p) {
            return true
        }
        if isCancelled() { return false }
        log(rebuildLog)
        return syncBuildBlocking(for: p, runNinjaIfDev: false)
    }

    // MARK: - Siec, walidacja i manifest .files.gz

    private func validatedHTTPSURL(_ urlStr: String) throws -> URL {
        guard let url = URL(string: urlStr),
              let scheme = url.scheme?.lowercased(),
              scheme == "https",
              url.host != nil else {
            throw NSError(domain: "URL", code: -1, userInfo: [NSLocalizedDescriptionKey: "Bledny URL"])
        }
        return url
    }

    private func isTransientError(_ error: Error) -> Bool {
        if let urlErr = error as? URLError {
            switch urlErr.code {
            case .timedOut, .networkConnectionLost, .notConnectedToInternet:
                return true
            default:
                return false
            }
        }
        let ns = error as NSError
        if ns.domain == "HTTP" {
            return ns.code == 429 || (500...599).contains(ns.code)
        }
        return false
    }

    private func isAuthOrExpiredHTTP(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == "HTTP" && (ns.code == 401 || ns.code == 403 || ns.code == 410)
    }

    private func sleepCheckingCancel(_ seconds: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if isCancelled() { return false }
            Thread.sleep(forTimeInterval: min(0.05, max(0, deadline.timeIntervalSinceNow)))
        }
        return !isCancelled()
    }

    private func fetchWithRetry(
        url: URL,
        resolveSourceURL: URL? = nil,
        range: (start: Int64, end: Int64)? = nil,
        maxBytes: Int64 = Int64(Tuning.maxGunzipSize),
        allowWhenCancelled: Bool = false,
        onBytesReceived: ((Int64) -> Void)? = nil
    ) throws -> Data {
        var currentURL = url
        var didReResolve = false
        var attempt = 0

        while true {
            if !allowWhenCancelled && isCancelled() {
                throw URLError(.cancelled)
            }
            var attemptBytes: Int64 = 0
            do {
                return try httpClient.fetch(
                    url: currentURL,
                    range: range,
                    maxBytes: maxBytes,
                    allowWhenCancelled: allowWhenCancelled,
                    onBytesReceived: onBytesReceived == nil ? nil : { delta in
                        attemptBytes += delta
                        onBytesReceived?(delta)
                    }
                )
            } catch {
                if attemptBytes > 0 {
                    onBytesReceived?(-attemptBytes)
                }
                if !allowWhenCancelled && isCancelled() {
                    throw URLError(.cancelled)
                }
                if isAuthOrExpiredHTTP(error), let src = resolveSourceURL, !didReResolve {
                    didReResolve = true
                    currentURL = httpClient.resolve(src)
                    continue
                }
                let ns = error as NSError
                if ns.domain == "HTTP" && (400...499).contains(ns.code) && ns.code != 429 {
                    throw error
                }
                if isTransientError(error) && attempt < Tuning.retryBackoffs.count {
                    let delay = Tuning.retryBackoffs[attempt]
                    attempt += 1
                    if !allowWhenCancelled {
                        guard sleepCheckingCancel(delay) else {
                            throw URLError(.cancelled)
                        }
                    } else {
                        Thread.sleep(forTimeInterval: delay)
                    }
                    continue
                }
                throw error
            }
        }
    }

    private func normalizeManifest(_ m: FileManifestJSON) throws -> FileManifestJSON {
        let makeManifestErr: (String) -> NSError = { msg in
            NSError(domain: "MANIFEST", code: -10, userInfo: [NSLocalizedDescriptionKey: msg])
        }

        var normalizedFiles: [RemoteFileEntry] = []
        normalizedFiles.reserveCapacity(m.files.count)

        for entry in m.files {
            guard let normP = sanitizeRelativePath(entry.p) else {
                throw makeManifestErr("Nieprawidlowa sciezka w manifescie: \(entry.p)")
            }
            guard !entry.h.isEmpty else {
                throw makeManifestErr("Brak sumy SHA-256 w manifescie dla: \(normP)")
            }
            guard entry.s >= 0,
                  entry.c >= 0,
                  entry.o >= 0,
                  Int64(entry.s) <= Tuning.maxManifestFileSize,
                  Int64(entry.c) <= Tuning.maxManifestFileSize,
                  (entry.m == 0 || entry.m == 8) else {
                throw makeManifestErr("Nieprawidlowe parametry rozmiaru/metody dla: \(normP)")
            }
            if entry.m == 0 && entry.c != entry.s {
                throw makeManifestErr("Niespojny rozmiar store (m=0) dla: \(normP)")
            }
            if entry.s > 0 && entry.c <= 0 {
                throw makeManifestErr("Zerowy rozmiar skompresowany dla niepustego pliku: \(normP)")
            }
            let (_, overflow) = entry.o.addingReportingOverflow(Int64(entry.c))
            if overflow {
                throw makeManifestErr("Przepelnienie offsetu dla: \(normP)")
            }

            normalizedFiles.append(RemoteFileEntry(
                p: normP,
                s: entry.s,
                h: entry.h,
                o: entry.o,
                c: entry.c,
                m: entry.m
            ))
        }

        var normalizedDirs: [String]? = nil
        if let rawDirs = m.emptyDirs {
            var cleanDirs: [String] = []
            cleanDirs.reserveCapacity(rawDirs.count)
            var skippedCount = 0
            for d in rawDirs {
                if let normD = sanitizeRelativePath(d) {
                    cleanDirs.append(normD)
                } else {
                    skippedCount += 1
                }
            }
            if skippedCount > 0 {
                log("OSTRZEŻENIE: Pominięto \(skippedCount) nieprawidłowych wpisów w emptyDirs manifestu.")
            }
            normalizedDirs = cleanDirs
        }

        return FileManifestJSON(emptyDirs: normalizedDirs, files: normalizedFiles)
    }

    private func fetchGzipManifest(from urlStr: String, expectedSha256: String?, allowWhenCancelled: Bool = false) throws -> FileManifestJSON {
        let url = try validatedHTTPSURL(urlStr)
        let gzData = try fetchWithRetry(url: url, allowWhenCancelled: allowWhenCancelled)
        if let exp = expectedSha256, !exp.isEmpty {
            let actual = sha256Data(gzData)
            if actual.lowercased() != exp.lowercased() {
                throw NSError(domain: "SHA256", code: -2, userInfo: [NSLocalizedDescriptionKey: "Niezgodny SHA-256 dla .files.gz"])
            }
        } else {
            log("Manifest bez SHA-256 — brak weryfikacji integralności")
        }

        let jsonData = try gunzipInMemory(gzData)
        let decoded = try JSONDecoder().decode(FileManifestJSON.self, from: jsonData)
        return try normalizeManifest(decoded)
    }

    // MARK: - Filtry ochrony plikow

    private func shouldSkipEntry(_ entry: RemoteFileEntry, destRoot: URL) -> Bool {
        let rel = entry.p
        let comps = rel.split(separator: "/").map(String.init)
        if comps.contains(where: { $0.lowercased().hasSuffix(".app") }) { return true }
        let ext = URL(fileURLWithPath: rel).pathExtension.lowercased()
        if ["exe", "dll", "lnk", "pdb"].contains(ext) { return true }

        let dst = destRoot.appendingPathComponent(rel)
        guard FileManager.default.fileExists(atPath: dst.path) else {
            return false
        }

        for pat in ProtectionRuleSet.builtInDefaults.doNotModify {
            if matchesProtectionGlob(rel, pattern: pat) {
                return true
            }
        }
        let userRules = currentLocalProtection()
        for pat in userRules.doNotModify {
            if matchesProtectionGlob(rel, pattern: pat) {
                return true
            }
        }
        return false
    }

    private func computeNeededEntries(manifest: FileManifestJSON, destRoot: URL, checkCancellation: Bool = true) -> [RemoteFileEntry] {
        let files = manifest.files
        let count = files.count
        if count == 0 { return [] }

        let neededFlags = UnsafeMutablePointer<UInt8>.allocate(capacity: count)
        neededFlags.initialize(repeating: 0, count: count)
        defer { neededFlags.deallocate() }

        let rootPath = destRoot.path
        DispatchQueue.concurrentPerform(iterations: count) { i in
            if checkCancellation && self.isCancelled() { return }
            let entry = files[i]
            if self.shouldSkipEntry(entry, destRoot: destRoot) { return }
            let fullPath = rootPath + "/" + entry.p
            var st = stat()
            if stat(fullPath, &st) != 0 {
                neededFlags[i] = 1
                return
            }
            if (st.st_mode & S_IFMT) != S_IFREG {
                neededFlags[i] = 1
                return
            }
            if st.st_size != Int64(entry.s) {
                neededFlags[i] = 1
                return
            }
            let dstURL = URL(fileURLWithPath: fullPath)
            if let h = try? sha256File(at: dstURL), h.lowercased() == entry.h.lowercased() {
                return
            }
            neededFlags[i] = 1
        }

        if checkCancellation && isCancelled() {
            return []
        }

        var needed: [RemoteFileEntry] = []
        needed.reserveCapacity(count / 4)
        for i in 0..<count where neededFlags[i] != 0 {
            needed.append(files[i])
        }
        return needed
    }

    // MARK: - Generacje odswiezania i odswiezanie

    private func nextRefreshGeneration(for profileId: String) -> UInt64 {
        generationLock.lock()
        defer { generationLock.unlock() }
        let next = (refreshGeneration[profileId] ?? 0) &+ 1
        refreshGeneration[profileId] = next
        return next
    }

    private func isCurrentRefreshGeneration(_ gen: UInt64, for profileId: String) -> Bool {
        generationLock.lock()
        defer { generationLock.unlock() }
        return refreshGeneration[profileId] == gen
    }

    private func invalidateRefreshGeneration(for profileId: String) {
        generationLock.lock()
        refreshGeneration[profileId] = (refreshGeneration[profileId] ?? 0) &+ 1
        generationLock.unlock()
    }

    func refreshAll() {
        for p in profiles {
            refresh(profile: p)
        }
    }

    private func refresh(profile p: ServerProfile) {
        let startedAt = Date()
        let gen = nextRefreshGeneration(for: p.id)

        DispatchQueue.main.async {
            guard self.isCurrentRefreshGeneration(gen, for: p.id) else { return }
            var st = self.states[p.id] ?? ServerRuntimeState()
            st.isChecking = true
            st.errorText = nil
            self.states[p.id] = st
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let finishWithMinDelay: (@escaping () -> Void) -> Void = { block in
                let elapsed = Date().timeIntervalSince(startedAt)
                let delay = max(0, Tuning.minRefreshDelay - elapsed)
                let guardedBlock = {
                    guard self.isCurrentRefreshGeneration(gen, for: p.id) else { return }
                    block()
                }
                if delay > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: guardedBlock)
                } else {
                    DispatchQueue.main.async(execute: guardedBlock)
                }
            }

            let fm = FileManager.default
            let local = self.loadLocalState(for: p)
            let curFolder = self.folderURL(for: p)
            let hasApp = fm.fileExists(atPath: curFolder.appendingPathComponent(p.appName).path)
            let hasInit = fm.fileExists(atPath: curFolder.appendingPathComponent("init.lua").path)

            DispatchQueue.main.async {
                guard self.isCurrentRefreshGeneration(gen, for: p.id) else { return }
                var st = self.states[p.id] ?? ServerRuntimeState()
                st.localVersion = local.version
                st.lastUpdatedText = local.updatedAt
                st.hasAppBundle = hasApp
                st.hasClientFiles = hasInit
                self.states[p.id] = st
            }

            guard let url = try? self.validatedHTTPSURL(p.launcherJsonURL) else {
                self.log("BLAD (\(p.title)): Bledny URL")
                finishWithMinDelay {
                    self.states[p.id]?.isChecking = false
                    self.states[p.id]?.errorText = "Błąd sieci"
                }
                return
            }

            do {
                let data = try self.fetchWithRetry(url: url, allowWhenCancelled: true)
                let decoded = try JSONDecoder().decode(LauncherConfigJSON.self, from: data)
                let otc = decoded.otclient
                let folderName = self.sanitizeFolderName(otc.folder, fallback: p.defaultFolderName)
                let destRoot = URL(fileURLWithPath: self.baseDir).appendingPathComponent(folderName)
                let hasFiles = fm.fileExists(atPath: destRoot.appendingPathComponent("init.lua").path)
                let hasBundle = fm.fileExists(atPath: destRoot.appendingPathComponent(p.appName).path)

                var manifest: FileManifestJSON? = nil
                var deltaCount = 0
                var deltaBytes: Int64 = 0
                var exeChanged = false

                if let fUrl = otc.filesUrl {
                    do {
                        let m = try self.fetchGzipManifest(from: fUrl, expectedSha256: otc.filesSha256, allowWhenCancelled: true)
                        manifest = m

                        if let exeName = otc.executable,
                           let exeEntry = m.files.first(where: { $0.p.lowercased() == exeName.lowercased() }) {
                            let meta = self.readMacMeta()
                            if let prev = meta.exeSha256[p.id], prev.lowercased() != exeEntry.h.lowercased() {
                                exeChanged = true
                            }
                        }

                        if !hasFiles {
                            let allNonExe = m.files.filter { !self.shouldSkipEntry($0, destRoot: destRoot) }
                            deltaCount = allNonExe.count
                            deltaBytes = allNonExe.reduce(0) { $0 + Int64($1.c) }
                        } else if local.version != otc.version {
                            let diff = self.computeNeededEntries(manifest: m, destRoot: destRoot, checkCancellation: false)
                            deltaCount = diff.count
                            deltaBytes = diff.reduce(0) { $0 + Int64($1.c) }
                        }
                    } catch {
                        self.log("OSTRZEŻENIE manifestu (\(p.title)): \(error.localizedDescription)")
                    }
                }

                finishWithMinDelay {
                    var st = self.states[p.id] ?? ServerRuntimeState()
                    st.remoteConfig = otc
                    st.remoteManifest = manifest
                    st.localVersion = local.version
                    st.lastUpdatedText = local.updatedAt
                    st.hasClientFiles = hasFiles
                    st.hasAppBundle = hasBundle
                    st.deltaFilesCount = deltaCount
                    st.deltaDownloadBytes = deltaBytes
                    st.cppExeChangedWarning = exeChanged
                    st.isChecking = false
                    st.errorText = nil
                    self.states[p.id] = st
                }

                if deltaCount > 0 {
                    self.log("\(p.title): v\(otc.version) • do pobrania \(deltaCount) plikow (\(formatBytes(deltaBytes)))")
                } else {
                    self.log("\(p.title): aktualny (v\(otc.version), calosc ~\(otc.sizeMb ?? 0) MB)")
                }
            } catch {
                self.log("BLAD (\(p.title)): \(error.localizedDescription)")
                finishWithMinDelay {
                    self.states[p.id]?.isChecking = false
                    self.states[p.id]?.errorText = "Błąd sieci"
                }
            }
        }
    }

    // MARK: - Strumieniowe pobieranie duzych plikow (> 8 MB)

    private func downloadLargeEntry(
        _ entry: RemoteFileEntry,
        cdnURL: URL,
        zipURL: URL,
        destRoot: URL,
        accumulator: ProgressAccumulator
    ) throws {
        let fm = FileManager.default
        let dstURL = destRoot.appendingPathComponent(entry.p)
        guard isInside(dstURL, root: destRoot) else {
            throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Ścieżka poza katalogiem docelowym: \(entry.p)"])
        }
        let parentURL = dstURL.deletingLastPathComponent()
        if parentURL.standardizedFileURL.path != destRoot.standardizedFileURL.path {
            guard isInside(parentURL, root: destRoot) else {
                throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Katalog poza katalogiem docelowym: \(entry.p)"])
            }
            try fm.createDirectory(at: parentURL, withIntermediateDirectories: true)
        }

        let tmpURL = parentURL.appendingPathComponent(".\(dstURL.lastPathComponent).tmp-\(UUID().uuidString)")
        guard isInside(tmpURL, root: destRoot) else {
            throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Plik tymczasowy poza katalogiem docelowym: \(entry.p)"])
        }
        defer { try? fm.removeItem(at: tmpURL) }

        guard fm.createFile(atPath: tmpURL.path, contents: nil) else {
            throw NSError(domain: "IO", code: -8, userInfo: [NSLocalizedDescriptionKey: "Nie można utworzyć pliku tymczasowego dla \(entry.p)"])
        }

        let totalCompressed = Int64(entry.c)

        if entry.m == 0 {
            let outHandle = try FileHandle(forWritingTo: tmpURL)
            var closed = false
            defer { if !closed { try? outHandle.close() } }

            var offset: Int64 = 0
            while offset < totalCompressed {
                if isCancelled() { throw URLError(.cancelled) }
                let chunkLen = min(Tuning.batchMaxSizeBytes, totalCompressed - offset)
                let start = entry.o + offset
                let end = start + chunkLen - 1
                let chunk = try fetchWithRetry(
                    url: cdnURL,
                    resolveSourceURL: zipURL,
                    range: (start, end),
                    maxBytes: chunkLen,
                    onBytesReceived: { delta in accumulator.addBytes(delta) }
                )
                guard Int64(chunk.count) == chunkLen else {
                    throw NSError(domain: "RANGE", code: -3, userInfo: [NSLocalizedDescriptionKey: "Otrzymano \(chunk.count) B zamiast \(chunkLen) B"])
                }
                try outHandle.write(contentsOf: chunk)
                offset += chunkLen
            }
            try outHandle.close()
            closed = true
        } else if entry.m == 8 {
            let outHandle = try FileHandle(forWritingTo: tmpURL)
            var closed = false
            defer { if !closed { try? outHandle.close() } }

            let streamPtr = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
            memset(streamPtr, 0, MemoryLayout<compression_stream>.stride)
            defer { streamPtr.deallocate() }

            guard compression_stream_init(streamPtr, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
                throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Nie udało się zainicjować dekompresora dla \(entry.p)"])
            }
            defer { compression_stream_destroy(streamPtr) }

            let outBufSize = Tuning.streamDecodeBufferSize
            let outBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: outBufSize)
            defer { outBuf.deallocate() }

            var totalWritten: Int64 = 0
            var offset: Int64 = 0
            var reachedEnd = false

            while offset < totalCompressed {
                if isCancelled() { throw URLError(.cancelled) }
                let chunkLen = min(Tuning.batchMaxSizeBytes, totalCompressed - offset)
                let start = entry.o + offset
                let end = start + chunkLen - 1
                let isLast = (offset + chunkLen >= totalCompressed)

                let chunk = try fetchWithRetry(
                    url: cdnURL,
                    resolveSourceURL: zipURL,
                    range: (start, end),
                    maxBytes: chunkLen,
                    onBytesReceived: { delta in accumulator.addBytes(delta) }
                )
                guard Int64(chunk.count) == chunkLen else {
                    throw NSError(domain: "RANGE", code: -3, userInfo: [NSLocalizedDescriptionKey: "Otrzymano \(chunk.count) B zamiast \(chunkLen) B"])
                }

                let flags: Int32 = isLast ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
                try chunk.withUnsafeBytes { rawBuf in
                    guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return }
                    streamPtr.pointee.src_ptr = base
                    streamPtr.pointee.src_size = chunk.count

                    while true {
                        streamPtr.pointee.dst_ptr = outBuf
                        streamPtr.pointee.dst_size = outBufSize
                        let status = compression_stream_process(streamPtr, flags)
                        let produced = outBufSize - streamPtr.pointee.dst_size
                        if produced > 0 {
                            totalWritten += Int64(produced)
                            if totalWritten > Int64(entry.s) {
                                throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Błąd dekompresji \(entry.p)"])
                            }
                            let outSlice = Data(bytesNoCopy: outBuf, count: produced, deallocator: .none)
                            try outHandle.write(contentsOf: outSlice)
                        }
                        if status == COMPRESSION_STATUS_ERROR {
                            throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Błąd dekompresji \(entry.p)"])
                        }
                        if status == COMPRESSION_STATUS_END {
                            reachedEnd = true
                            break
                        }
                        if !isLast && streamPtr.pointee.src_size == 0 && streamPtr.pointee.dst_size > 0 {
                            break
                        }
                        if isLast && streamPtr.pointee.src_size == 0 && produced == 0 {
                            throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Niekompletny strumień DEFLATE dla \(entry.p)"])
                        }
                    }
                }
                offset += chunkLen
            }

            try outHandle.close()
            closed = true

            guard reachedEnd && totalWritten == Int64(entry.s) else {
                throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Niezgodny rozmiar po dekompresji \(entry.p)"])
            }
        } else {
            throw NSError(domain: "METHOD", code: entry.m, userInfo: [NSLocalizedDescriptionKey: "Nieobsługiwana metoda kompresji \(entry.m)"])
        }

        if isCancelled() { throw URLError(.cancelled) }
        let hash = try sha256File(at: tmpURL)
        guard hash.lowercased() == entry.h.lowercased() else {
            throw NSError(domain: "SHA256", code: -6, userInfo: [NSLocalizedDescriptionKey: "Zły SHA-256 dla \(entry.p)"])
        }

        if fm.fileExists(atPath: dstURL.path) {
            _ = try fm.replaceItemAt(dstURL, withItemAt: tmpURL)
        } else {
            try fm.moveItem(at: tmpURL, to: dstURL)
        }
        accumulator.incrementWrittenFiles()
    }

    // MARK: - Delta-Update HTTP Range + animacja zakonczenia

    func updateFiles(for p: ServerProfile) {
        guard !isBusy else {
            log("Inna operacja w toku — spróbuj ponownie za chwilę.")
            return
        }
        guard isBaseDirWritable() else {
            log("BŁĄD: Brak praw zapisu w katalogu launchera (\(baseDir)). Przenieś launcher i uruchom xattr -cr.")
            return
        }
        guard let otc = states[p.id]?.remoteConfig else {
            log("Brak danych manifestu dla \(p.title) — kliknij Odśwież.")
            return
        }
        let zipURL: URL
        do {
            zipURL = try validatedHTTPSURL(otc.url)
        } catch {
            log("Bledny URL dla \(p.title) — kliknij Odśwież.")
            return
        }

        let cachedManifest = states[p.id]?.remoteManifest
        resetCancelState()

        isBusy = true
        activeBusyProfileId = p.id
        recentlyCompletedId = nil
        progressValue = 0
        downloadBytesDone = 0
        downloadBytesTotal = 0
        downloadSpeedMBps = 0
        progressLabel = "Analiza różnic (.files.gz)..."

        DispatchQueue.global(qos: .userInitiated).async {
            var completedSuccess = false
            defer {
                self.resetCancelState()
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.activeBusyProfileId = nil
                    self.progressValue = 0
                    self.downloadBytesDone = 0
                    self.downloadBytesTotal = 0
                    self.downloadSpeedMBps = 0
                    self.progressLabel = ""
                    if completedSuccess {
                        self.recentlyCompletedId = p.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + Tuning.completedBannerDuration) {
                            if self.recentlyCompletedId == p.id {
                                self.recentlyCompletedId = nil
                            }
                        }
                    }
                }
            }

            let fm = FileManager.default
            let destRoot = self.folderURL(for: p)
            do {
                try fm.createDirectory(at: destRoot, withIntermediateDirectories: true)
            } catch {
                self.log("BŁĄD tworzenia katalogu \(destRoot.lastPathComponent): \(error.localizedDescription)")
                return
            }

            do {
                let manifest: FileManifestJSON
                if let cached = cachedManifest {
                    manifest = cached
                } else if let fUrl = otc.filesUrl {
                    manifest = try self.fetchGzipManifest(from: fUrl, expectedSha256: otc.filesSha256, allowWhenCancelled: false)
                } else {
                    throw NSError(domain: "MANIFEST", code: -1, userInfo: [NSLocalizedDescriptionKey: "Brak filesUrl w launcher.json"])
                }

                if self.isCancelled() {
                    self.log("Aktualizacja \(p.title) została anulowana.")
                    return
                }

                var exeChanged = false
                if let exeName = otc.executable,
                   let exeEntry = manifest.files.first(where: { $0.p.lowercased() == exeName.lowercased() }) {
                    self.updateMeta { meta in
                        if let prev = meta.exeSha256[p.id], prev.lowercased() != exeEntry.h.lowercased() {
                            exeChanged = true
                        }
                        meta.exeSha256[p.id] = exeEntry.h
                    }
                    if exeChanged {
                        self.log("⚠️ WATCHDOG C++ (\(p.title)): Admin zaktualizował \(exeName)!")
                    }
                }

                DispatchQueue.main.async { self.progressLabel = "Sprawdzanie sum SHA-256 na dysku..." }
                let needed = self.computeNeededEntries(manifest: manifest, destRoot: destRoot, checkCancellation: true)

                if self.isCancelled() {
                    self.log("Aktualizacja \(p.title) została anulowana.")
                    return
                }

                if let dirs = manifest.emptyDirs {
                    for d in dirs {
                        let dirURL = destRoot.appendingPathComponent(d)
                        guard isInside(dirURL, root: destRoot) else {
                            throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Katalog poza katalogiem docelowym: \(d)"])
                        }
                        try fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
                    }
                }

                let emptyEntries = needed.filter { $0.s == 0 }
                let nonEmptyEntries = needed.filter { $0.s > 0 }

                var emptyWritten = 0
                for entry in emptyEntries {
                    if self.isCancelled() {
                        self.log("Aktualizacja \(p.title) została anulowana.")
                        return
                    }
                    guard entry.h.lowercased() == Tuning.emptySHA256 else {
                        throw NSError(domain: "SHA256", code: -6, userInfo: [NSLocalizedDescriptionKey: "Zły SHA-256 dla \(entry.p)"])
                    }
                    let dstURL = destRoot.appendingPathComponent(entry.p)
                    guard isInside(dstURL, root: destRoot) else {
                        throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Ścieżka poza katalogiem docelowym: \(entry.p)"])
                    }
                    let parentURL = dstURL.deletingLastPathComponent()
                    if parentURL.standardizedFileURL.path != destRoot.standardizedFileURL.path {
                        guard isInside(parentURL, root: destRoot) else {
                            throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Katalog poza katalogiem docelowym: \(entry.p)"])
                        }
                        try fm.createDirectory(at: parentURL, withIntermediateDirectories: true)
                    }
                    try Data().write(to: dstURL, options: .atomic)
                    emptyWritten += 1
                }

                if needed.isEmpty {
                    self.log("\(p.title): Wszystkie pliki są identyczne z wersją \(otc.version) (0 B do pobrania).")
                } else if nonEmptyEntries.isEmpty {
                    self.appendUpdateLog("MAC DELTA \(p.id) \(otc.version): zmienione \(emptyWritten), pobrane \(formatBytes(0))")
                    self.log("SUKCES (\(p.title) v\(otc.version)): pobrano \(formatBytes(0)) (\(emptyWritten) plików).")
                } else {
                    let sorted = nonEmptyEntries.sorted { $0.o < $1.o }
                    let totalCompressed: Int64 = sorted.reduce(0) { $0 + Int64($1.c) }
                    self.log("\(p.title): Pobieranie delty — \(needed.count) plików (\(formatBytes(totalCompressed)))...")

                    var batches: [RangeBatch] = []
                    var largeEntries: [RemoteFileEntry] = []

                    for e in sorted {
                        if Int64(e.c) > Tuning.batchMaxSizeBytes {
                            largeEntries.append(e)
                            continue
                        }
                        let eEnd = e.o + Int64(e.c) - 1
                        if var last = batches.last,
                           e.o >= last.end,
                           (e.o - last.end) <= Tuning.batchMaxGapBytes,
                           (eEnd - last.start + 1) <= Tuning.batchMaxSizeBytes {
                            last.end = max(last.end, eEnd)
                            last.entries.append(e)
                            batches[batches.count - 1] = last
                        } else {
                            batches.append(RangeBatch(start: e.o, end: eEnd, entries: [e]))
                        }
                    }

                    let totalBatchBytes: Int64 = batches.reduce(0) { $0 + ($1.end - $1.start + 1) }
                    let totalLargeBytes: Int64 = largeEntries.reduce(0) { $0 + Int64($1.c) }
                    let totalDownloadBytes = totalBatchBytes + totalLargeBytes
                    let totalRequestCount = batches.count + largeEntries.reduce(0) { acc, e in
                        acc + Int((Int64(e.c) + Tuning.batchMaxSizeBytes - 1) / Tuning.batchMaxSizeBytes)
                    }
                    self.log("\(p.title): Zoptymalizowano do \(totalRequestCount) zapytań HTTP Range (\(formatBytes(totalDownloadBytes))).")

                    DispatchQueue.main.async {
                        self.downloadBytesTotal = totalDownloadBytes
                        self.downloadBytesDone = 0
                        self.progressLabel = "Łączenie z serwerem plików..."
                    }
                    let cdnURL = self.httpClient.resolve(zipURL)
                    if self.isCancelled() {
                        self.log("Aktualizacja \(p.title) została anulowana.")
                        return
                    }

                    let accumulator = ProgressAccumulator(
                        totalBytes: totalDownloadBytes,
                        totalFiles: needed.count,
                        initialWrittenFiles: emptyWritten,
                        startTime: Date()
                    ) { frac, curB, totB, speed, label in
                        DispatchQueue.main.async {
                            self.progressValue = frac
                            self.downloadBytesDone = curB
                            self.downloadBytesTotal = totB
                            self.downloadSpeedMBps = speed
                            self.progressLabel = label
                        }
                    }

                    let sem = DispatchSemaphore(value: Tuning.maxConcurrentDownloads)
                    let group = DispatchGroup()

                    for batch in batches {
                        if self.isCancelled() || accumulator.hasError() { break }

                        sem.wait()
                        group.enter()
                        DispatchQueue.global(qos: .userInitiated).async {
                            defer {
                                sem.signal()
                                group.leave()
                            }
                            if self.isCancelled() || accumulator.hasError() { return }

                            do {
                                let expectedLen64 = batch.end - batch.start + 1
                                let batchData = try self.fetchWithRetry(
                                    url: cdnURL,
                                    resolveSourceURL: zipURL,
                                    range: (batch.start, batch.end),
                                    maxBytes: expectedLen64,
                                    onBytesReceived: { delta in accumulator.addBytes(delta) }
                                )

                                let expectedLen = Int(expectedLen64)
                                guard batchData.count == expectedLen else {
                                    throw NSError(domain: "RANGE", code: -3, userInfo: [
                                        NSLocalizedDescriptionKey: "Otrzymano \(batchData.count) B zamiast \(expectedLen) B"
                                    ])
                                }

                                for entry in batch.entries {
                                    if self.isCancelled() { return }
                                    let relStart = Int(entry.o - batch.start)
                                    let relEnd = relStart + entry.c
                                    guard relStart >= 0 && relEnd >= relStart && relEnd <= batchData.count else {
                                        throw NSError(domain: "SLICE", code: -4, userInfo: [NSLocalizedDescriptionKey: "Błędny offset dla \(entry.p)"])
                                    }
                                    let slice = batchData.subdata(in: relStart..<relEnd)
                                    let rawData: Data
                                    if entry.m == 0 {
                                        rawData = slice
                                    } else if entry.m == 8 {
                                        guard let inflated = inflateRawDeflate(slice, expectedSize: entry.s) else {
                                            throw NSError(domain: "DEFLATE", code: -5, userInfo: [NSLocalizedDescriptionKey: "Błąd dekompresji \(entry.p)"])
                                        }
                                        rawData = inflated
                                    } else {
                                        throw NSError(domain: "METHOD", code: entry.m, userInfo: [NSLocalizedDescriptionKey: "Nieobsługiwana metoda kompresji \(entry.m)"])
                                    }

                                    let hash = sha256Data(rawData)
                                    guard hash.lowercased() == entry.h.lowercased() else {
                                        throw NSError(domain: "SHA256", code: -6, userInfo: [NSLocalizedDescriptionKey: "Zły SHA-256 dla \(entry.p)"])
                                    }

                                    let dstURL = destRoot.appendingPathComponent(entry.p)
                                    guard isInside(dstURL, root: destRoot) else {
                                        throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Ścieżka poza katalogiem docelowym: \(entry.p)"])
                                    }
                                    let parentURL = dstURL.deletingLastPathComponent()
                                    if parentURL.standardizedFileURL.path != destRoot.standardizedFileURL.path {
                                        guard isInside(parentURL, root: destRoot) else {
                                            throw NSError(domain: "PATH", code: -7, userInfo: [NSLocalizedDescriptionKey: "Katalog poza katalogiem docelowym: \(entry.p)"])
                                        }
                                        try fm.createDirectory(at: parentURL, withIntermediateDirectories: true)
                                    }
                                    try rawData.write(to: dstURL, options: .atomic)

                                    accumulator.incrementWrittenFiles()
                                }
                            } catch {
                                accumulator.recordError(error)
                            }
                        }
                    }

                    for largeEntry in largeEntries {
                        if self.isCancelled() || accumulator.hasError() { break }

                        sem.wait()
                        group.enter()
                        DispatchQueue.global(qos: .userInitiated).async {
                            defer {
                                sem.signal()
                                group.leave()
                            }
                            if self.isCancelled() || accumulator.hasError() { return }

                            do {
                                try self.downloadLargeEntry(
                                    largeEntry,
                                    cdnURL: cdnURL,
                                    zipURL: zipURL,
                                    destRoot: destRoot,
                                    accumulator: accumulator
                                )
                            } catch {
                                accumulator.recordError(error)
                            }
                        }
                    }

                    group.wait()

                    if self.isCancelled() {
                        self.log("Aktualizacja \(p.title) została anulowana.")
                        return
                    }
                    if let err = accumulator.getError() {
                        throw err
                    }

                    accumulator.publishFinal()
                    let writtenFiles = accumulator.currentWrittenFiles()
                    self.appendUpdateLog("MAC DELTA \(p.id) \(otc.version): zmienione \(writtenFiles), pobrane \(formatBytes(totalDownloadBytes))")
                    self.log("SUKCES (\(p.title) v\(otc.version)): pobrano \(formatBytes(totalDownloadBytes)) (\(writtenFiles) plików).")
                }

                if self.isCancelled() {
                    self.log("Aktualizacja \(p.title) została anulowana.")
                    return
                }

                DispatchQueue.main.async {
                    self.downloadBytesTotal = 0
                    self.progressValue = 0.96
                    self.progressLabel = "Weryfikacja i przygotowanie \(p.appName)..."
                }
                _ = self.ensureHealthyApp(for: p, rebuildLog: "Przebudowa i podpis \(p.appName) po aktualizacji...")

                if self.isCancelled() {
                    self.log("Aktualizacja \(p.title) została anulowana.")
                    return
                }

                self.writeRuntimeOptionsConfig(for: p)
                self.applyRuntimeClientIcon(for: p)
                self.saveLocalVersion(otc.version, for: p)
                let updated = self.loadLocalState(for: p)
                self.invalidateRefreshGeneration(for: p.id)

                completedSuccess = true
                let hasAppNow = fm.fileExists(atPath: self.appURL(for: p).path)
                DispatchQueue.main.async {
                    var st = self.states[p.id] ?? ServerRuntimeState()
                    st.localVersion = otc.version
                    st.lastUpdatedText = updated.updatedAt
                    st.hasClientFiles = true
                    st.hasAppBundle = hasAppNow
                    st.deltaFilesCount = 0
                    st.deltaDownloadBytes = 0
                    st.cppExeChangedWarning = exeChanged
                    self.states[p.id] = st
                }
            } catch {
                if self.isCancelled() {
                    self.log("Aktualizacja \(p.title) została anulowana.")
                } else {
                    self.log("BŁĄD aktualizacji \(p.title): \(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: - Sync C++ Build

    func syncBuild(for p: ServerProfile, runNinjaIfDev: Bool = true, completion: (() -> Void)? = nil) {
        guard !isBusy else {
            log("Inna operacja w toku — spróbuj ponownie za chwilę.")
            return
        }
        guard isBaseDirWritable() else {
            log("BŁĄD: Brak praw zapisu w katalogu launchera (\(baseDir)). Przenieś launcher i uruchom xattr -cr.")
            return
        }

        resetCancelState()

        isBusy = true
        activeBusyProfileId = p.id
        downloadBytesTotal = 0
        progressValue = 0.35
        progressLabel = isDevEnvironment && runNinjaIfDev
            ? "Kompilacja C++ (ninja) i sync \(p.appName)..."
            : "Przebudowa \(p.appName) z szablonu..."

        DispatchQueue.global(qos: .userInitiated).async {
            let ok = self.syncBuildBlocking(for: p, runNinjaIfDev: runNinjaIfDev)
            let hasAppNow = FileManager.default.fileExists(atPath: self.appURL(for: p).path)
            self.resetCancelState()
            DispatchQueue.main.async {
                self.isBusy = false
                self.activeBusyProfileId = nil
                self.progressValue = 0
                self.progressLabel = ""
                self.states[p.id]?.hasAppBundle = hasAppNow
                if ok { completion?() }
            }
        }
    }

    @discardableResult
    private func syncBuildBlocking(for p: ServerProfile, runNinjaIfDev: Bool) -> Bool {
        buildLock.lock()
        defer { buildLock.unlock() }

        let fm = FileManager.default
        let targetDir = folderURL(for: p)
        let targetApp = appURL(for: p)

        if isCancelled() { return false }

        if runNinjaIfDev && isDevEnvironment {
            let ninjaCandidates = ["/opt/homebrew/bin/ninja", "/usr/local/bin/ninja", "/usr/bin/ninja"]
            if let ninjaBin = ninjaCandidates.first(where: { fm.isExecutableFile(atPath: $0) }) {
                log("DEV: Uruchamiam \(ninjaBin) -C \(devBuildDir)...")
                let (nCode, nOut) = runShell([ninjaBin, "-C", devBuildDir], timeout: Tuning.ninjaShellTimeout)
                if nCode != 0 {
                    log("BŁĄD ninja: \(nOut.suffix(300))")
                    return false
                }
                if isCancelled() { return false }

                if let resURL = Bundle.main.resourceURL, fm.fileExists(atPath: devAppSrc) {
                    let zipDst = resURL.appendingPathComponent("OTClientTemplate.app.zip")
                    let zipTmp = resURL.appendingPathComponent(".OTClientTemplate.app.zip.tmp-\(UUID().uuidString)")
                    defer { try? fm.removeItem(at: zipTmp) }
                    let (dCode, dOut) = runShell(
                        ["/usr/bin/ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", devAppSrc, zipTmp.path],
                        timeout: Tuning.dittoShellTimeout
                    )
                    if dCode == 0 && fm.fileExists(atPath: zipTmp.path) {
                        do {
                            if fm.fileExists(atPath: zipDst.path) {
                                _ = try fm.replaceItemAt(zipDst, withItemAt: zipTmp)
                            } else {
                                try fm.moveItem(at: zipTmp, to: zipDst)
                            }
                            log("DEV: Zaktualizowano wbudowany szablon OTClientTemplate.app.zip")
                        } catch {
                            log("BŁĄD DEV podmiany OTClientTemplate.app.zip: \(error.localizedDescription)")
                        }
                    } else {
                        log("BŁĄD DEV pakowania OTClientTemplate.app.zip: \(dOut)")
                    }
                }
            }
        }

        if isCancelled() { return false }

        do {
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
        } catch {
            log("BŁĄD tworzenia katalogu docelowego \(targetDir.lastPathComponent): \(error.localizedDescription)")
            return false
        }

        if let staleItems = try? fm.contentsOfDirectory(atPath: targetDir.path) {
            for item in staleItems where item.hasPrefix(".xxxots_stage_") || (item.hasPrefix(".") && item.contains(".replaced-")) {
                try? fm.removeItem(at: targetDir.appendingPathComponent(item))
            }
        }

        let stageDir = targetDir.appendingPathComponent(".xxxots_stage_\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
        } catch {
            log("BŁĄD tworzenia katalogu staging \(stageDir.lastPathComponent): \(error.localizedDescription)")
            return false
        }
        defer { try? fm.removeItem(at: stageDir) }

        let stagedApp = stageDir.appendingPathComponent("OTClient.app")

        if let zipURL = embeddedZipURL {
            let (uCode, uOut) = runShell(
                ["/usr/bin/ditto", "-x", "-k", zipURL.path, stageDir.path],
                timeout: Tuning.dittoShellTimeout
            )
            guard uCode == 0, fm.fileExists(atPath: stagedApp.path) else {
                log("BŁĄD rozpakowania OTClientTemplate.app.zip: \(uOut)")
                return false
            }
        } else if let embApp = embeddedAppURL {
            let (cpCode, cpOut) = runShell(
                ["/bin/cp", "-R", embApp.path, stagedApp.path],
                timeout: Tuning.dittoShellTimeout
            )
            guard cpCode == 0 else {
                log("BŁĄD kopiowania wbudowanego .app: \(cpOut)")
                return false
            }
        } else if fm.fileExists(atPath: devAppSrc) {
            let (cpCode, cpOut) = runShell(
                ["/bin/cp", "-R", devAppSrc, stagedApp.path],
                timeout: Tuning.dittoShellTimeout
            )
            guard cpCode == 0 else {
                log("BŁĄD kopiowania DEV .app: \(cpOut)")
                return false
            }
        } else {
            log("BŁĄD: Brak szablonu OTClientTemplate.app.zip w paczce launchera!")
            return false
        }

        if isCancelled() { return false }

        var appliedIcon = false
        let iconResName = p.isUltra ? "icon_ultra.icns" : "icon_long.icns"
        if let resPath = Bundle.main.resourcePath {
            let srcIcns = "\(resPath)/\(iconResName)"
            if fm.fileExists(atPath: srcIcns) {
                let targetRes = stagedApp.appendingPathComponent("Contents/Resources")
                do {
                    try fm.createDirectory(at: targetRes, withIntermediateDirectories: true)
                    let dstIcns = targetRes.appendingPathComponent("AppIcon.icns")
                    if fm.fileExists(atPath: dstIcns.path) {
                        try fm.removeItem(at: dstIcns)
                    }
                    try fm.copyItem(atPath: srcIcns, toPath: dstIcns.path)
                    if let resItems = try? fm.contentsOfDirectory(atPath: targetRes.path) {
                        for fName in resItems where fName.lowercased().hasSuffix(".icns") && fName != "AppIcon.icns" {
                            let extraIcns = targetRes.appendingPathComponent(fName)
                            try fm.removeItem(at: extraIcns)
                            try fm.copyItem(atPath: srcIcns, toPath: extraIcns.path)
                        }
                    }
                    appliedIcon = true
                } catch {
                    log("BŁĄD kopiowania ikon .icns: \(error.localizedDescription)")
                    return false
                }
            }
        }

        let plistURL = stagedApp.appendingPathComponent("Contents/Info.plist")
        do {
            let plistData = try Data(contentsOf: plistURL)
            var plistFormat = PropertyListSerialization.PropertyListFormat.xml
            guard var plistDict = try PropertyListSerialization.propertyList(
                from: plistData,
                options: [],
                format: &plistFormat
            ) as? [String: Any] else {
                log("BŁĄD odczytu Info.plist: nieprawidłowy słownik")
                return false
            }

            plistDict["CFBundleIdentifier"] = p.bundleId
            plistDict["CFBundleDisplayName"] = p.displayName
            plistDict["CFBundleName"] = p.displayName
            plistDict["LSApplicationCategoryType"] = "public.app-category.role-playing-games"
            plistDict["LSSupportsGameMode"] = true
            plistDict["GCSupportsGameMode"] = true
            plistDict["LSMinimumSystemVersion"] = "14.0"
            plistDict["NSHighResolutionCapable"] = true
            plistDict["LSMultipleInstancesProhibited"] = false
            if appliedIcon {
                plistDict["CFBundleIconFile"] = "AppIcon"
                plistDict.removeValue(forKey: "CFBundleIconName")
            }

            let outPlist = try PropertyListSerialization.data(fromPropertyList: plistDict, format: plistFormat, options: 0)
            try outPlist.write(to: plistURL, options: .atomic)
        } catch {
            log("BŁĄD modyfikacji Info.plist: \(error.localizedDescription)")
            return false
        }

        if isCancelled() { return false }

        let stagedBin = stagedApp.appendingPathComponent("Contents/MacOS/OTClient").path
        let (xCode, xOut) = runShell(["/usr/bin/xattr", "-cr", stagedApp.path])
        if xCode != 0 {
            log("BŁĄD xattr -cr: \(xOut)")
            return false
        }

        let (chCode, chOut) = runShell(["/bin/chmod", "+x", stagedBin])
        if chCode != 0 {
            log("BŁĄD chmod +x: \(chOut)")
            return false
        }

        if isCancelled() { return false }

        let (csCode, csOut) = runShell(["/usr/bin/codesign", "--force", "--deep", "--sign", "-", stagedApp.path])
        guard csCode == 0 else {
            log("BŁĄD codesign: \(csOut)")
            return false
        }

        let (vCode, vOut) = runShell(
            ["/usr/bin/codesign", "--verify", "--deep", "--strict", stagedApp.path],
            timeout: Tuning.codesignVerifyTimeout
        )
        guard vCode == 0 else {
            log("BŁĄD weryfikacji codesign: \(vOut)")
            return false
        }

        if isCancelled() { return false }

        if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
            log("Gra jest uruchomiona — pomijam podmianę .app")
            return false
        }

        let backupURL = targetDir.appendingPathComponent(".\(p.appName).replaced-\(UUID().uuidString)")
        let hadExisting = fm.fileExists(atPath: targetApp.path)
        if hadExisting {
            do {
                try fm.moveItem(at: targetApp, to: backupURL)
            } catch {
                log("BŁĄD przenoszenia istniejącej paczki \(p.appName): \(error.localizedDescription)")
                return false
            }
        }

        do {
            try fm.moveItem(at: stagedApp, to: targetApp)
        } catch {
            log("BŁĄD podmiany \(p.appName): \(error.localizedDescription)")
            if hadExisting {
                do {
                    try fm.moveItem(at: backupURL, to: targetApp)
                } catch {
                    log("BŁĄD przywracania poprzedniej paczki \(p.appName): \(error.localizedDescription)")
                }
            }
            return false
        }

        if hadExisting {
            do {
                try fm.removeItem(at: backupURL)
            } catch {
                log("OSTRZEŻENIE: nie udało się usunąć kopii zapasowej \(backupURL.lastPathComponent): \(error.localizedDescription)")
            }
        }

        for legacy in p.legacyAppNames {
            let legacyURL = targetDir.appendingPathComponent(legacy)
            if fm.fileExists(atPath: legacyURL.path) {
                do {
                    try fm.removeItem(at: legacyURL)
                } catch {
                    log("OSTRZEŻENIE: nie udało się usunąć starej paczki \(legacy): \(error.localizedDescription)")
                }
            }
        }

        let (lsCode, lsOut) = runShell([
            "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
            "-f", targetApp.path
        ])
        if lsCode != 0 {
            log("OSTRZEŻENIE lsregister: \(lsOut)")
        }

        writeRuntimeOptionsConfig(for: p)
        applyRuntimeClientIcon(for: p)

        log("OK: Gotowe \(p.displayName) (\(p.appName) • Game Mode ON • podpisano)")
        return true
    }

    // MARK: - Uruchamianie (MC + aktywne okno nad launcherem)

    private func applyRuntimeClientIcon(for p: ServerProfile) {
        guard let resPath = Bundle.main.resourcePath else { return }
        let srcName = p.isUltra ? "clienticon_ultra.png" : "clienticon_long.png"
        let srcURL = URL(fileURLWithPath: resPath).appendingPathComponent("assets/\(srcName)")
        let dstURL = folderURL(for: p).appendingPathComponent("data/images/clienticon.png")
        let dstDir = dstURL.deletingLastPathComponent()
        let fm = FileManager.default
        guard fm.fileExists(atPath: srcURL.path),
              fm.fileExists(atPath: dstDir.path) else { return }
        let tmpURL = dstDir.appendingPathComponent(".clienticon.tmp-\(UUID().uuidString).png")
        defer { try? fm.removeItem(at: tmpURL) }
        do {
            try fm.copyItem(at: srcURL, to: tmpURL)
            if fm.fileExists(atPath: dstURL.path) {
                _ = try fm.replaceItemAt(dstURL, withItemAt: tmpURL)
            } else {
                try fm.moveItem(at: tmpURL, to: dstURL)
            }
        } catch {
            log("BŁĄD kopiowania clienticon.png (\(p.title)): \(error.localizedDescription)")
        }
    }

    func launchClient(for p: ServerProfile) {
        let app = appURL(for: p)

        DispatchQueue.global(qos: .userInitiated).async {
            self.writeRuntimeOptionsConfig(for: p)
            self.applyRuntimeClientIcon(for: p)
            let healthy = self.verifyAppBundleHealth(for: p)
            DispatchQueue.main.async {
                if !healthy {
                    if self.isBusy {
                        self.log("Inna operacja w toku — spróbuj ponownie za chwilę.")
                        return
                    }
                    self.log("Wykryto brak lub nieaktualne \(p.appName) — automatyczna naprawa...")
                    self.syncBuild(for: p, runNinjaIfDev: false) {
                        self.openNewInstance(app, label: p.displayName)
                    }
                } else {
                    self.openNewInstance(app, label: p.displayName)
                }
            }
        }
    }

    private func openNewInstance(_ url: URL, label: String) {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { runningApp, error in
            if let error = error {
                self.log("BŁĄD uruchomienia \(label): \(error.localizedDescription)")
            } else {
                self.log("Uruchomiono \(label) (przenoszenie okna gry na wierzch)")
                DispatchQueue.main.async {
                    if let app = runningApp {
                        NSApp.yieldActivation(to: app)
                        app.activate()
                    }
                    NSApp.windows.forEach { $0.orderBack(nil) }

                    DispatchQueue.main.asyncAfter(deadline: .now() + Tuning.launchActivateDelay) {
                        runningApp?.activate()
                        self.updateRunningCounts()
                        if self.appOptions.autoCloseOnPlay {
                            if self.appOptions.relaunchOnClientsClosed {
                                self.spawnRelaunchWatcher()
                            }
                            NSApp.terminate(nil)
                        }
                    }
                }
            }
        }
    }

    private func spawnRelaunchWatcher() {
        let launcherAppPath = Bundle.main.bundleURL.standardizedFileURL.path
        let launcherBinPath = Bundle.main.executableURL?.standardizedFileURL.path ?? ""
        let clientBins = profiles.map {
            appURL(for: $0).appendingPathComponent("Contents/MacOS/OTClient").standardizedFileURL.path
        }
        guard !clientBins.isEmpty else { return }

        let script = #"""
trap '' HUP
LAUNCHER_APP="$1"
LAUNCHER_BIN="$2"
shift 2

i=0
while [ "$i" -lt 20 ]; do
  found=0
  for bin in "$@"; do
    if /bin/ps -ww -axo comm= | /usr/bin/grep -Fxq -- "$bin"; then
      found=1
      break
    fi
  done
  if [ "$found" -eq 1 ]; then break; fi
  /bin/sleep 0.5
  i=$((i + 1))
done

while :; do
  found=0
  for bin in "$@"; do
    if /bin/ps -ww -axo comm= | /usr/bin/grep -Fxq -- "$bin"; then
      found=1
      break
    fi
  done
  if [ "$found" -eq 0 ]; then break; fi
  /bin/sleep 1.2
done

if [ -z "$LAUNCHER_BIN" ] || ! /bin/ps -ww -axo comm= | /usr/bin/grep -Fxq -- "$LAUNCHER_BIN"; then
  /usr/bin/open -a "$LAUNCHER_APP"
fi
"""#

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", script, "xxxots_relaunch_watcher", launcherAppPath, launcherBinPath] + clientBins
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try? task.run()
    }

    func uninstallClient(for p: ServerProfile) {
        guard !isBusy else {
            log("Inna operacja w toku — spróbuj ponownie za chwilę.")
            return
        }
        guard isBaseDirWritable() else {
            log("BŁĄD: Brak praw zapisu w katalogu launchera (\(baseDir)).")
            return
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
            log("Nie można odinstalować \(p.title) — najpierw zamknij wszystkie otwarte okna gry.")
            return
        }

        isBusy = true
        activeBusyProfileId = p.id
        recentlyCompletedId = nil
        progressValue = 0.5
        downloadBytesDone = 0
        downloadBytesTotal = 0
        downloadSpeedMBps = 0
        progressLabel = "Odinstalowywanie \(p.title)..."

        let cachedManifest = states[p.id]?.remoteManifest
        DispatchQueue.global(qos: .userInitiated).async {
            self.buildLock.lock()
            defer {
                self.buildLock.unlock()
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.activeBusyProfileId = nil
                    self.progressValue = 0
                    self.progressLabel = ""
                }
            }

            let fm = FileManager.default
            let baseURL = URL(fileURLWithPath: self.baseDir)
            let dir = self.folderURL(for: p)

            guard isInside(dir, root: baseURL) else {
                self.log("BŁĄD: Nieprawidłowa ścieżka odinstalowania dla \(p.title).")
                return
            }

            if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
                self.log("Nie można odinstalować \(p.title) — gra jest nadal uruchomiona.")
                return
            }

            var removedAny = false
            if fm.fileExists(atPath: dir.path) {
                do {
                    try fm.removeItem(at: dir)
                    removedAny = true
                } catch {
                    self.log("BŁĄD usuwania folderu \(dir.lastPathComponent): \(error.localizedDescription)")
                    return
                }
            }

            let stateURL = self.stateFileURL(for: p)
            if fm.fileExists(atPath: stateURL.path) {
                do {
                    try fm.removeItem(at: stateURL)
                } catch {
                    self.log("OSTRZEŻENIE: nie udało się usunąć \(p.stateFileName): \(error.localizedDescription)")
                }
            }

            self.updateMeta { meta in
                meta.lastUpdated.removeValue(forKey: p.id)
                meta.exeSha256.removeValue(forKey: p.id)
            }

            self.invalidateRefreshGeneration(for: p.id)

            var deltaCount = 0
            var deltaBytes: Int64 = 0
            if let m = cachedManifest {
                let allNonExe = m.files.filter { !self.shouldSkipEntry($0, destRoot: dir) }
                deltaCount = allNonExe.count
                deltaBytes = allNonExe.reduce(0) { $0 + Int64($1.c) }
            }

            DispatchQueue.main.async {
                var st = self.states[p.id] ?? ServerRuntimeState()
                st.localVersion = "brak"
                st.lastUpdatedText = "—"
                st.hasClientFiles = false
                st.hasAppBundle = false
                st.deltaFilesCount = deltaCount
                st.deltaDownloadBytes = deltaBytes
                st.cppExeChangedWarning = false
                st.errorText = nil
                self.states[p.id] = st
            }

            if removedAny {
                self.log("Odinstalowano \(p.title) (usunięto \(dir.lastPathComponent)).")
            } else {
                self.log("Wyczyszczono stan \(p.title) (folder był już pusty).")
            }
        }
    }

    func fullUninstall() {
        guard !isBusy else {
            log("Inna operacja w toku — nie można rozpocząć pełnego odinstalowania.")
            return
        }
        for p in profiles {
            if !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleId).isEmpty {
                log("Nie można odinstalować — najpierw zamknij wszystkie otwarte okna \(p.title).")
                return
            }
        }

        let fm = FileManager.default
        let baseURL = URL(fileURLWithPath: baseDir).standardizedFileURL
        let homeURL = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL
        let bundleURL = Bundle.main.bundleURL.standardizedFileURL

        let forbiddenRoots: Set<String> = [
            "/",
            "/Applications",
            "/Users",
            homeURL.path,
            homeURL.appendingPathComponent("Desktop").path,
            homeURL.appendingPathComponent("Downloads").path,
            homeURL.appendingPathComponent("Documents").path,
            homeURL.appendingPathComponent("Applications").path
        ]

        var targetsToRemove: [String] = []
        let isDedicatedBaseDir = !forbiddenRoots.contains(baseURL.path) && baseURL.pathComponents.count >= 3

        if isDedicatedBaseDir {
            targetsToRemove.append(baseURL.path)
            if bundleURL.pathExtension.lowercased() == "app" && !isInside(bundleURL, root: baseURL) {
                targetsToRemove.append(bundleURL.path)
            }
        } else {
            for p in profiles {
                let dir = folderURL(for: p)
                if fm.fileExists(atPath: dir.path) {
                    targetsToRemove.append(dir.path)
                }
                let st = stateFileURL(for: p)
                if fm.fileExists(atPath: st.path) {
                    targetsToRemove.append(st.path)
                }
            }
            for extra in ["launcher_mac_options.json", "protection_rules.local.json", "mac_meta.json"] {
                let u = baseURL.appendingPathComponent(extra)
                if fm.fileExists(atPath: u.path) {
                    targetsToRemove.append(u.path)
                }
            }
            if bundleURL.pathExtension.lowercased() == "app" {
                targetsToRemove.append(bundleURL.path)
            }
        }

        guard !targetsToRemove.isEmpty else {
            log("Brak plików do usunięcia.")
            return
        }

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 2; for p in \"$@\"; do rm -rf \"$p\"; done", "_"] + targetsToRemove
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            log("Rozpoczęto pełne odinstalowanie XXXOTS Launcher — zamykanie aplikacji...")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                NSApp.terminate(nil)
            }
        } catch {
            log("BŁĄD pełnego odinstalowania: \(error.localizedDescription)")
        }
    }
}

// MARK: - Komponenty UI

struct TileInfoRow: View {
    let label: String
    let value: String
    var valueColor: Color = .white.opacity(0.92)
    var dotColor: Color? = nil
    var pulseGlow: Bool = false

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var glowOn = false
    @State private var radarWave1 = false
    @State private var radarWave2 = false

    var body: some View {
        let shouldPulse = pulseGlow && animOn
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.55))
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                if let dot = dotColor {
                    ZStack {
                        if shouldPulse {
                            // Fala radarowa 1 (ostra rozchodzaca sie obrecz)
                            Circle()
                                .stroke(dot, lineWidth: 1.5)
                                .frame(width: 7, height: 7)
                                .scaleEffect(radarWave1 ? 3.1 : 0.9)
                                .opacity(radarWave1 ? 0.0 : 0.95)

                            // Fala radarowa 2 (miekkie echo)
                            Circle()
                                .stroke(dot.opacity(0.75), lineWidth: 1.2)
                                .blur(radius: 1.2)
                                .frame(width: 7, height: 7)
                                .scaleEffect(radarWave2 ? 2.6 : 0.9)
                                .opacity(radarWave2 ? 0.0 : 0.72)

                            // Stale oddychajace jadro syreny
                            Circle()
                                .fill(dot.opacity(glowOn ? 0.72 : 0.18))
                                .frame(width: 12, height: 12)
                                .blur(radius: 2.6)
                        }
                        Circle()
                            .fill(dot)
                            .frame(width: 6.5, height: 6.5)
                            .shadow(
                                color: shouldPulse ? dot.opacity(glowOn ? 0.95 : 0.35) : .clear,
                                radius: shouldPulse ? (glowOn ? 5.5 : 2.0) : 0
                            )
                    }
                    .frame(width: 10, height: 10)
                }
                Text(value)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(valueColor)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: true, vertical: false)
                    .shadow(
                        color: shouldPulse ? valueColor.opacity(glowOn ? 0.78 : 0.16) : .clear,
                        radius: shouldPulse ? (glowOn ? 7.5 : 2.0) : 0
                    )
            }
            .id(shouldPulse)
            .onAppear {
                guard shouldPulse else {
                    glowOn = false
                    radarWave1 = false
                    radarWave2 = false
                    return
                }
                glowOn = false
                radarWave1 = false
                radarWave2 = false
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    glowOn = true
                }
                withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
                    radarWave1 = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
                    guard shouldPulse else { return }
                    withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
                        radarWave2 = true
                    }
                }
            }
        }
    }
}

private final class FastAssetCache {
    static let shared = FastAssetCache()

    private struct CacheKey: Hashable {
        let name: String
        let maxPixel: Int
    }

    private let lock = NSLock()
    private var cache: [CacheKey: NSImage] = [:]

    func image(_ name: String, maxPixel: CGFloat? = nil) -> NSImage? {
        let key = CacheKey(name: name, maxPixel: maxPixel.map { Int($0) } ?? 0)
        lock.lock()
        if let hit = cache[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        guard let raw = bundleImage(name) else { return nil }
        let out = maxPixel.map { Self.resized(raw, maxPixel: $0) } ?? raw
        lock.lock()
        cache[key] = out
        lock.unlock()
        return out
    }

    func prewarm() {
        _ = image("background.jpg", maxPixel: 1760)
        _ = image("background_ultra.jpg", maxPixel: 1760)
        _ = image("logo_long.png", maxPixel: 480) ?? image("logo.png", maxPixel: 480)
        _ = image("icon_ultra.png", maxPixel: 480) ?? image("logo_ultra.png", maxPixel: 480)
        _ = image("logo_long.png", maxPixel: 260) ?? image("logo.png", maxPixel: 260) ?? image("logo_tile.png", maxPixel: 260)
        _ = image("icon_ultra.png", maxPixel: 260) ?? image("logo_ultra.png", maxPixel: 260)
        for name in [
            "button_play.png", "button_hover_play.png",
            "button_update.png", "button_hover_update.png",
            "button_play_ultra.png", "button_hover_play_ultra.png",
            "button_update_ultra.png", "button_hover_update_ultra.png",
            "bg_button_update.png", "bg_button_update_ultra.png",
            "icon_play.png", "icon_update.png", "logo_company.png"
        ] {
            _ = image(name)
        }
    }

    private static func resized(_ img: NSImage, maxPixel: CGFloat) -> NSImage {
        let srcSize = img.size
        guard srcSize.width > 0 && srcSize.height > 0 else { return img }
        let repW = img.representations.first.map { CGFloat($0.pixelsWide) } ?? srcSize.width
        let repH = img.representations.first.map { CGFloat($0.pixelsHigh) } ?? srcSize.height
        let baseW = repW > 0 ? repW : srcSize.width
        let baseH = repH > 0 ? repH : srcSize.height
        let longest = max(baseW, baseH)
        guard longest > maxPixel else { return img }

        let scale = maxPixel / longest
        let dstW = max(1, Int((baseW * scale).rounded()))
        let dstH = max(1, Int((baseH * scale).rounded()))

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: dstW,
            pixelsHigh: dstH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return img }

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            ctx.imageInterpolation = .high
            NSGraphicsContext.current = ctx
            img.draw(
                in: NSRect(x: 0, y: 0, width: dstW, height: dstH),
                from: NSRect(origin: .zero, size: srcSize),
                operation: .copy,
                fraction: 1.0
            )
            ctx.flushGraphics()
        }
        NSGraphicsContext.restoreGraphicsState()

        let out = NSImage(size: NSSize(width: dstW, height: dstH))
        out.addRepresentation(rep)
        return out
    }
}

struct ServerTileButtonStyle: ButtonStyle {
    let isSelected: Bool
    let isHovered: Bool
    let animOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let targetScale: CGFloat = {
            guard animOn else { return 1.0 }
            if pressed {
                return isSelected ? 0.994 : 0.970
            }
            return isSelected ? 1.022 : (isHovered ? 1.004 : 0.988)
        }()

        configuration.label
            .brightness(pressed ? 0.04 : 0.0)
            .scaleEffect(targetScale)
            .animation(
                animOn
                    ? (pressed
                        ? .easeOut(duration: 0.075)
                        : .spring(response: 0.34, dampingFraction: 0.62))
                    : nil,
                value: pressed
            )
            .animation(animOn ? .spring(response: 0.36, dampingFraction: 0.62) : nil, value: isSelected)
            .animation(animOn ? .easeOut(duration: 0.16) : nil, value: isHovered)
    }
}

struct ServerTileView: View {
    let profile: ServerProfile
    let state: ServerRuntimeState
    let runningCount: Int
    let isSelected: Bool
    let onSelect: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false

    private var accentColor: Color {
        profile.isUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    private var statusInfo: (text: String, color: Color) {
        if state.isChecking { return ("Sprawdzanie...", Color.cyan) }
        if let err = state.errorText { return (err, .red) }
        if !state.hasClientFiles { return ("Do pobrania", Color.orange) }
        if state.needsUpdate {
            return ("Aktualizacja", Color.yellow)
        }
        return ("Aktualny", Color(red: 0.35, green: 0.90, blue: 0.42))
    }

    private var clientSizeText: String {
        if let mb = state.remoteConfig?.sizeMb {
            return "~\(mb) MB"
        }
        return "—"
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 10) {
                VStack(spacing: 6) {
                    if let img = profile.isUltra
                        ? (FastAssetCache.shared.image("icon_ultra.png", maxPixel: 260) ?? FastAssetCache.shared.image("logo_ultra.png", maxPixel: 260))
                        : (FastAssetCache.shared.image("logo_long.png", maxPixel: 260) ?? FastAssetCache.shared.image("logo.png", maxPixel: 260) ?? FastAssetCache.shared.image("logo_tile.png", maxPixel: 260)) {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 96, height: 96)
                            .scaleEffect(profile.isUltra ? 1.16 : 1.0)
                            .shadow(color: .black.opacity(0.65), radius: 5, y: 3)
                    }

                    Text(profile.title)
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundColor(accentColor)

                    VStack(spacing: 2) {
                        Text(profile.subtitleLine1)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(profile.subtitleLine2)
                            .font(.system(size: 10.5))
                            .foregroundColor(.white.opacity(0.55))
                    }
                }
                .padding(.top, 6)

                Rectangle()
                    .fill(Color.white.opacity(0.14))
                    .frame(height: 1)
                    .padding(.vertical, 2)

                VStack(spacing: 8) {
                    TileInfoRow(
                        label: "Status",
                        value: statusInfo.text,
                        valueColor: statusInfo.color,
                        dotColor: statusInfo.color,
                        pulseGlow: true
                    )

                    TileInfoRow(
                        label: "Wersja",
                        value: state.remoteConfig?.version ?? "—"
                    )

                    TileInfoRow(
                        label: "Rozmiar klienta",
                        value: clientSizeText
                    )

                    if state.deltaFilesCount > 0 && state.hasClientFiles {
                        TileInfoRow(
                            label: "Do pobrania",
                            value: formatBytes(state.deltaDownloadBytes),
                            valueColor: .yellow
                        )
                    }

                    TileInfoRow(
                        label: "Ostatni update",
                        value: state.lastUpdatedText,
                        valueColor: .white.opacity(0.78)
                    )

                    if runningCount > 0 {
                        TileInfoRow(
                            label: "Otwarte MC",
                            value: formatWindowsCount(runningCount),
                            valueColor: accentColor,
                            dotColor: accentColor,
                            pulseGlow: true
                        )
                    }
                }

                Spacer(minLength: 6)

                HStack(spacing: 5) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 10))
                        .foregroundColor(state.hasAppBundle ? .green : .orange)
                    Text(profile.appName)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.white.opacity(0.65))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.38))
                .cornerRadius(6)
            }
            .padding(14)
            .frame(width: 256)
            .frame(maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.black.opacity(isSelected ? 0.72 : (isHovered ? 0.56 : 0.48)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(
                        isSelected ? accentColor : (isHovered ? accentColor.opacity(0.42) : Color.white.opacity(0.18)),
                        lineWidth: isSelected ? 2.2 : 1
                    )
            )
            .shadow(color: isSelected ? accentColor.opacity(0.32) : .clear, radius: 12)
            .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: isSelected)
            .animation(animOn ? .easeOut(duration: 0.16) : nil, value: isHovered)
        }
        .buttonStyle(ServerTileButtonStyle(isSelected: isSelected, isHovered: isHovered, animOn: animOn))
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
    }
}

// MARK: - Czysto animowany glowny kafelek akcji (120Hz, zero nakladania tekstow i znikania ikon)

struct ExeProgressBarView: View {
    let progress: Double
    let totalBytes: Int64
    let speedMBps: Double
    let isUltra: Bool

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var sweepPhase: CGFloat = -0.45
    @State private var indeterminatePhase: CGFloat = -0.68

    private var accentBright: Color {
        isUltra
            ? Color(red: 0.72, green: 1.00, blue: 0.46)
            : Color(red: 0.965, green: 0.812, blue: 0.478)
    }

    private var accentMain: Color {
        isUltra
            ? Color(red: 0.545, green: 0.890, blue: 0.227)
            : Color(red: 0.867, green: 0.576, blue: 0.137)
    }

    private var accentDeep: Color {
        isUltra
            ? Color(red: 0.26, green: 0.48, blue: 0.12)
            : Color(red: 0.420, green: 0.278, blue: 0.067)
    }

    private var fillStops: [Gradient.Stop] {
        [
            .init(color: accentBright, location: 0.0),
            .init(color: accentMain, location: 0.42),
            .init(color: accentDeep, location: 0.88)
        ]
    }

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        let percent = Int((clamped * 100).rounded())
        let isDeterminate = totalBytes > 0

        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.06, green: 0.063, blue: 0.068), Color(red: 0.11, green: 0.115, blue: 0.125)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Tryb pobierania (determinate)
                ZStack(alignment: .top) {
                    Rectangle()
                        .fill(LinearGradient(stops: fillStops, startPoint: .top, endPoint: .bottom))

                    Rectangle()
                        .fill(Color.white.opacity(0.22))
                        .frame(height: (h - 2) * 0.42)

                    if animOn {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [.clear, Color.white.opacity(0.34), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 64)
                            .offset(x: sweepPhase * w)
                    }
                }
                .frame(width: max(0, (w - 2) * clamped), height: h - 2)
                .clipped()
                .cornerRadius(3)
                .padding(1)
                .opacity(isDeterminate ? 1 : 0)
                .animation(animOn ? .easeOut(duration: 0.16) : nil, value: clamped)

                // Tryb szukania / weryfikacji (pelen pasek 100%)
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [accentMain.opacity(0.14), accentMain.opacity(0.26), accentMain.opacity(0.14)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    if animOn {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        .clear,
                                        accentMain.opacity(0.42),
                                        accentBright.opacity(0.92),
                                        accentMain.opacity(0.42),
                                        .clear
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: w * 0.64, height: h - 2)
                            .offset(x: indeterminatePhase * w)
                    }

                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(Color.white.opacity(0.12))
                            .frame(height: (h - 2) * 0.42)
                        Spacer(minLength: 0)
                    }
                }
                .frame(width: w - 2, height: h - 2, alignment: .leading)
                .clipped()
                .cornerRadius(3)
                .padding(1)
                .opacity(isDeterminate ? 0 : 1)

                // Napisy na pasku
                ZStack {
                    VStack(spacing: 1) {
                        Text("\(percent)%")
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        if speedMBps > 0.05 {
                            Text(String(format: "%.1f MB/s", speedMBps))
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(Color(white: 0.90))
                        }
                    }
                    .opacity(isDeterminate ? 1 : 0)

                    HStack(spacing: 6) {
                        SpinningSymbolView(systemName: "arrow.triangle.2.circlepath", size: 13)
                            .foregroundColor(accentBright)
                        Text(progress >= 0.9 ? "Weryfikacja..." : "Sprawdzanie...")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .opacity(isDeterminate ? 0 : 1)
                }
                .shadow(color: .black.opacity(0.95), radius: 2, y: 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(animOn ? .easeOut(duration: 0.14) : nil, value: isDeterminate)
            }
        }
        .frame(width: 184, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(isUltra ? accentMain.opacity(0.55) : Color(red: 0.251, green: 0.263, blue: 0.282), lineWidth: 1.2)
        )
        .id(animOn)
        .onAppear {
            guard animOn else { return }
            sweepPhase = -0.45
            indeterminatePhase = -0.68
            withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                sweepPhase = 1.45
            }
            withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) {
                indeterminatePhase = 1.06
            }
        }
    }
}

struct MainPlateButtonStyle: ButtonStyle {
    let isHovered: Bool
    let isInteractive: Bool
    let bounceKick: Bool
    let animOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isInteractive
        let targetScale: CGFloat = {
            guard animOn else { return 1.0 }
            if pressed { return 0.925 }
            if bounceKick { return 1.075 }
            if isHovered && isInteractive { return 1.045 }
            return 1.0
        }()
        let targetYOffset: CGFloat = {
            guard animOn else { return 0 }
            if pressed { return 2.0 }
            if isHovered && isInteractive { return -1.5 }
            return 0
        }()

        configuration.label
            .brightness(pressed ? -0.05 : (isHovered && isInteractive ? 0.06 : 0.0))
            .scaleEffect(targetScale)
            .offset(y: targetYOffset)
            .animation(
                animOn
                    ? (pressed
                        ? .easeOut(duration: 0.065)
                        : (bounceKick
                            ? .spring(response: 0.18, dampingFraction: 0.42)
                            : .spring(response: 0.28, dampingFraction: 0.56)))
                    : nil,
                value: pressed
            )
            .animation(animOn ? .spring(response: 0.26, dampingFraction: 0.48) : nil, value: bounceKick)
            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.62) : nil, value: isHovered)
    }
}

struct MainActionButtonView: View {
    let profile: ServerProfile
    let state: ServerRuntimeState
    let isBusy: Bool
    let isRecentlyCompleted: Bool
    let progressValue: Double
    let downloadedBytes: Int64
    let totalBytes: Int64
    let speedMBps: Double
    let statusText: String
    let onCancel: () -> Void
    let runningCount: Int
    let onTap: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false
    @State private var isCancelHovered = false
    @State private var bounceKick = false
    @State private var hoverSweepX: CGFloat = -165
    @State private var wave1Expand: CGFloat = 0
    @State private var wave1Opacity: Double = 0.0
    @State private var wave2Expand: CGFloat = 0
    @State private var wave2Opacity: Double = 0.0
    @State private var burstColor: Color = .yellow
    @State private var pulseGlow = false
    @State private var idleGlow = false
    @State private var shineOffset: CGFloat = -170
    private static let shineTimer = Timer.publish(every: 5.2, on: .main, in: .common).autoconnect()

    private enum Mode: Equatable {
        case checking, working, completed, download, update, play
    }

    private var mode: Mode {
        if isBusy { return .working }
        if isRecentlyCompleted { return .completed }
        if state.isChecking { return .checking }
        if !state.hasClientFiles { return .download }
        if state.needsUpdate {
            return .update
        }
        return .play
    }

    private var ultraGreen: Color { Color(red: 0.545, green: 0.890, blue: 0.227) }
    private var ultraGreenBright: Color { Color(red: 0.74, green: 1.00, blue: 0.46) }
    private var longAmber: Color { Color(red: 0.910, green: 0.690, blue: 0.290) }
    private var launcherThemeColor: Color {
        profile.isUltra ? ultraGreen : Color(red: 0.98, green: 0.62, blue: 0.16)
    }
    private var completedColor: Color {
        profile.isUltra ? ultraGreen : Color(red: 0.30, green: 0.95, blue: 0.45)
    }

    private var label: String {
        switch mode {
        case .checking: return "Sprawdzanie..."
        case .working:
            if totalBytes > 0 { return "Pobieranie plików..." }
            return statusText.isEmpty ? "Przygotowanie..." : statusText
        case .completed: return "Gotowe!"
        case .download: return "Pobierz grę"
        case .update: return "Aktualizuj grę"
        case .play: return runningCount > 0 ? "Graj (+ MC)" : "Graj"
        }
    }

    private var drawerBadgeText: String? {
        switch mode {
        case .update: return "WYKRYTO AKTUALIZACJĘ"
        case .completed: return "KLIENT GOTOWY DO GRY"
        default: return nil
        }
    }

    private var drawerSubText: String? {
        switch mode {
        case .update:
            return state.deltaDownloadBytes > 0
                ? "Do pobrania: \(formatBytes(state.deltaDownloadBytes))"
                : "Nowa wersja na serwerze"
        case .download:
            if state.deltaDownloadBytes > 0 {
                return "Do pobrania: \(formatBytes(state.deltaDownloadBytes))"
            } else if let mb = state.remoteConfig?.sizeMb {
                return "Do pobrania: ~\(mb) MB"
            }
            return nil
        default:
            return nil
        }
    }

    private var drawerTargetHeight: CGFloat {
        if mode == .working { return 66 }
        if drawerBadgeText != nil && drawerSubText != nil { return 58 }
        if drawerBadgeText != nil { return 38 }
        if drawerSubText != nil { return 32 }
        return 0
    }

    private var accentForMode: Color {
        switch mode {
        case .completed: return completedColor
        case .update: return profile.isUltra ? ultraGreen : .yellow
        case .download: return profile.isUltra ? ultraGreen : longAmber
        case .working: return profile.isUltra ? ultraGreen : Color(red: 0.867, green: 0.576, blue: 0.137)
        case .play: return launcherThemeColor
        default: return .white.opacity(0.18)
        }
    }

    private func triggerShine() {
        guard animOn, (mode == .play || mode == .download || mode == .update) else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            shineOffset = -170
        }
        withAnimation(.easeInOut(duration: 0.95)) {
            shineOffset = 235
        }
    }

    private func triggerHoverSweep() {
        guard animOn, (mode == .play || mode == .download || mode == .update) else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            hoverSweepX = -165
        }
        withAnimation(.easeOut(duration: 0.46)) {
            hoverSweepX = 220
        }
    }

    private func fireShockwave(color: Color) {
        guard animOn else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            burstColor = color
            wave1Expand = 0
            wave1Opacity = 0.80
            wave2Expand = 0
            wave2Opacity = 0.0
        }

        withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.92)) {
            wave1Expand = 20
            wave1Opacity = 0.0
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            guard self.animOn else { return }
            var instant2 = Transaction()
            instant2.disablesAnimations = true
            withTransaction(instant2) {
                wave2Expand = 0
                wave2Opacity = 0.52
            }
            withAnimation(.timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.86)) {
                wave2Expand = 14
                wave2Opacity = 0.0
            }
        }
    }

    private func syncAmbientAnimations() {
        if animOn {
            pulseGlow = false
            idleGlow = false
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                pulseGlow = true
            }
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                idleGlow = true
            }
        } else {
            withAnimation(.linear(duration: 0.01)) {
                pulseGlow = false
                idleGlow = false
                wave1Opacity = 0
                wave2Opacity = 0
                shineOffset = -170
                hoverSweepX = -165
            }
        }
    }

    var body: some View {
        let isPlayPlate = (mode == .play || mode == .completed)
        let showLongPlay = !profile.isUltra && isPlayPlate
        let showLongUpd  = !profile.isUltra && !isPlayPlate
        let showUltraPlay = profile.isUltra && isPlayPlate
        let showUltraUpd  = profile.isUltra && !isPlayPlate
        let isActiveAccentMode = (mode == .update || mode == .completed || mode == .download || mode == .working)
        let isInteractive = (mode != .checking && mode != .working && mode != .completed)

        VStack(spacing: 0) {
            ZStack {
                Button {
                    if animOn {
                        if mode == .download || mode == .update {
                            fireShockwave(color: profile.isUltra ? ultraGreen : .yellow)
                        } else if mode == .play {
                            fireShockwave(color: profile.isUltra ? ultraGreen : longAmber)
                        }
                        bounceKick = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) {
                            bounceKick = false
                        }
                    }
                    onTap()
                } label: {
                    ZStack {
                        if let img = FastAssetCache.shared.image(isHovered && showLongPlay ? "button_hover_play.png" : "button_play.png") {
                            Image(nsImage: img).resizable().opacity(showLongPlay ? 1 : 0)
                        }
                        if let img = FastAssetCache.shared.image(isHovered && showLongUpd ? "button_hover_update.png" : "button_update.png") {
                            Image(nsImage: img).resizable().opacity(showLongUpd ? 1 : 0)
                        }
                        if let img = FastAssetCache.shared.image(isHovered && showUltraPlay ? "button_hover_play_ultra.png" : "button_play_ultra.png") {
                            Image(nsImage: img).resizable().opacity(showUltraPlay ? 1 : 0)
                        }
                        if let img = FastAssetCache.shared.image(isHovered && showUltraUpd ? "button_hover_update_ultra.png" : "button_update_ultra.png") {
                            Image(nsImage: img).resizable().opacity(showUltraUpd ? 1 : 0)
                        }

                        // Rzadki szeroki shine pod katem co ~5s
                        if animOn && (mode == .play || mode == .download || mode == .update) {
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            .clear,
                                            Color.white.opacity(0.05),
                                            Color.white.opacity(0.24),
                                            Color.white.opacity(0.05),
                                            .clear
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: 64, height: 120)
                                .rotationEffect(.degrees(24))
                                .offset(x: shineOffset)
                                .allowsHitTesting(false)

                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            .clear,
                                            Color.white.opacity(0.08),
                                            Color.white.opacity(0.32),
                                            Color.white.opacity(0.08),
                                            .clear
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: 48, height: 120)
                                .rotationEffect(.degrees(24))
                                .offset(x: hoverSweepX)
                                .allowsHitTesting(false)
                        }

                        LinearGradient(
                            colors: [
                                completedColor.opacity(0.45),
                                completedColor.opacity(0.22)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .opacity(mode == .completed ? 1 : 0)

                        ZStack {
                            if let icPlay = FastAssetCache.shared.image("icon_play.png") {
                                Image(nsImage: icPlay)
                                    .resizable().scaledToFit().frame(width: 28, height: 28)
                                    .shadow(
                                        color: isHovered && isInteractive && animOn ? accentForMode.opacity(0.85) : .black.opacity(0.45),
                                        radius: isHovered && isInteractive && animOn ? 6 : 2
                                    )
                                    .opacity(mode == .play ? 1 : 0)
                                    .scaleEffect(mode == .play ? (isHovered && animOn ? 1.12 : 1.0) : 0.72)
                            }

                            if let icUpd = FastAssetCache.shared.image("icon_update.png") {
                                Image(nsImage: icUpd)
                                    .resizable().scaledToFit().frame(width: 28, height: 28)
                                    .shadow(
                                        color: isHovered && isInteractive && animOn ? accentForMode.opacity(0.85) : .black.opacity(0.45),
                                        radius: isHovered && isInteractive && animOn ? 6 : 2
                                    )
                                    .opacity((mode == .download || mode == .update) ? 1 : 0)
                                    .scaleEffect((mode == .download || mode == .update) ? (isHovered && animOn ? 1.12 : 1.0) : 0.72)
                            }

                            if mode == .checking {
                                if let icUpd = FastAssetCache.shared.image("icon_update.png") {
                                    SpinningAssetView(image: icUpd, size: 28)
                                        .shadow(color: .black.opacity(0.45), radius: 2)
                                } else {
                                    SpinningSymbolView(systemName: "arrow.clockwise", size: 22)
                                        .foregroundColor(.white)
                                }
                            }

                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 30, weight: .bold))
                                .foregroundColor(.white)
                                .shadow(color: completedColor, radius: 10)
                                .opacity(mode == .completed ? 1 : 0)
                                .scaleEffect(mode == .completed ? 1.0 : 0.45)
                                .animation(animOn ? .spring(response: 0.36, dampingFraction: 0.58) : nil, value: mode == .completed)
                        }
                    }
                    .frame(width: 184, height: 54)
                    .clipped()
                    .cornerRadius(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(
                                accentForMode.opacity(isHovered && isInteractive ? (animOn ? 0.85 : 0.55) : 0),
                                lineWidth: 1.5
                            )
                    )
                    .shadow(
                        color: isHovered && isInteractive && animOn ? accentForMode.opacity(0.55) : .clear,
                        radius: isHovered && isInteractive && animOn ? 10 : 0,
                        y: isHovered && isInteractive && animOn ? 2 : 0
                    )
                    .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: showLongPlay)
                    .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: showUltraUpd)
                    .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: mode)
                    .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.62) : nil, value: isHovered)
                }
                .buttonStyle(
                    MainPlateButtonStyle(
                        isHovered: isHovered,
                        isInteractive: isInteractive,
                        bounceKick: bounceKick,
                        animOn: animOn
                    )
                )
                .focusEffectDisabled()
                .disabled(!isInteractive)
                .opacity(mode == .working ? 0 : (mode == .checking ? 0.92 : 1.0))
                .allowsHitTesting(mode != .working)
                .onHover { hovering in
                    isHovered = hovering
                    if hovering {
                        triggerHoverSweep()
                    }
                }

                if mode == .working {
                    ExeProgressBarView(
                        progress: progressValue,
                        totalBytes: totalBytes,
                        speedMBps: speedMBps,
                        isUltra: profile.isUltra
                    )
                    .transition(.opacity)
                }
            }
            .frame(width: 184, height: 54)
            .animation(animOn ? .easeInOut(duration: 0.20) : nil, value: mode == .working)

            // Podpis pod przyciskiem (z animowanymi kropkami dla "Pobieranie plików")
            Group {
                if mode == .working && totalBytes > 0 {
                    if animOn {
                        TimelineView(.periodic(from: .now, by: 0.36)) { ctx in
                            let step = (Int(floor(ctx.date.timeIntervalSinceReferenceDate / 0.36)) % 3) + 1
                            HStack(spacing: 0) {
                                Text("Pobieranie plików")
                                HStack(spacing: 0) {
                                    Text(".").opacity(step >= 1 ? 1 : 0)
                                    Text(".").opacity(step >= 2 ? 1 : 0)
                                    Text(".").opacity(step >= 3 ? 1 : 0)
                                }
                                .animation(.easeInOut(duration: 0.12), value: step)
                            }
                            .padding(.leading, 4)
                        }
                    } else {
                        Text("Pobieranie plików...")
                    }
                } else {
                    Text(label)
                }
            }
            .font(.system(size: (mode == .working && totalBytes == 0) ? 11.5 : 13.5, weight: .bold))
            .foregroundColor(mode == .completed ? (profile.isUltra ? ultraGreenBright : Color(red: 0.45, green: 1.0, blue: 0.55)) : (mode == .working ? Color(white: 0.86) : .white))
            .shadow(color: .black, radius: 3)
            .lineLimit(1)
            .minimumScaleFactor(0.76)
            .frame(width: 184, height: 20)
            .padding(.top, 8)
            .animation(animOn ? .easeOut(duration: 0.16) : nil, value: label)

            // Szufladka pod podpisem (poszerzony obszar klipowania 208pt -> zero ucinania hovera i badge)
            VStack(spacing: 6) {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, accentForMode.opacity(0.45), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 176, height: 1)
                    .padding(.top, 6)

                if mode == .working {
                    VStack(spacing: 7) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(accentForMode)
                                .frame(width: 6, height: 6)
                                .shadow(color: accentForMode, radius: 3.5)

                            if totalBytes > 0 {
                                HStack(spacing: 3) {
                                    Text(formatBytes(downloadedBytes))
                                        .foregroundColor(.white.opacity(0.98))
                                    Text("/")
                                        .foregroundColor(.white.opacity(0.45))
                                    Text(formatBytes(totalBytes))
                                        .foregroundColor(.white.opacity(0.76))
                                }
                                .font(.system(size: 11.5, weight: .bold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
                            } else {
                                Text(progressValue >= 0.9 ? "Finalizacja..." : "Inicjalizacja...")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.82))
                                    .lineLimit(1)
                                    .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
                            }
                        }
                        .frame(maxWidth: 196)

                        Button(action: onCancel) {
                            HStack(spacing: 4) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .heavy))
                                Text("Anuluj")
                                    .font(.system(size: 10.5, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(
                                        LinearGradient(
                                            colors: isCancelHovered
                                                ? [Color(red: 0.96, green: 0.24, blue: 0.24), Color(red: 0.76, green: 0.12, blue: 0.14)]
                                                : [Color(red: 0.82, green: 0.18, blue: 0.18), Color(red: 0.62, green: 0.10, blue: 0.12)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(Color(red: 1.0, green: 0.48, blue: 0.48).opacity(isCancelHovered ? 0.88 : 0.44), lineWidth: 0.9)
                            )
                            .scaleEffect(isCancelHovered && animOn ? 1.055 : 1.0)
                            .shadow(
                                color: Color.red.opacity(isCancelHovered ? (animOn ? 0.58 : 0.28) : 0.20),
                                radius: isCancelHovered ? 7 : 3
                            )
                            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.68) : nil, value: isCancelHovered)
                        }
                        .buttonStyle(.plain)
                        .onHover { isCancelHovered = $0 }
                    }
                    .frame(width: 196)
                } else {
                    if let badge = drawerBadgeText {
                        HStack(spacing: 4) {
                            Image(systemName: mode == .completed ? "checkmark.seal.fill" : "arrow.down.circle.fill")
                                .font(.system(size: 9.5))
                            Text(badge)
                                .font(.system(size: 9.2, weight: .heavy))
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(mode == .completed ? completedColor : (profile.isUltra ? ultraGreen : Color.yellow))
                        .cornerRadius(4)
                    }

                    if let sub = drawerSubText {
                        Text(sub)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(mode == .update ? (profile.isUltra ? ultraGreen : .yellow) : accentForMode)
                            .shadow(color: .black, radius: 2)
                    }
                }
            }
            .frame(width: 208, height: drawerTargetHeight, alignment: .top)
            .opacity(drawerTargetHeight > 0 ? 1 : 0)
            .clipped()
            .padding(.horizontal, -12)
            .animation(animOn ? .spring(response: 0.30, dampingFraction: 0.88) : nil, value: drawerTargetHeight)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background(
            ZStack {
                // Wyrazniejszy, miekki zewnetrzny glow dookola calego kafelka
                RoundedRectangle(cornerRadius: 8)
                    .stroke(
                        isActiveAccentMode ? accentForMode : launcherThemeColor,
                        lineWidth: 3.0
                    )
                    .blur(radius: isActiveAccentMode ? (pulseGlow ? 10 : 4) : (idleGlow ? 11 : 4))
                    .opacity(
                        animOn
                            ? (isActiveAccentMode ? (pulseGlow ? 0.72 : 0.24) : (mode == .play ? (idleGlow ? 0.68 : 0.18) : 0))
                            : 0
                    )
                    .allowsHitTesting(false)

                if let fLong = FastAssetCache.shared.image("bg_button_update.png") {
                    Image(nsImage: fLong).resizable().opacity(profile.isUltra ? 0 : 0.92).cornerRadius(8)
                }
                if let fUltra = FastAssetCache.shared.image("bg_button_update_ultra.png") {
                    Image(nsImage: fUltra).resizable().opacity(profile.isUltra ? 0.92 : 0).cornerRadius(8)
                }
            }
            .animation(animOn ? .easeInOut(duration: 0.24) : nil, value: profile.isUltra)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(
                    isActiveAccentMode
                        ? accentForMode.opacity(animOn ? (pulseGlow ? 0.90 : 0.40) : 0.60)
                        : (mode == .play
                            ? launcherThemeColor.opacity(animOn ? (idleGlow ? 0.86 : 0.34) : 0.42)
                            : Color.white.opacity(0.18)),
                    lineWidth: (mode == .update || mode == .completed || mode == .working) ? 1.6 : (mode == .play ? 1.5 : 1)
                )
        )
        .overlay(
            ZStack {
                RoundedRectangle(cornerRadius: 8 + wave1Expand * 0.45)
                    .stroke(burstColor, lineWidth: max(0.6, 2.6 - wave1Expand * 0.1))
                    .blur(radius: 4.5)
                    .padding(-wave1Expand)
                    .opacity(wave1Opacity * 0.85)

                RoundedRectangle(cornerRadius: 8 + wave1Expand * 0.45)
                    .stroke(burstColor.opacity(0.95), lineWidth: max(0.5, 1.8 - wave1Expand * 0.06))
                    .padding(-wave1Expand)
                    .opacity(wave1Opacity)

                RoundedRectangle(cornerRadius: 8 + wave2Expand * 0.45)
                    .stroke(burstColor.opacity(0.75), lineWidth: max(0.4, 1.4 - wave2Expand * 0.06))
                    .blur(radius: 1.5)
                    .padding(-wave2Expand)
                    .opacity(wave2Opacity)
            }
            .allowsHitTesting(false)
        )
        .shadow(
            color: isActiveAccentMode
                ? accentForMode.opacity(animOn ? (pulseGlow ? 0.50 : 0.18) : 0.22)
                : (mode == .play && animOn ? launcherThemeColor.opacity(idleGlow ? 0.52 : 0.15) : .clear),
            radius: mode == .completed ? 16 : (mode == .play ? (idleGlow ? 14 : 5) : 12)
        )
        .shadow(
            color: isActiveAccentMode
                ? accentForMode.opacity(animOn ? (pulseGlow ? 0.30 : 0.08) : 0)
                : (mode == .play && animOn ? launcherThemeColor.opacity(idleGlow ? 0.36 : 0.07) : .clear),
            radius: mode == .completed ? 28 : (mode == .play ? (idleGlow ? 28 : 10) : 22)
        )
        .animation(animOn ? .spring(response: 0.30, dampingFraction: 0.88) : nil, value: drawerTargetHeight)
        .onChange(of: mode) { oldMode, newMode in
            if newMode == .completed {
                fireShockwave(color: completedColor)
            } else if oldMode == .completed && newMode == .play {
                fireShockwave(color: profile.isUltra ? ultraGreen : longAmber)
            }
        }
        .onChange(of: animOn) { _, _ in
            syncAmbientAnimations()
        }
        .onReceive(Self.shineTimer) { _ in
            triggerShine()
        }
        .onAppear {
            syncAmbientAnimations()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                triggerShine()
            }
        }
    }
}

struct LauncherToggleStyle: ToggleStyle {
    let accentColor: Color
    let animOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        Button {
            if animOn {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                    configuration.isOn.toggle()
                }
            } else {
                configuration.isOn.toggle()
            }
        } label: {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule()
                    .fill(on ? accentColor.opacity(0.92) : Color.white.opacity(0.14))
                    .overlay(
                        Capsule()
                            .stroke(on ? accentColor.opacity(0.95) : Color.white.opacity(0.22), lineWidth: 1)
                    )
                    .shadow(color: on && isEnabled ? accentColor.opacity(0.45) : .clear, radius: 5)

                Circle()
                    .fill(Color.white)
                    .frame(width: 15, height: 15)
                    .shadow(color: .black.opacity(0.45), radius: 1.5, y: 1)
                    .padding(2)
            }
            .frame(width: 34, height: 19)
            .opacity(isEnabled ? 1.0 : 0.42)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}

struct SettingsOptionRow<ExtraContent: View>: View {
    @Binding var isOn: Bool
    let title: String
    let subtitle: String
    let accentColor: Color
    let animOn: Bool
    var disabled: Bool = false
    var isSubOption: Bool = false
    @ViewBuilder let extra: () -> ExtraContent

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(LauncherToggleStyle(accentColor: accentColor, animOn: animOn))
                .disabled(disabled)
                .padding(.top, 1.5)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: isSubOption ? 11.0 : 11.5, weight: .semibold))
                    .foregroundColor(.white.opacity(disabled ? 0.44 : (isSubOption ? 0.88 : 0.94)))
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.system(size: 9.8))
                    .foregroundColor(.white.opacity(disabled ? 0.32 : 0.56))
                    .fixedSize(horizontal: false, vertical: true)
                extra()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !disabled else { return }
            if animOn {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                    isOn.toggle()
                }
            } else {
                isOn.toggle()
            }
        }
    }
}

struct PulsingUnsavedBadgeView: View {
    let color: Color
    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var glowOn = false
    @State private var radarWave1 = false
    @State private var radarWave2 = false

    var body: some View {
        HStack(spacing: 7) {
            ZStack {
                if animOn {
                    Circle()
                        .stroke(color, lineWidth: 1.5)
                        .frame(width: 7, height: 7)
                        .scaleEffect(radarWave1 ? 3.1 : 0.9)
                        .opacity(radarWave1 ? 0.0 : 0.95)

                    Circle()
                        .stroke(color.opacity(0.75), lineWidth: 1.2)
                        .blur(radius: 1.2)
                        .frame(width: 7, height: 7)
                        .scaleEffect(radarWave2 ? 2.6 : 0.9)
                        .opacity(radarWave2 ? 0.0 : 0.72)

                    Circle()
                        .fill(color.opacity(glowOn ? 0.74 : 0.18))
                        .frame(width: 12, height: 12)
                        .blur(radius: 2.6)
                }
                Circle()
                    .fill(color)
                    .frame(width: 6.5, height: 6.5)
                    .shadow(
                        color: animOn ? color.opacity(glowOn ? 0.95 : 0.35) : .clear,
                        radius: animOn ? (glowOn ? 5.5 : 2.0) : 0
                    )
            }
            .frame(width: 12, height: 12)

            Text("Niezapisane zmiany")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(color)
                .shadow(
                    color: animOn ? color.opacity(glowOn ? 0.80 : 0.18) : .clear,
                    radius: animOn ? (glowOn ? 7.5 : 2.0) : 0
                )
        }
        .id(animOn)
        .onAppear {
            guard animOn else {
                glowOn = false
                radarWave1 = false
                radarWave2 = false
                return
            }
            glowOn = false
            radarWave1 = false
            radarWave2 = false
            withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                glowOn = true
            }
            withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
                radarWave1 = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
                guard animOn else { return }
                withAnimation(.timingCurve(0.15, 0.85, 0.35, 1.0, duration: 1.9).repeatForever(autoreverses: false)) {
                    radarWave2 = true
                }
            }
        }
    }
}

struct SaveHeroButtonStyle: ButtonStyle {
    let isHovered: Bool
    let bounceKick: Bool
    let animOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let targetScale: CGFloat = {
            guard animOn else { return 1.0 }
            if pressed { return 0.94 }
            if bounceKick { return 1.06 }
            if isHovered { return 1.035 }
            return 1.0
        }()
        let targetYOffset: CGFloat = {
            guard animOn else { return 0 }
            if pressed { return 1.5 }
            if isHovered { return -1.0 }
            return 0
        }()

        configuration.label
            .brightness(pressed ? -0.04 : (isHovered ? 0.08 : 0.0))
            .scaleEffect(targetScale)
            .offset(y: targetYOffset)
            .animation(
                animOn
                    ? (pressed
                        ? .easeOut(duration: 0.065)
                        : .spring(response: 0.24, dampingFraction: 0.56))
                    : nil,
                value: pressed
            )
            .animation(animOn ? .spring(response: 0.24, dampingFraction: 0.48) : nil, value: bounceKick)
            .animation(animOn ? .spring(response: 0.22, dampingFraction: 0.64) : nil, value: isHovered)
    }
}

struct SaveHeroButtonView: View {
    let isUltraAccent: Bool
    let accentColor: Color
    let onTap: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var isHovered = false
    @State private var bounceKick = false
    @State private var pulseGlow = false
    @State private var shineX: CGFloat = -190

    private var plateColors: [Color] {
        if isUltraAccent {
            return [
                Color(red: 0.42, green: 0.78, blue: 0.16),
                Color(red: 0.24, green: 0.52, blue: 0.08)
            ]
        } else {
            return [
                Color(red: 0.94, green: 0.58, blue: 0.12),
                Color(red: 0.66, green: 0.32, blue: 0.05)
            ]
        }
    }

    private func triggerShine() {
        guard animOn else { return }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            shineX = -190
        }
        withAnimation(.easeOut(duration: 0.62)) {
            shineX = 240
        }
    }

    var body: some View {
        Button {
            if animOn {
                bounceKick = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                    bounceKick = false
                }
            }
            onTap()
        } label: {
            ZStack {
                LinearGradient(colors: plateColors, startPoint: .top, endPoint: .bottom)

                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.white.opacity(0.20))
                        .frame(height: 16)
                    Spacer(minLength: 0)
                }

                if animOn {
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    .clear,
                                    Color.white.opacity(0.10),
                                    Color.white.opacity(0.36),
                                    Color.white.opacity(0.10),
                                    .clear
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 56, height: 100)
                        .rotationEffect(.degrees(24))
                        .offset(x: shineX)
                        .allowsHitTesting(false)
                }

                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13.5, weight: .bold))
                    Text("Zapisz i sprawdź .app")
                        .font(.system(size: 12.5, weight: .heavy))
                }
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.75), radius: 2, y: 1)
            }
            .frame(width: 228, height: 36)
            .clipped()
            .cornerRadius(7)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(
                        accentColor.opacity(isHovered ? 0.98 : (animOn && pulseGlow ? 0.88 : 0.56)),
                        lineWidth: 1.5
                    )
            )
            .shadow(
                color: accentColor.opacity(animOn ? (isHovered ? 0.65 : (pulseGlow ? 0.52 : 0.22)) : 0.26),
                radius: isHovered ? 14 : (pulseGlow ? 11 : 5),
                y: 1
            )
        }
        .buttonStyle(SaveHeroButtonStyle(isHovered: isHovered, bounceKick: bounceKick, animOn: animOn))
        .focusEffectDisabled()
        .onHover { hovering in
            isHovered = hovering
            if hovering {
                triggerShine()
            }
        }
        .onAppear {
            guard animOn else { return }
            pulseGlow = false
            withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                pulseGlow = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                triggerShine()
            }
        }
    }
}

struct InlineOptionsView: View {
    @Binding var draft: AppPatchOptions
    let savedOptions: AppPatchOptions
    @Binding var protectionDraft: ProtectionRuleSet
    let savedProtection: ProtectionRuleSet
    let isUltraTheme: Bool
    let anyClientRunning: Bool
    let onSelectServerTheme: (String) -> Void
    let onOpenProtectionFile: () -> Void
    let onRequestFullUninstall: () -> Void
    let onSave: () -> Void

    @Environment(\.launcherAnimationsEnabled) private var animOn
    @State private var activeTab: Int = 0
    @State private var newRulePattern: String = ""
    @State private var newRuleMode: Int = 0
    @State private var showBuiltInDefaults: Bool = false

    private var accentColor: Color {
        isUltraTheme ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)
    }

    private var longColor: Color { Color(red: 0.94, green: 0.72, blue: 0.28) }
    private var ultraColor: Color { Color(red: 0.49, green: 0.94, blue: 0.25) }

    private var hasUnsavedChanges: Bool {
        draft != savedOptions || protectionDraft != savedProtection
    }

    private struct RuleEntryItem: Identifiable {
        let id: String
        let pattern: String
        let isDeleteRule: Bool
    }

    private var combinedUserRules: [RuleEntryItem] {
        var list: [RuleEntryItem] = []
        for pat in protectionDraft.doNotModify {
            list.append(RuleEntryItem(id: "mod:\(pat)", pattern: pat, isDeleteRule: false))
        }
        for pat in protectionDraft.doNotDelete {
            list.append(RuleEntryItem(id: "del:\(pat)", pattern: pat, isDeleteRule: true))
        }
        return list
    }

    private func addProtectionRule() {
        let norm = normalizeProtectionPattern(newRulePattern)
        guard !norm.isEmpty else { return }
        let apply = {
            if newRuleMode == 0 {
                if !protectionDraft.doNotModify.contains(where: { $0.lowercased() == norm.lowercased() }) {
                    protectionDraft.doNotModify.append(norm)
                }
            } else {
                if !protectionDraft.doNotDelete.contains(where: { $0.lowercased() == norm.lowercased() }) {
                    protectionDraft.doNotDelete.append(norm)
                }
            }
            newRulePattern = ""
        }
        if animOn {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) { apply() }
        } else {
            apply()
        }
    }

    private func removeProtectionRule(_ item: RuleEntryItem) {
        let apply = {
            if item.isDeleteRule {
                protectionDraft.doNotDelete.removeAll { $0 == item.pattern }
            } else {
                protectionDraft.doNotModify.removeAll { $0 == item.pattern }
            }
        }
        if animOn {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) { apply() }
        } else {
            apply()
        }
    }

    private func defaultServerPill(id: String, title: String, iconName: String, fallbackIcon: String, pillAccent: Color) -> some View {
        let selected = (draft.defaultServerId == id)
        return Button {
            if animOn {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.74)) {
                    draft.defaultServerId = id
                }
            } else {
                draft.defaultServerId = id
            }
            onSelectServerTheme(id)
        } label: {
            HStack(spacing: 5) {
                if let img = FastAssetCache.shared.image(iconName, maxPixel: 64)
                    ?? FastAssetCache.shared.image(fallbackIcon, maxPixel: 64) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                }
                Text(title)
                    .font(.system(size: 11, weight: selected ? .bold : .medium))
                    .foregroundColor(selected ? pillAccent : .white.opacity(0.62))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(selected ? pillAccent.opacity(0.22) : Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(selected ? pillAccent.opacity(0.92) : Color.white.opacity(0.10), lineWidth: selected ? 1.3 : 1)
            )
            .shadow(color: selected ? pillAccent.opacity(0.32) : .clear, radius: 6)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    private func tabButton(index: Int, icon: String, title: String, badgeCount: Int? = nil) -> some View {
        let active = (activeTab == index)
        return Button {
            if animOn {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                    activeTab = index
                }
            } else {
                activeTab = index
            }
        } label: {
            HStack(spacing: 5.5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .bold))
                Text(title)
                    .font(.system(size: 11, weight: active ? .bold : .medium))
                if let count = badgeCount, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule().fill(active ? accentColor.opacity(0.28) : Color.white.opacity(0.10))
                        )
                        .foregroundColor(active ? accentColor : .white.opacity(0.75))
                }
            }
            .foregroundColor(active ? accentColor : .white.opacity(0.64))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(active ? accentColor.opacity(0.20) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(active ? accentColor.opacity(0.82) : Color.clear, lineWidth: 1.1)
            )
            .shadow(color: active ? accentColor.opacity(0.26) : .clear, radius: 5)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    private func sectionCard<Content: View>(
        icon: String,
        title: String,
        badge: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(accentColor.opacity(0.92))
                Text(title)
                    .font(.system(size: 10.5, weight: .heavy))
                    .tracking(0.6)
                    .foregroundColor(.white.opacity(0.86))
                Spacer()
                Text(badge)
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundColor(accentColor.opacity(0.78))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(accentColor.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(accentColor.opacity(0.26), lineWidth: 0.8)
                    )
                    .cornerRadius(4)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 7.5)
            .background(
                LinearGradient(
                    colors: [accentColor.opacity(0.08), Color.white.opacity(0.025)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )

            Rectangle()
                .fill(accentColor.opacity(0.20))
                .frame(height: 1)

            content()
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.64))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(accentColor.opacity(0.26), lineWidth: 1)
        )
    }

    var body: some View {
        VStack(spacing: 8.5) {
            // Wyrozniony gorny naglowek Hero + wybor domyslnego serwera
            HStack(spacing: 12) {
                HStack(spacing: 11) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(
                            LinearGradient(
                                colors: [accentColor, accentColor.opacity(0.45)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 3.5, height: 30)
                        .shadow(color: accentColor.opacity(0.75), radius: 5)

                    ZStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(accentColor.opacity(0.22))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(accentColor.opacity(0.72), lineWidth: 1.2)
                            )
                            .frame(width: 32, height: 32)
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundColor(accentColor)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("USTAWIENIA KLIENTA .APP I LAUNCHERA")
                            .font(.system(size: 13, weight: .heavy))
                            .tracking(0.5)
                            .foregroundColor(.white)
                            .shadow(color: accentColor.opacity(0.32), radius: 6)
                        Text("Zapisuje mac_options.cfg, reguły ochrony plików i weryfikuje podpis .app")
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundColor(.white.opacity(0.68))
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 7) {
                    Text("Domyślny serwer:")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.72))

                    HStack(spacing: 4) {
                        defaultServerPill(
                            id: "long",
                            title: "XXXOTS Long",
                            iconName: "logo_long.png",
                            fallbackIcon: "logo.png",
                            pillAccent: longColor
                        )
                        defaultServerPill(
                            id: "ultra",
                            title: "XXXOTS ULTRA",
                            iconName: "icon_ultra.png",
                            fallbackIcon: "logo_ultra.png",
                            pillAccent: ultraColor
                        )
                    }
                    .padding(3)
                    .background(Color.black.opacity(0.46))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(accentColor.opacity(0.28), lineWidth: 1)
                    )
                    .cornerRadius(8)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8.5)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color.black.opacity(0.78))
                    RoundedRectangle(cornerRadius: 11)
                        .fill(
                            LinearGradient(
                                colors: [
                                    accentColor.opacity(0.25),
                                    accentColor.opacity(0.08),
                                    accentColor.opacity(0.14)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .stroke(
                        LinearGradient(
                            colors: [accentColor.opacity(0.82), accentColor.opacity(0.30), accentColor.opacity(0.64)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        lineWidth: 1.4
                    )
            )
            .shadow(color: accentColor.opacity(0.22), radius: 10, y: 2)

            // Zakladki: Ogolne | Zaawansowane
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    tabButton(index: 0, icon: "slider.horizontal.3", title: "Ogólne")
                    tabButton(
                        index: 1,
                        icon: "shield.lefthalf.filled",
                        title: "Zaawansowane",
                        badgeCount: protectionDraft.totalCount
                    )
                }
                .padding(3)
                .background(Color.black.opacity(0.56))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(accentColor.opacity(0.28), lineWidth: 1)
                )
                .cornerRadius(8)

                Spacer()

                HStack(spacing: 5) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 10))
                        .foregroundColor(accentColor.opacity(0.72))
                    Text("ESC lub Wróć zamyka ustawienia")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.50))
                }
            }

            // Zawartosc aktywnej zakladki
            ZStack {
                if activeTab == 0 {
                    // Zakladka OGOLNE: 2 kolumny — Klient gry (.app) | Launcher i zachowanie
                    HStack(alignment: .top, spacing: 12) {
                        sectionCard(icon: "gamecontroller.fill", title: "KLIENT GRY (.app)", badge: "mac_options.cfg") {
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 5.5) {
                                    SettingsOptionRow(
                                        isOn: $draft.fixMouseScaling,
                                        title: "Skalowanie myszki (Retina / HiDPI)",
                                        subtitle: "Dopasowuje precyzję kursora i rozdzielczość OpenGL na ekranach Retina.",
                                        accentColor: accentColor,
                                        animOn: animOn
                                    ) { EmptyView() }

                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                    SettingsOptionRow(
                                        isOn: $draft.customMcForceExit,
                                        title: "Menu MC (⌃⇧N), X-Log (⌃⇧⌘Q) i blokada ⌘Q",
                                        subtitle: "Szybkie Multi-Client / Force Exit z paska oraz ochrona przed przypadkowym ⌘Q.",
                                        accentColor: accentColor,
                                        animOn: animOn
                                    ) { EmptyView() }

                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                    SettingsOptionRow(
                                        isOn: $draft.swapCtrlCmd,
                                        title: "Zamiana Control ↔ Command w grze",
                                        subtitle: "Tibijskie Ctrl + PPM i obracanie postaci; skróty launchera pozostają bez zmian.",
                                        accentColor: accentColor,
                                        animOn: animOn
                                    ) { EmptyView() }

                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                    SettingsOptionRow(
                                        isOn: $draft.keepCmdTextShortcuts,
                                        title: "Natywne skróty tekstowe (⌘/⌃ + A, C, V, X, Z)",
                                        subtitle: "Zaznaczanie, kopiowanie i wklejanie w czacie bez przypadkowego kasowania tekstu.",
                                        accentColor: accentColor,
                                        animOn: animOn
                                    ) { EmptyView() }

                                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                    SettingsOptionRow(
                                        isOn: $draft.blockCtrlArrows,
                                        title: "Blokada Control + Strzałki w grze (0 ms, MC-safe)",
                                        subtitle: "Wbudowany silnik blokuje przełączanie biurek macOS nawet po zamknięciu launchera.",
                                        accentColor: accentColor,
                                        animOn: animOn
                                    ) {
                                        HStack(spacing: 8) {
                                            HStack(spacing: 4) {
                                                Circle()
                                                    .fill(Color.green)
                                                    .frame(width: 5.5, height: 5.5)
                                                Text("SkyLight + opcj. PRO")
                                                    .font(.system(size: 9.5, weight: .semibold))
                                                    .foregroundColor(Color(red: 0.45, green: 0.92, blue: 0.50))
                                            }
                                            Spacer(minLength: 4)
                                            Button("Dostępność (PRO)") {
                                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                                    NSWorkspace.shared.open(url)
                                                }
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.mini)
                                            .launcherHover(.green)
                                        }
                                        .padding(.top, 2)
                                    }
                                }
                            }
                        }

                        sectionCard(icon: "macwindow", title: "LAUNCHER I ZACHOWANIE", badge: "macOS") {
                            VStack(alignment: .leading, spacing: 7.5) {
                                SettingsOptionRow(
                                    isOn: $draft.enableAnimations,
                                    title: "Animacje i efekty wizualne launchera",
                                    subtitle: "Pulsujące poświaty, efekt shine na przycisku, płynne przejścia i animacje hover.",
                                    accentColor: accentColor,
                                    animOn: animOn
                                ) { EmptyView() }

                                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                SettingsOptionRow(
                                    isOn: $draft.reactivateOnClientsClosed,
                                    title: "Aktywuj launcher po zamknięciu ostatniego klienta",
                                    subtitle: draft.autoCloseOnPlay
                                        ? "Działa, gdy launcher pozostaje otwarty w tle (wyłącz auto-zamykanie poniżej)."
                                        : "Gdy zamkniesz wszystkie okna gry, launcher wraca na wierzch i centruje się pod kursorem.",
                                    accentColor: accentColor,
                                    animOn: animOn,
                                    disabled: draft.autoCloseOnPlay
                                ) { EmptyView() }

                                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)

                                VStack(alignment: .leading, spacing: 7.5) {
                                    SettingsOptionRow(
                                        isOn: $draft.autoCloseOnPlay,
                                        title: "Zamykaj launcher automatycznie po kliknięciu Graj",
                                        subtitle: "Gra pilnuje opcji samodzielnie — zamyka launcher w tle (zostaw OFF pod szybkie MC).",
                                        accentColor: accentColor,
                                        animOn: animOn
                                    ) { EmptyView() }

                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "arrow.turn.down.right")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(draft.autoCloseOnPlay ? accentColor.opacity(0.88) : .white.opacity(0.24))
                                            .padding(.top, 4)

                                        SettingsOptionRow(
                                            isOn: $draft.relaunchOnClientsClosed,
                                            title: "Uruchom launcher ponownie po zamknięciu ostatniego klienta",
                                            subtitle: "Lekki obserwator w tle automatycznie otworzy launcher na nowo po wyjściu ze wszystkich okien gry.",
                                            accentColor: accentColor,
                                            animOn: animOn,
                                            disabled: !draft.autoCloseOnPlay,
                                            isSubOption: true
                                        ) { EmptyView() }
                                    }
                                    .padding(.leading, 14)
                                    .animation(animOn ? .easeInOut(duration: 0.18) : nil, value: draft.autoCloseOnPlay)
                                }

                                Spacer(minLength: 2)
                            }
                        }
                    }
                    .transition(animOn ? .opacity.combined(with: .offset(x: -10)) : .identity)
                } else {
                    // Zakladka ZAAWANSOWANE: Ochrona plikow i folderow
                    sectionCard(
                        icon: "shield.lefthalf.filled",
                        title: "OCHRONA PLIKÓW I FOLDERÓW",
                        badge: "protection_rules.local.json"
                    ) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("Dodaj własne ścieżki lub wzorce glob (np. mods/moj_mod/**, data/images/custom.png), których aktualizator nigdy nie nadpisze ani nie usunie. Twoje configi, hotkeys, minimapa, lootlista i paczka .app są chronione automatycznie.")
                                .font(.system(size: 10.2))
                                .foregroundColor(.white.opacity(0.68))
                                .fixedSize(horizontal: false, vertical: true)

                            // Formularz dodawania reguly
                            HStack(spacing: 8) {
                                TextField("np. mods/moj_mod/** lub data/custom.otml", text: $newRulePattern)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(Color.black.opacity(0.52))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(accentColor.opacity(0.36), lineWidth: 1)
                                    )
                                    .cornerRadius(6)
                                    .onSubmit { addProtectionRule() }

                                HStack(spacing: 3) {
                                    Button {
                                        newRuleMode = 0
                                    } label: {
                                        Text("Nie zmieniaj")
                                            .font(.system(size: 10.5, weight: newRuleMode == 0 ? .bold : .medium))
                                            .foregroundColor(newRuleMode == 0 ? accentColor : .white.opacity(0.60))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(
                                                RoundedRectangle(cornerRadius: 5)
                                                    .fill(newRuleMode == 0 ? accentColor.opacity(0.22) : Color.clear)
                                            )
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        newRuleMode = 1
                                    } label: {
                                        Text("Nie usuwaj")
                                            .font(.system(size: 10.5, weight: newRuleMode == 1 ? .bold : .medium))
                                            .foregroundColor(newRuleMode == 1 ? accentColor : .white.opacity(0.60))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(
                                                RoundedRectangle(cornerRadius: 5)
                                                    .fill(newRuleMode == 1 ? accentColor.opacity(0.22) : Color.clear)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(2.5)
                                .background(Color.black.opacity(0.48))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                                )
                                .cornerRadius(6)

                                Button {
                                    addProtectionRule()
                                } label: {
                                    Label("Dodaj", systemImage: "plus")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.black.opacity(0.90))
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 5.5)
                                        .background(accentColor)
                                        .cornerRadius(6)
                                }
                                .buttonStyle(.plain)
                                .disabled(normalizeProtectionPattern(newRulePattern).isEmpty)
                                .opacity(normalizeProtectionPattern(newRulePattern).isEmpty ? 0.45 : 1.0)
                            }

                            // Lista wlasnych regul uzytkownika
                            Group {
                                if combinedUserRules.isEmpty {
                                    VStack(spacing: 4) {
                                        Image(systemName: "shield.checkered")
                                            .font(.system(size: 18))
                                            .foregroundColor(accentColor.opacity(0.55))
                                        Text("Brak własnych reguł użytkownika")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(.white.opacity(0.70))
                                        Text("Domyślna ochrona plików gracza (config.otml, hotkeys, minimapa, lootlista, .app) jest zawsze aktywna.")
                                            .font(.system(size: 9.8))
                                            .foregroundColor(.white.opacity(0.45))
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                } else {
                                    ScrollView(.vertical, showsIndicators: true) {
                                        LazyVStack(spacing: 5) {
                                            ForEach(combinedUserRules) { item in
                                                HStack(spacing: 8) {
                                                    Text(item.isDeleteRule ? "NIE USUWAJ" : "NIE ZMIENIAJ")
                                                        .font(.system(size: 9, weight: .heavy, design: .monospaced))
                                                        .foregroundColor(item.isDeleteRule ? Color(red: 0.56, green: 0.84, blue: 1.0) : accentColor)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2.5)
                                                        .background(
                                                            RoundedRectangle(cornerRadius: 4)
                                                                .fill((item.isDeleteRule ? Color(red: 0.35, green: 0.72, blue: 1.0) : accentColor).opacity(0.16))
                                                        )

                                                    Text(item.pattern)
                                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                                        .foregroundColor(.white.opacity(0.90))
                                                        .lineLimit(1)
                                                        .truncationMode(.middle)

                                                    Spacer()

                                                    Button {
                                                        removeProtectionRule(item)
                                                    } label: {
                                                        Image(systemName: "xmark")
                                                            .font(.system(size: 10, weight: .bold))
                                                            .foregroundColor(.white.opacity(0.55))
                                                            .frame(width: 20, height: 20)
                                                            .background(Color.white.opacity(0.06))
                                                            .cornerRadius(4)
                                                    }
                                                    .buttonStyle(.plain)
                                                    .help("Usuń regułę")
                                                }
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 5.5)
                                                .background(Color.white.opacity(0.04))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 6)
                                                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                                                )
                                                .cornerRadius(6)
                                            }
                                        }
                                        .padding(6)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.black.opacity(0.36))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(Color.white.opacity(0.09), lineWidth: 1)
                            )
                            .cornerRadius(7)

                            // Dolna belka karty ochrony: otworz JSON + wbudowane domyslne
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Button {
                                        onOpenProtectionFile()
                                    } label: {
                                        Label("Otwórz protection_rules.local.json", systemImage: "doc.text")
                                            .font(.system(size: 10.5, weight: .medium))
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .launcherHover(accentColor)

                                    Button {
                                        if animOn {
                                            withAnimation(.easeInOut(duration: 0.18)) {
                                                showBuiltInDefaults.toggle()
                                            }
                                        } else {
                                            showBuiltInDefaults.toggle()
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: showBuiltInDefaults ? "chevron.down" : "chevron.right")
                                                .font(.system(size: 9, weight: .bold))
                                            Text("Wbudowana ochrona (\(ProtectionRuleSet.builtInDefaults.doNotModify.count) reguł)")
                                                .font(.system(size: 10.5, weight: .medium))
                                        }
                                        .foregroundColor(accentColor.opacity(0.86))
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()
                                }

                                if showBuiltInDefaults {
                                    Text(ProtectionRuleSet.builtInDefaults.doNotModify.joined(separator: "  •  "))
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundColor(.white.opacity(0.52))
                                        .lineLimit(2)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color.white.opacity(0.035))
                                        .cornerRadius(5)
                                }
                            }
                        }
                    }
                    .transition(animOn ? .opacity.combined(with: .offset(x: 10)) : .identity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(animOn ? .spring(response: 0.28, dampingFraction: 0.80) : nil, value: activeTab)

            // Dolny pasek akcji: Przywroc + Pelne odinstalowanie (lewo) | Duzy Zapisz (srodek) | Niezapisane zmiany (prawo)
            ZStack {
                HStack(spacing: 8) {
                    Button {
                        if animOn {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                draft = AppPatchOptions()
                            }
                        } else {
                            draft = AppPatchOptions()
                        }
                        onSelectServerTheme("long")
                    } label: {
                        Label("Przywróć domyślne", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .launcherHover(.white)

                    Button {
                        onRequestFullUninstall()
                    } label: {
                        Label("Pełne odinstalowanie", systemImage: "trash")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(anyClientRunning ? .secondary : Color(red: 1.0, green: 0.48, blue: 0.48))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .disabled(anyClientRunning)
                    .launcherHover(.red, enabled: !anyClientRunning)
                    .help(
                        anyClientRunning
                            ? "Zamknij wszystkie uruchomione okna gry przed pełnym odinstalowaniem"
                            : "Usuwa launcher, pliki klientów i ustawienia"
                    )

                    Spacer()

                    if hasUnsavedChanges {
                        PulsingUnsavedBadgeView(color: accentColor)
                            .transition(
                                animOn
                                    ? .opacity.combined(with: .scale(scale: 0.88)).combined(with: .offset(x: 8))
                                    : .identity
                            )
                    } else {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle")
                                .font(.system(size: 11))
                            Text("Brak niezapisanych zmian")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundColor(.white.opacity(0.34))
                        .transition(.opacity)
                    }
                }

                if hasUnsavedChanges {
                    SaveHeroButtonView(
                        isUltraAccent: isUltraTheme,
                        accentColor: accentColor,
                        onTap: onSave
                    )
                    .transition(
                        animOn
                            ? .asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.84)).combined(with: .offset(y: 10)),
                                removal: .opacity.combined(with: .scale(scale: 0.90)).combined(with: .offset(y: 6))
                            )
                            : .identity
                    )
                }
            }
            .frame(height: 38)
            .animation(animOn ? .spring(response: 0.34, dampingFraction: 0.72) : nil, value: hasUnsavedChanges)
            .animation(animOn ? .easeInOut(duration: 0.22) : nil, value: isUltraTheme)
        }
        .padding(.horizontal, 22)
        .padding(.top, 9)
        .padding(.bottom, 8)
        .animation(animOn ? .easeInOut(duration: 0.24) : nil, value: isUltraTheme)
    }
}

struct ContentView: View {
    @StateObject private var model = LauncherModel()
    @State private var showUninstallConfirm = false
    @State private var showFullUninstallConfirm = false
    @State private var optionsDraft = AppPatchOptions()
    @State private var protectionDraft = ProtectionRuleSet()
    @State private var settingsThemeId: String = "long"
    @State private var showDiscardOptionsAlert = false

    private func openOptions(animated: Bool) {
        optionsDraft = model.appOptions
        protectionDraft = model.localProtection
        settingsThemeId = model.selectedId
        if animated {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                model.showAppOptions = true
            }
        } else {
            model.showAppOptions = true
        }
    }

    private func closeOptionsNow(animated: Bool) {
        if animated {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                model.showAppOptions = false
            }
        } else {
            model.showAppOptions = false
        }
    }

    private func attemptCloseOptions(animated: Bool) {
        if optionsDraft != model.appOptions || protectionDraft != model.localProtection {
            showDiscardOptionsAlert = true
        } else {
            closeOptionsNow(animated: animated)
        }
    }

    var body: some View {
        let p = model.selectedProfile
        let st = model.selectedState
        let runCnt = model.runningCounts[p.id] ?? 0
        let isUltra = p.isUltra
        let displayIsUltra = model.showAppOptions ? (settingsThemeId == "ultra") : isUltra
        let animOn = model.appOptions.enableAnimations && model.windowIsVisible
        let isInstalled = st.hasClientFiles || st.hasAppBundle
        let canUninstall = isInstalled && !model.isBusy && runCnt == 0
        let anyClientRunning = model.profiles.contains { (model.runningCounts[$0.id] ?? 0) > 0 }
        let themeAccent = displayIsUltra ? Color(red: 0.49, green: 0.94, blue: 0.25) : Color(red: 0.94, green: 0.72, blue: 0.28)

        VStack(spacing: 0) {
            ZStack {
                ZStack {
                    if let bgLong = FastAssetCache.shared.image("background.jpg", maxPixel: 1760) {
                        Image(nsImage: bgLong)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 880, height: 520)
                            .clipped()
                            .opacity(displayIsUltra ? 0.0 : 1.0)
                    }
                    if let bgUltra = FastAssetCache.shared.image("background_ultra.jpg", maxPixel: 1760) {
                        Image(nsImage: bgUltra)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 880, height: 520)
                            .clipped()
                            .opacity(displayIsUltra ? 1.0 : 0.0)
                    }
                }
                .background(Color.black)
                .animation(animOn ? .easeInOut(duration: 0.26) : nil, value: displayIsUltra)

                LinearGradient(
                    colors: [Color.black.opacity(0.32), Color.black.opacity(0.20), Color.black.opacity(0.78)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Color.black
                    .opacity(model.showAppOptions ? 0.56 : 0.0)
                    .animation(animOn ? .easeInOut(duration: 0.26) : nil, value: model.showAppOptions)
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    ZStack {
                        // Glowny widok launchera
                        ZStack(alignment: .bottom) {
                            HStack(alignment: .center, spacing: 18) {
                                ServerTileView(
                                    profile: model.profiles[0],
                                    state: model.states["long"] ?? ServerRuntimeState(),
                                    runningCount: model.runningCounts["long"] ?? 0,
                                    isSelected: model.selectedId == "long",
                                    onSelect: { model.selectedId = "long" }
                                )
                                .zIndex(2)

                                Spacer(minLength: 0)

                                VStack(spacing: 0) {
                                    ZStack {
                                        if let longImg = FastAssetCache.shared.image("logo_long.png", maxPixel: 480)
                                            ?? FastAssetCache.shared.image("logo.png", maxPixel: 480) {
                                            Image(nsImage: longImg)
                                                .resizable()
                                                .scaledToFit()
                                                .frame(height: 162)
                                                .shadow(color: .black.opacity(0.65), radius: 8, y: 4)
                                                .opacity(isUltra ? 0.0 : 1.0)
                                                .blur(radius: (isUltra && animOn) ? 9 : 0)
                                                .animation(animOn ? .easeOut(duration: 0.22) : nil, value: isUltra)
                                                .scaleEffect((isUltra && animOn) ? 0.78 : 1.0)
                                                .offset(x: (isUltra && animOn) ? -155 : 0)
                                                .animation(animOn ? .spring(response: 0.42, dampingFraction: 0.60) : nil, value: isUltra)
                                                .allowsHitTesting(false)
                                        }

                                        if let ultraImg = FastAssetCache.shared.image("icon_ultra.png", maxPixel: 480)
                                            ?? FastAssetCache.shared.image("logo_ultra.png", maxPixel: 480) {
                                            Image(nsImage: ultraImg)
                                                .resizable()
                                                .scaledToFit()
                                                .frame(height: 162)
                                                .shadow(color: .black.opacity(0.65), radius: 8, y: 4)
                                                .opacity(isUltra ? 1.0 : 0.0)
                                                .blur(radius: (!isUltra && animOn) ? 9 : 0)
                                                .animation(animOn ? .easeOut(duration: 0.22) : nil, value: isUltra)
                                                .scaleEffect(isUltra ? 1.14 : (animOn ? 1.14 * 0.78 : 1.14))
                                                .offset(x: (!isUltra && animOn) ? 155 : 0)
                                                .animation(animOn ? .spring(response: 0.42, dampingFraction: 0.60) : nil, value: isUltra)
                                                .allowsHitTesting(false)
                                        }
                                    }
                                    .frame(width: 280, height: 162)
                                    .mask(Rectangle().frame(width: 292, height: 260))
                                    .padding(.top, 6)

                                    MainActionButtonView(
                                        profile: p,
                                        state: st,
                                        isBusy: model.isBusy && model.activeBusyProfileId == p.id,
                                        isRecentlyCompleted: model.recentlyCompletedId == p.id,
                                        progressValue: model.progressValue,
                                        downloadedBytes: model.downloadBytesDone,
                                        totalBytes: model.downloadBytesTotal,
                                        speedMBps: model.downloadSpeedMBps,
                                        statusText: model.progressLabel,
                                        onCancel: { model.cancelActive() },
                                        runningCount: runCnt,
                                        onTap: {
                                            if st.needsUpdate {
                                                model.updateFiles(for: p)
                                            } else {
                                                model.launchClient(for: p)
                                            }
                                        }
                                    )
                                    .padding(.top, 8)

                                    Spacer(minLength: 8)

                                    VStack(spacing: 7) {
                                        Button {
                                            model.refreshAll()
                                        } label: {
                                            HStack(spacing: 5) {
                                                if model.isAnyChecking {
                                                    SpinningSymbolView(systemName: "arrow.clockwise", size: 11.5)
                                                } else {
                                                    Image(systemName: "arrow.clockwise")
                                                        .font(.system(size: 11.5, weight: .bold))
                                                }
                                                Text("Odśwież")
                                                    .font(.system(size: 12, weight: .semibold))
                                            }
                                            .frame(minWidth: 102)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(isUltra ? .green : .orange)
                                        .controlSize(.regular)
                                        .disabled(model.isBusy || model.isAnyChecking)
                                        .launcherHover(isUltra ? Color(red: 0.545, green: 0.890, blue: 0.227) : .orange, enabled: !(model.isBusy || model.isAnyChecking))

                                        HStack(spacing: 6) {
                                            Button {
                                                NSWorkspace.shared.open(model.folderURL(for: p))
                                            } label: {
                                                Label("Folder", systemImage: "folder")
                                                    .font(.system(size: 11.5, weight: .medium))
                                                    .frame(minWidth: isInstalled ? 74 : 102)
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                            .launcherHover(.white)

                                            if isInstalled {
                                                Button {
                                                    showUninstallConfirm = true
                                                } label: {
                                                    Label("Odinstaluj", systemImage: "trash")
                                                        .font(.system(size: 11.5, weight: .medium))
                                                        .foregroundColor(canUninstall ? Color(red: 1.0, green: 0.48, blue: 0.48) : .secondary)
                                                        .frame(minWidth: 84)
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)
                                                .disabled(!canUninstall)
                                                .launcherHover(.red, enabled: canUninstall)
                                                .help(
                                                    runCnt > 0
                                                        ? "Zamknij uruchomione okna \(p.title), aby odinstalować klienta"
                                                        : "Odinstaluj \(p.title) (usuwa pliki gry i \(p.appName))"
                                                )
                                            }
                                        }
                                        .animation(animOn ? .easeInOut(duration: 0.20) : nil, value: isInstalled)
                                    }
                                    .padding(.bottom, 14)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .zIndex(0)

                                Spacer(minLength: 0)

                                ServerTileView(
                                    profile: model.profiles[1],
                                    state: model.states["ultra"] ?? ServerRuntimeState(),
                                    runningCount: model.runningCounts["ultra"] ?? 0,
                                    isSelected: model.selectedId == "ultra",
                                    onSelect: { model.selectedId = "ultra" }
                                )
                                .zIndex(2)
                            }
                            .padding(.horizontal, 22)
                            .padding(.top, 16)
                            .padding(.bottom, 14)

                            VStack(spacing: 6) {
                                if st.cppExeChangedWarning {
                                    Text("⚠️ Watchdog C++: Admin zaktualizował .exe dla \(p.title) — sprawdź ewentualne nowe funkcje C++!")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(.yellow)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .background(Color.black.opacity(0.88))
                                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.orange, lineWidth: 1))
                                        .cornerRadius(6)
                                }
                            }
                            .padding(.bottom, 10)
                        }
                        .opacity(model.showAppOptions ? 0.0 : 1.0)
                        .scaleEffect(model.showAppOptions && animOn ? 0.955 : 1.0)
                        .blur(radius: model.showAppOptions && animOn ? 6 : 0)
                        .allowsHitTesting(!model.showAppOptions)
                        .environment(\.launcherAnimationsEnabled, animOn && !model.showAppOptions)

                        // Wbudowany ekran ustawien
                        if model.showAppOptions {
                            InlineOptionsView(
                                draft: $optionsDraft,
                                savedOptions: model.appOptions,
                                protectionDraft: $protectionDraft,
                                savedProtection: model.localProtection,
                                isUltraTheme: displayIsUltra,
                                anyClientRunning: anyClientRunning,
                                onSelectServerTheme: { newId in
                                    if animOn {
                                        withAnimation(.easeInOut(duration: 0.24)) {
                                            settingsThemeId = newId
                                        }
                                    } else {
                                        settingsThemeId = newId
                                    }
                                },
                                onOpenProtectionFile: {
                                    model.openLocalProtectionFile(fallbackRules: protectionDraft)
                                },
                                onRequestFullUninstall: {
                                    showFullUninstallConfirm = true
                                },
                                onSave: {
                                    model.appOptions = optionsDraft
                                    model.saveAndApplyAppOptions()
                                    model.saveLocalProtectionRules(protectionDraft)
                                    closeOptionsNow(animated: animOn)
                                }
                            )
                            .transition(
                                animOn
                                    ? .asymmetric(
                                        insertion: .opacity.combined(with: .scale(scale: 0.96)).combined(with: .offset(y: 12)),
                                        removal: .opacity.combined(with: .scale(scale: 0.97)).combined(with: .offset(y: 8))
                                    )
                                    : .identity
                            )
                            .zIndex(10)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(animOn ? .spring(response: 0.34, dampingFraction: 0.84) : nil, value: model.showAppOptions)

                    ZStack {
                        if let smallLogo = FastAssetCache.shared.image("logo_company.png") {
                            Button {
                                if let url = URL(string: "https://xxxots.pl") {
                                    NSWorkspace.shared.open(url)
                                }
                            } label: {
                                Image(nsImage: smallLogo)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 28)
                                    .opacity(0.95)
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                            .launcherHover(isUltra ? Color(red: 0.545, green: 0.890, blue: 0.227) : .orange)
                            .help("Otwórz stronę https://xxxots.pl")
                            .onHover { hovering in
                                if hovering {
                                    NSCursor.pointingHand.set()
                                } else {
                                    NSCursor.arrow.set()
                                }
                            }
                            .zIndex(1)
                        }

                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("macOS Native Launcher • v3.0")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.76))
                                Text("made by @barbeldesign")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundColor(.white.opacity(0.45))
                            }

                            Spacer()

                            HStack(spacing: 6) {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(Color.green)
                                        .frame(width: 6, height: 6)
                                    Text("Chroń .app")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundColor(.white.opacity(0.65))
                                }
                                .help("Chroń .app: AKTYWNE — aktualizacje nigdy nie nadpisują paczek .app")

                                Button {
                                    if model.showAppOptions {
                                        attemptCloseOptions(animated: animOn)
                                    } else {
                                        openOptions(animated: animOn)
                                    }
                                } label: {
                                    Label(
                                        model.showAppOptions ? "Wróć" : "Opcje .app",
                                        systemImage: model.showAppOptions ? "chevron.left" : "gearshape"
                                    )
                                    .font(.system(size: 11, weight: model.showAppOptions ? .bold : .medium))
                                    .foregroundColor(model.showAppOptions ? themeAccent : .white)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5)
                                        .stroke(themeAccent.opacity(model.showAppOptions ? 0.78 : 0.0), lineWidth: 1)
                                )
                                .launcherHover(themeAccent)

                                Button {
                                    model.syncBuild(for: p, runNinjaIfDev: true)
                                } label: {
                                    Label("Napraw .app", systemImage: "wrench.and.screwdriver")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(model.isBusy)
                                .launcherHover(.cyan, enabled: !model.isBusy)
                                .help(model.isDevEnvironment
                                    ? "Tryb DEV: kompiluje C++ (ninja), aktualizuje szablon portable i naprawia \(p.appName)"
                                    : "Naprawia i ponownie podpisuje \(p.appName) z wbudowanego szablonu")

                                Button {
                                    model.showLogs.toggle()
                                } label: {
                                    HStack(spacing: 3) {
                                        Text("Log")
                                        Image(systemName: model.showLogs ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 9, weight: .bold))
                                    }
                                    .font(.system(size: 11, weight: .medium))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .launcherHover(.white)
                            }
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.62))
                }
            }
            .frame(width: 880, height: 520)
            .clipped()

            if model.showLogs {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.white.opacity(0.14))
                        .frame(height: 1)

                    HStack {
                        Label("Log launchera", systemImage: "terminal")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(.white.opacity(0.65))
                        Spacer()
                        Text("\(model.logs.count) wpisów")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.white.opacity(0.4))
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 4)

                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 2) {
                                ForEach(model.logs) { line in
                                    Text(line.text)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundColor(.white.opacity(0.90))
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .id(line.id)
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 6)
                        }
                        .onAppear {
                            if let last = model.logs.last {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                        .onChange(of: model.logs.last?.id) { _, newId in
                            if let lastId = newId {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }
                }
                .frame(width: 880, height: 156)
                .background(Color(red: 0.05, green: 0.05, blue: 0.06))
            }
        }
        .frame(width: 880, height: model.showLogs ? 676 : 520, alignment: .top)
        .environment(\.launcherAnimationsEnabled, animOn)
        .background(
            WindowConfigurator { visible in
                if model.windowIsVisible != visible {
                    model.windowIsVisible = visible
                }
            }
        )
        .preferredColorScheme(.dark)
        .focusEffectDisabled()
        .onExitCommand {
            guard model.showAppOptions else { return }
            attemptCloseOptions(animated: animOn)
        }
        .onAppear {
            FastAssetCache.shared.prewarm()
            DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
        .alert("Odinstalować \(p.title)?", isPresented: $showUninstallConfirm) {
            Button("Anuluj", role: .cancel) { }
            Button("Odinstaluj", role: .destructive) {
                model.uninstallClient(for: p)
            }
        } message: {
            Text("Usunie folder \(model.folderURL(for: p).lastPathComponent) (pliki gry i \(p.appName)) oraz zapisany stan wersji. Tej operacji nie można cofnąć.")
        }
        .alert("Pełne odinstalowanie XXXOTS Launcher?", isPresented: $showFullUninstallConfirm) {
            Button("Anuluj", role: .cancel) { }
            Button("Usuń wszystko", role: .destructive) {
                model.fullUninstall()
            }
        } message: {
            Text("Usunie oba klienty (XXXOTS Long i XXXOTS ULTRA), zapisane ustawienia oraz aplikację launchera. Tej operacji nie można cofnąć.")
        }
        .alert("Niezapisane zmiany", isPresented: $showDiscardOptionsAlert) {
            Button("Nie", role: .cancel) { }
            Button("Tak", role: .destructive) {
                closeOptionsNow(animated: animOn)
            }
        } message: {
            Text("Czy na pewno chcesz wyjść z ustawień bez zapisywania zmian?")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct XXXOTSMacLauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    var body: some Scene {
        WindowGroup("XXXOTS Launcher for MacOS") {
            ContentView()
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
