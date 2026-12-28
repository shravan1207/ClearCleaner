import AuthenticationServices
import Combine
import CryptoKit
import Foundation
import Security
import UIKit

enum YouTubePrivacy: String, CaseIterable, Identifiable {
    case `private` = "private"
    case unlisted = "unlisted"
    case `public` = "public"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .private: return "Private (safest backup)"
        case .unlisted: return "Unlisted"
        case .public: return "Public"
        }
    }
}

private enum KeychainStore {
    static let service = "com.iphonecleanerpro.youtube"

    static func save(_ value: String, forKey key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func read(forKey key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(forKey key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

private enum GooglePKCE {
    static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func generate() -> (verifier: String, challenge: String) {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = base64URLEncode(Data(bytes))
        let hash = SHA256.hash(data: Data(verifier.utf8))
        let challenge = base64URLEncode(Data(hash))
        return (verifier, challenge)
    }
}

private func formURLEncode(_ value: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
}

@MainActor
final class YouTubeAuthManager: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = YouTubeAuthManager()

    private let accessTokenKey = "access_token"
    private let refreshTokenKey = "refresh_token"
    private let expiryKey = "token_expiry"
    private let channelTitleKey = "channel_title"

    @Published var isSignedIn: Bool = false
    @Published var channelTitle: String = ""

    private var authSession: ASWebAuthenticationSession?

    private override init() {
        super.init()
        self.isSignedIn = KeychainStore.read(forKey: accessTokenKey) != nil || KeychainStore.read(forKey: refreshTokenKey) != nil
        self.channelTitle = KeychainStore.read(forKey: channelTitleKey) ?? ""
    }

    static func reversedClientId(from clientId: String) -> String? {
        let trimmed = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = ".apps.googleusercontent.com"
        guard trimmed.hasSuffix(suffix) else { return nil }
        let prefix = String(trimmed.dropLast(suffix.count))
        guard !prefix.isEmpty else { return nil }
        return "com.googleusercontent.apps.\(prefix)"
    }

    func signIn(clientId rawClientId: String) async throws {
        let clientId = rawClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let redirectScheme = Self.reversedClientId(from: clientId) else {
            throw NSError(
                domain: "iPhoneCleanerPro",
                code: 20,
                userInfo: [NSLocalizedDescriptionKey: "Enter a valid iOS OAuth Client ID ending in .apps.googleusercontent.com"]
            )
        }

        let redirectURI = "\(redirectScheme):/oauth2redirect"
        let pkce = GooglePKCE.generate()

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "https://www.googleapis.com/auth/youtube.upload https://www.googleapis.com/auth/youtube.readonly"),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent")
        ]

        guard let authURL = components.url else {
            throw NSError(domain: "iPhoneCleanerPro", code: 21, userInfo: [NSLocalizedDescriptionKey: "Could not build Google sign-in URL."])
        }

        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: redirectScheme
            ) { [weak self] url, error in
                let authManager = self
                Task { @MainActor in authManager?.authSession = nil }
                if let error = error {
                    continuation.resume(throwing: error)
                } else if let url = url {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: NSError(
                        domain: "iPhoneCleanerPro",
                        code: 22,
                        userInfo: [NSLocalizedDescriptionKey: "Google sign-in was cancelled."]
                    ))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.authSession = session
            session.start()
        }

        let queryItems = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems
        if let oauthError = queryItems?.first(where: { $0.name == "error" })?.value {
            throw NSError(domain: "iPhoneCleanerPro", code: 23, userInfo: [NSLocalizedDescriptionKey: "Google OAuth error: \(oauthError)"])
        }
        guard let code = queryItems?.first(where: { $0.name == "code" })?.value else {
            throw NSError(domain: "iPhoneCleanerPro", code: 24, userInfo: [NSLocalizedDescriptionKey: "Missing authorization code from Google."])
        }

        try await exchangeCodeForTokens(
            code: code,
            clientId: clientId,
            redirectURI: redirectURI,
            codeVerifier: pkce.verifier
        )

        self.isSignedIn = true
        await refreshChannelTitle(clientId: clientId)
    }

