import Foundation

// MARK: - Klient HTTP z obsluga Range i anulowaniem

final class RangeHTTPClient: NSObject, URLSessionDataDelegate {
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

    /// Zrywa silną referencję URLSession -> delegate i anuluje aktywne zadania.
    func invalidate() {
        lock.lock()
        cancelled = true
        let active = tasks.values.map { $0.task }
        lock.unlock()
        for t in active {
            t.cancel()
        }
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

        if response.expectedContentLength > 0 && response.expectedContentLength > state.maxBytes {
            state.customError = NSError(domain: "RANGE", code: -4, userInfo: [NSLocalizedDescriptionKey: "Przekroczono maksymalny rozmiar odpowiedzi (\(state.maxBytes) B)"])
            completionHandler(.cancel)
            return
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

    // MARK: - Strumieniowe pobieranie z twardym limitem maxBytes w locie

    private final class BoundedHTTPFetchDelegate: NSObject, URLSessionDataDelegate {
        private let lock = NSLock()
        private let semaphore = DispatchSemaphore(value: 0)
        private let maxBytes: Int64
        private let acceptAnyHTTPStatus: Bool
        private var buffer = Data()
        private var statusCode: Int? = nil
        private var customError: Error? = nil
        private var completionError: Error? = nil
        private var completed = false

        init(maxBytes: Int64, acceptAnyHTTPStatus: Bool) {
            self.maxBytes = maxBytes
            self.acceptAnyHTTPStatus = acceptAnyHTTPStatus
            super.init()
        }

        func wait(timeout: TimeInterval) -> DispatchTimeoutResult {
            semaphore.wait(timeout: .now() + timeout)
        }

        func snapshotResult() throws -> (data: Data, statusCode: Int) {
            lock.lock()
            defer { lock.unlock() }
            if let err = customError ?? completionError {
                throw err
            }
            guard let code = statusCode else {
                throw NSError(
                    domain: NSURLErrorDomain,
                    code: NSURLErrorBadServerResponse,
                    userInfo: [NSLocalizedDescriptionKey: "Nieprawidłowa odpowiedź serwera"]
                )
            }
            return (buffer, code)
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            guard let http = response as? HTTPURLResponse else {
                lock.lock()
                customError = NSError(
                    domain: NSURLErrorDomain,
                    code: NSURLErrorBadServerResponse,
                    userInfo: [NSLocalizedDescriptionKey: "Nieprawidłowa odpowiedź serwera"]
                )
                lock.unlock()
                completionHandler(.cancel)
                return
            }

            lock.lock()
            statusCode = http.statusCode
            if !acceptAnyHTTPStatus && !(200...299).contains(http.statusCode) {
                customError = NSError(
                    domain: "HTTP",
                    code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"]
                )
                lock.unlock()
                completionHandler(.cancel)
                return
            }
            if response.expectedContentLength > 0 && response.expectedContentLength > maxBytes {
                customError = NSError(
                    domain: "HTTP",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "Odpowiedź przekracza dozwolony limit (\(maxBytes) B)"]
                )
                lock.unlock()
                completionHandler(.cancel)
                return
            }
            lock.unlock()
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            lock.lock()
            let nextCount = Int64(buffer.count) + Int64(data.count)
            if nextCount > maxBytes {
                customError = NSError(
                    domain: "HTTP",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "Odpowiedź przekracza dozwolony limit (\(maxBytes) B)"]
                )
                lock.unlock()
                dataTask.cancel()
                return
            }
            buffer.append(data)
            lock.unlock()
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            lock.lock()
            if !completed {
                completed = true
                completionError = error
                lock.unlock()
                semaphore.signal()
            } else {
                lock.unlock()
            }
        }
    }

    static func fetchBounded(
        url: URL,
        maxBytes: Int64,
        timeout: TimeInterval,
        userAgent: String = Tuning.userAgent,
        extraHeaders: [String: String] = [:],
        acceptAnyHTTPStatus: Bool = false
    ) throws -> (data: Data, statusCode: Int) {
        let delegate = BoundedHTTPFetchDelegate(maxBytes: maxBytes, acceptAnyHTTPStatus: acceptAnyHTTPStatus)
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "com.xxxots.launcher.http.bounded"

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 1.5
        cfg.waitsForConnectivity = false
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData

        let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: queue)
        defer { session.invalidateAndCancel() }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        for (field, value) in extraHeaders {
            req.setValue(value, forHTTPHeaderField: field)
        }

        let task = session.dataTask(with: req)
        task.resume()

        if delegate.wait(timeout: timeout + 2.0) == .timedOut {
            task.cancel()
            throw NSError(
                domain: NSURLErrorDomain,
                code: NSURLErrorTimedOut,
                userInfo: [NSLocalizedDescriptionKey: "Przekroczono czas oczekiwania na połączenie"]
            )
        }

        return try delegate.snapshotResult()
    }
}
