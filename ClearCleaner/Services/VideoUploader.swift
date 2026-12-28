import Foundation

final class VideoUploader: NSObject, URLSessionTaskDelegate {
    private var session: URLSession!
    private var progressHandler: ((Double, Int64, Int64) -> Void)?
    private var activeContinuation: CheckedContinuation<Void, Error>?
    private var activeTask: URLSessionUploadTask?

    override init() {
        super.init()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 3600
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    func upload(
        fileURL: URL,
        to serverBaseURLString: String,
        filename: String,
        assetId: String,
        onProgress: @escaping (Double, Int64, Int64) -> Void
    ) async throws {
        let trimmed = serverBaseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(
                domain: "ClearCleaner",
                code: 10,
                userInfo: [NSLocalizedDescriptionKey: "Enter your PC receiver URL in Settings first (e.g. http://192.168.1.5:8080)."]
            )
        }

        let normalized = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        let endpointString = normalized.hasSuffix("/upload") ? normalized : "\(normalized)/upload"
        guard let endpointURL = URL(string: endpointString),
              let scheme = endpointURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw NSError(
                domain: "ClearCleaner",
                code: 11,
                userInfo: [NSLocalizedDescriptionKey: "Invalid upload URL. Example: http://192.168.1.5:8080"]
            )
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "PUT"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let encodedName = filename.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? filename
        request.setValue(encodedName, forHTTPHeaderField: "X-Filename")
        request.setValue(assetId, forHTTPHeaderField: "X-Asset-Id")
        request.setValue("\(fileSize)", forHTTPHeaderField: "X-File-Size")

        self.progressHandler = onProgress

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.activeContinuation = continuation
            let task = session.uploadTask(with: request, fromFile: fileURL) { [weak self] data, response, error in
                guard let self = self else { return }
                let cont = self.activeContinuation
                self.activeContinuation = nil
                self.activeTask = nil
                self.progressHandler = nil

                if let error = error {
                    cont?.resume(throwing: error)
                    return
                }

                guard let http = response as? HTTPURLResponse else {
                    cont?.resume(throwing: NSError(
                        domain: "ClearCleaner",
                        code: 12,
                        userInfo: [NSLocalizedDescriptionKey: "No HTTP response from server."]
                    ))
                    return
                }

                guard (200...299).contains(http.statusCode) else {
                    let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    cont?.resume(throwing: NSError(
                        domain: "ClearCleaner",
                        code: http.statusCode,
                        userInfo: [NSLocalizedDescriptionKey: "Upload failed (HTTP \(http.statusCode)). \(body)"]
                    ))
                    return
                }

                cont?.resume(returning: ())
            }
            self.activeTask = task
            task.resume()
        }
    }

    func cancel() {
        activeTask?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend > 0 else { return }
        let ratio = min(1.0, max(0.0, Double(totalBytesSent) / Double(totalBytesExpectedToSend)))
        progressHandler?(ratio, totalBytesSent, totalBytesExpectedToSend)
    }
}