    func signOut() {
        KeychainStore.delete(forKey: accessTokenKey)
        KeychainStore.delete(forKey: refreshTokenKey)
        KeychainStore.delete(forKey: expiryKey)
        KeychainStore.delete(forKey: channelTitleKey)
        isSignedIn = false
        channelTitle = ""
    }

    func validAccessToken(clientId rawClientId: String) async throws -> String {
        let clientId = rawClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        if let token = KeychainStore.read(forKey: accessTokenKey),
           let expiryStr = KeychainStore.read(forKey: expiryKey),
           let expiry = TimeInterval(expiryStr),
           Date().timeIntervalSince1970 < (expiry - 60) {
            return token
        }

        guard let refreshToken = KeychainStore.read(forKey: refreshTokenKey) else {
            self.isSignedIn = false
            throw NSError(
                domain: "iPhoneCleanerPro",
                code: 25,
                userInfo: [NSLocalizedDescriptionKey: "Please sign in with Google in the Upload tab first."]
            )
        }

        return try await refreshAccessToken(refreshToken: refreshToken, clientId: clientId)
    }

    private func exchangeCodeForTokens(
        code: String,
        clientId: String,
        redirectURI: String,
        codeVerifier: String
    ) async throws {
        let params: [(String, String)] = [
            ("client_id", clientId),
            ("code", code),
            ("code_verifier", codeVerifier),
            ("redirect_uri", redirectURI),
            ("grant_type", "authorization_code")
        ]
        try await requestTokens(params: params)
    }

    private func refreshAccessToken(refreshToken: String, clientId: String) async throws -> String {
        let params: [(String, String)] = [
            ("client_id", clientId),
            ("refresh_token", refreshToken),
            ("grant_type", "refresh_token")
        ]
        return try await requestTokens(params: params)
    }

    @discardableResult
    private func requestTokens(params: [(String, String)]) async throws -> String {
        guard let url = URL(string: "https://oauth2.googleapis.com/token") else {
            throw NSError(domain: "iPhoneCleanerPro", code: 26, userInfo: [NSLocalizedDescriptionKey: "Invalid Google token URL."])
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = params.map { "\($0.0)=\(formURLEncode($0.1))" }.joined(separator: "&")
        request.httpBody = Data(body.utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "iPhoneCleanerPro", code: 27, userInfo: [NSLocalizedDescriptionKey: "No response from Google token server."])
        }

        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200...299).contains(http.statusCode), let accessToken = json?["access_token"] as? String else {
            let errDesc = (json?["error_description"] as? String)
                ?? (json?["error"] as? String)
                ?? String(data: data, encoding: .utf8)
                ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "iPhoneCleanerPro", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Google OAuth failed: \(errDesc)"])
        }

