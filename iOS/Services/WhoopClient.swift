import AuthenticationServices
import Foundation
import RingsCore
import UIKit

enum WhoopClientError: LocalizedError {
    case server(Int)
    case cancelled
    case denied(String)

    var errorDescription: String? {
        switch self {
        case .server(let code): return "Сервер ответил \(code). Попробуйте позже."
        case .cancelled: return "Вход в WHOOP отменён."
        case .denied(let reason): return "WHOOP не выдал доступ (\(reason))."
        }
    }
}

/// Talks to our backend (WHOOP OAuth + data proxy). The WHOOP client secret never touches the device.
@MainActor
final class WhoopClient: ObservableObject {
    static let shared = WhoopClient()

    @Published private(set) var connected = UserDefaults.standard.bool(forKey: "whoopConnected") {
        didSet { UserDefaults.standard.set(connected, forKey: "whoopConnected") }
    }
    @Published private(set) var busy = false

    private let baseURL: URL = {
        let raw = Bundle.main.object(forInfoDictionaryKey: "BACKEND_BASE_URL") as? String ?? "https://rings-tracker.vercel.app"
        return URL(string: raw) ?? URL(string: "https://rings-tracker.vercel.app")!
    }()
    private var authSession: ASWebAuthenticationSession?
    private var anchorProvider: AnchorProvider?

    // MARK: Install identity (random, no personal data)

    private var installId: String {
        if let id = Keychain.get("installId") { return id }
        let id = UUID().uuidString.lowercased()
        Keychain.set(id, for: "installId")
        return id
    }

    private var installSecret: String {
        if let secret = Keychain.get("installSecret") { return secret }
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let secret = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        Keychain.set(secret, for: "installSecret")
        return secret
    }

    private func ensureInstall() async throws {
        if Keychain.get("installRegistered") == "1" { return }
        var request = URLRequest(url: baseURL.appendingPathComponent("api/v1/install"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["installId": installId, "secret": installSecret])
        let (_, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 || status == 201 else { throw WhoopClientError.server(status) }
        Keychain.set("1", for: "installRegistered")
    }

    private func authorized(_ path: String, method: String = "GET", query: [URLQueryItem] = []) async throws -> (Data, Int) {
        try await ensureInstall()
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.setValue("Bearer \(installId).\(installSecret)", forHTTPHeaderField: "authorization")
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    // MARK: API

    func refreshStatus() async {
        guard let (data, status) = try? await authorized("api/v1/whoop/status"), status == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        connected = json["connected"] as? Bool ?? false
    }

    /// Opens WHOOP login in a secure browser sheet; returns when the backend redirected back.
    func connect() async throws {
        busy = true
        defer { busy = false }
        let (data, status) = try await authorized("api/v1/whoop/connect", method: "POST")
        guard status == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = json["url"] as? String, let url = URL(string: raw) else { throw WhoopClientError.server(status) }

        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: AppConstants.urlScheme) { url, error in
                if let url { continuation.resume(returning: url) } else {
                    continuation.resume(throwing: (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
                                        ? WhoopClientError.cancelled : (error ?? WhoopClientError.cancelled))
                }
            }
            let provider = AnchorProvider(anchor: UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor())
            anchorProvider = provider
            session.presentationContextProvider = provider
            session.prefersEphemeralWebBrowserSession = false
            authSession = session
            session.start()
        }
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if items.first(where: { $0.name == "status" })?.value == "ok" {
            connected = true
        } else {
            throw WhoopClientError.denied(items.first(where: { $0.name == "reason" })?.value ?? "ошибка")
        }
    }

    /// `nil` when WHOOP is not connected.
    func summary(from: Date, to: Date, calendar: Calendar = .current) async throws -> WhoopSummary? {
        guard connected else { return nil }
        let (data, status) = try await authorized("api/v1/whoop/summary", query: [
            URLQueryItem(name: "from", value: DayKey.string(from, calendar: calendar)),
            URLQueryItem(name: "to", value: DayKey.string(to, calendar: calendar)),
            URLQueryItem(name: "tz", value: calendar.timeZone.identifier),
        ])
        if status == 409 {
            connected = false
            return nil
        }
        guard status == 200 else { throw WhoopClientError.server(status) }
        let summary = try JSONDecoder.rings.decode(WhoopSummary.self, from: data)
        if !summary.connected { connected = false }
        return summary.connected ? summary : nil
    }

    /// Revokes WHOOP access and deletes tokens + cached WHOOP data on the server.
    func disconnect() async throws {
        let (_, status) = try await authorized("api/v1/whoop", method: "DELETE")
        guard status == 204 || status == 200 else { throw WhoopClientError.server(status) }
        connected = false
    }

    /// Deletes this install and everything linked to it on the server.
    func deleteEverything() async {
        if Keychain.get("installRegistered") == "1" {
            _ = try? await authorized("api/v1/install", method: "DELETE")
        }
        for key in ["installId", "installSecret", "installRegistered"] { Keychain.delete(key) }
        connected = false
    }
}

/// Window the WHOOP login sheet is presented from (captured on the main actor).
final class AnchorProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let anchor: ASPresentationAnchor

    init(anchor: ASPresentationAnchor) {
        self.anchor = anchor
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        anchor
    }
}

enum DayKey {
    static func string(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
