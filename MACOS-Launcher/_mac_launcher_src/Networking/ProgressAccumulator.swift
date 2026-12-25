import Foundation

// MARK: - Akumulator postepu pobierania (watkowo bezpieczny)

final class ProgressAccumulator {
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