        let expiresIn = (json?["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        KeychainStore.save(accessToken, forKey: accessTokenKey)
        KeychainStore.save("\(Date().timeIntervalSince1970 + expiresIn)", forKey: expiryKey)
        if let refresh = json?["refresh_token"] as? String, !refresh.isEmpty {
            KeychainStore.save(refresh, forKey: refreshTokenKey)
        }
        return accessToken
    }

    func refreshChannelTitle(clientId: String) async {
        guard let token = try? await validAccessToken(clientId: clientId),
              let url = URL(string: "https://www.googleapis.com/youtube/v3/channels?part=snippet&mine=true") else {
            return
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let items = json["items"] as? [[String: Any]],
                  let snippet = items.first?["snippet"] as? [String: Any],
                  let title = snippet["title"] as? String else {
                return
            }
            self.channelTitle = title
            KeychainStore.save(title, forKey: channelTitleKey)
        } catch {
            // Non-fatal: user can still upload with youtube.upload scope
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        if let window = activeScene?.windows.first(where: { $0.isKeyWindow }) ?? activeScene?.windows.first {
            return window
        }
        return ASPresentationAnchor()
    }
}

final class YouTubeUploader: NSObject, URLSessionTaskDelegate {
    private var session: URLSession!
    private var progressHandler: ((Double, Int64, Int64) -> Void)?
    private var activeContinuation: CheckedContinuation<String, Error>?
    private var activeTask: URLSessionUploadTask?

    override init() {
        super.init()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 7200
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    private func mimeType(for fileURL: URL) -> String {
        switch fileURL.pathExtension.lowercased() {
        case "mp4", "m4v":
            return "video/mp4"
        case "mov", "qt":
            return "video/quicktime"
        default:
            return "video/*"
        }
    }

    func uploadVideo(
        fileURL: URL,
        title: String,
        privacy: YouTubePrivacy,
        accessToken: String,
        onProgress: @escaping (Double, Int64, Int64) -> Void
    ) async throws -> String {
        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        guard fileSize > 0 else {
            throw NSError(domain: "iPhoneCleanerPro", code: 30, userInfo: [NSLocalizedDescriptionKey: "Exported video file is empty."])
        }

        let contentType = mimeType(for: fileURL)
        let cleanTitle = String(title.prefix(95)).trimmingCharacters(in: .whitespacesAndNewlines)

        // Step 1: Start resumable upload session
        guard let initURL = URL(string: "https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status") else {
            throw NSError(domain: "iPhoneCleanerPro", code: 31, userInfo: [NSLocalizedDescriptionKey: "Invalid YouTube upload URL."])
        }

        let metadata: [String: Any] = [
            "snippet": [
                "title": cleanTitle.isEmpty ? "iPhone Backup Video" : cleanTitle,
                "description": "Uploaded directly from iPhone Cleaner Pro.",
                "categoryId": "22"
            ],
            "status": [
                "privacyStatus": privacy.rawValue
            ]
        ]

        var initRequest = URLRequest(url: initURL)
        initRequest.httpMethod = "POST"
        initRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        initRequest.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        initRequest.setValue("\(fileSize)", forHTTPHeaderField: "X-Upload-Content-Length")
        initRequest.setValue(contentType, forHTTPHeaderField: "X-Upload-Content-Type")
        initRequest.httpBody = try JSONSerialization.data(withJSONObject: metadata)

        let (initData, initResponse) = try await URLSession.shared.data(for: initRequest)
        guard let initHTTP = initResponse as? HTTPURLResponse else {
            throw NSError(domain: "iPhoneCleanerPro", code: 32, userInfo: [NSLocalizedDescriptionKey: "No response from YouTube API."])
        }

        guard (200...299).contains(initHTTP.statusCode),
              let locationStr = initHTTP.value(forHTTPHeaderField: "Location"),
              let uploadURL = URL(string: locationStr) else {
            let body = String(data: initData, encoding: .utf8) ?? ""
            if body.contains("quotaExceeded") {
                throw NSError(
                    domain: "iPhoneCleanerPro",
                    code: 403,
                    userInfo: [NSLocalizedDescriptionKey: "YouTube daily API upload quota exceeded (~6 videos/day on free Google Cloud projects). Try again tomorrow or use Upload PC."]
                )
            }
            throw NSError(
                domain: "iPhoneCleanerPro",
                code: initHTTP.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "YouTube upload init failed (HTTP \(initHTTP.statusCode)): \(body.prefix(300))"]
            )
        }

        // Step 2: Stream video bytes from disk to resumable session URL
        var putRequest = URLRequest(url: uploadURL)
        putRequest.httpMethod = "PUT"
        putRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        putRequest.setValue(contentType, forHTTPHeaderField: "Content-Type")
        putRequest.setValue("\(fileSize)", forHTTPHeaderField: "Content-Length")

        self.progressHandler = onProgress

        return try await withCheckedThrowingContinuation { continuation in
            self.activeContinuation = continuation
            let task = session.uploadTask(with: putRequest, fromFile: fileURL) { [weak self] data, response, error in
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
                    cont?.resume(throwing: NSError(domain: "iPhoneCleanerPro", code: 33, userInfo: [NSLocalizedDescriptionKey: "No response during YouTube upload."]))
                    return
                }
                guard (200...299).contains(http.statusCode) else {
                    let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    cont?.resume(throwing: NSError(
                        domain: "iPhoneCleanerPro",
                        code: http.statusCode,
                        userInfo: [NSLocalizedDescriptionKey: "YouTube upload failed (HTTP \(http.statusCode)): \(body.prefix(300))"]
                    ))
                    return
                }
                let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                let videoId = (json?["id"] as? String) ?? ""
                cont?.resume(returning: videoId)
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
