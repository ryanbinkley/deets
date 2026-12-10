import Foundation
import Security
import SwiftUI
import AuthenticationServices
import DeetsCore

/// The connection to an Oura account, for what Oura doesn't write to Apple Health: sleep score,
/// restfulness and HRV.
///
/// Signing in goes through Deets' small helper (`server/oura`), which holds the app's Oura secret.
/// The access it hands back is kept in this iPhone's Keychain (not synced). Sleep data comes from
/// Oura's API straight to the phone and, like Apple Health data, is only kept in memory.
@MainActor
final class OuraLink: ObservableObject {
    static let shared = OuraLink()

    /// The helper's address from the build settings (`DEETS_OURA_HOST`); nil until it's set up, and
    /// then Connect Oura doesn't show.
    static let host: String? = {
        let value = (Bundle.main.object(forInfoDictionaryKey: "DeetsOuraHost") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || value.contains("$") ? nil : value
    }()

    var isAvailable: Bool { Self.host != nil || AppClock.isDemo }

    @Published private(set) var isConnected = false
    @Published private(set) var nights: [OuraNight] = []
    @Published private(set) var busy = false
    /// What went wrong, in words for the person ("Oura didn't answer. Try again in a moment.").
    @Published var problem: String?

    private var tokens: Tokens?
    private var loadedHistory = false

    private init() {
        if AppClock.isDemo {
            isConnected = true
            nights = DemoData.ouraNights(today: AppClock.today)
        } else {
            tokens = Tokens.saved
            isConnected = tokens != nil
        }
    }

    // MARK: Signing in

    func connect(using session: WebAuthenticationSession) async {
        guard !AppClock.isDemo, let host = Self.host else { return }
        problem = nil
        busy = true
        defer { busy = false }
        let state = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "")
        var start = URLComponents()
        start.scheme = "https"
        start.host = host
        start.path = "/oura/start"
        start.queryItems = [URLQueryItem(name: "state", value: state)]
        do {
            let callback = try await session.authenticate(using: start.url!, callbackURLScheme: "deets",
                                                          preferredBrowserSession: .ephemeral)
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let value = { (name: String) in items.first { $0.name == name }?.value }
            if value("error") == "access_denied" { return }
            guard value("state") == state, let code = value("code"), !code.isEmpty else {
                problem = "Oura didn’t finish signing in. Try again."
                return
            }
            tokens = try await helper("token", ["code": code])
            tokens?.save()
            isConnected = true
            loadedHistory = false
            await load()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            problem = "Couldn’t connect to Oura. Check your connection and try again."
        }
    }

    func disconnect() {
        Tokens.delete()
        tokens = nil
        isConnected = false
        nights = []
        loadedHistory = false
        problem = nil
    }

    // MARK: Sleep

    /// The last few weeks first (for last night and the plans), then the rest of this year and last.
    func load() async {
        guard !AppClock.isDemo, isConnected else { return }
        let today = AppClock.today
        do {
            try await fetch(from: today.adding(days: -40), through: today.adding(days: 1))
            if !loadedHistory {
                try await fetch(from: Day(year: today.year - 1, month: 1, day: 1), through: today.adding(days: -40))
                loadedHistory = true
            }
            problem = nil
        } catch OuraError.signedOut {
            disconnect()
            problem = "Oura signed Deets out. Connect again to bring back score and restfulness."
        } catch {
            problem = "Oura didn’t answer. Your sleep from Apple Health is still here."
        }
    }

    private func fetch(from: Day, through: Day) async throws {
        async let sleep: [OuraSleep] = pages("sleep", from: from, through: through)
        async let daily: [OuraDailySleep] = pages("daily_sleep", from: from, through: through)
        let fresh = OuraNight.nights(sleep: try await sleep, daily: try await daily)
        var all = Dictionary(nights.map { ($0.night, $0) }, uniquingKeysWith: { _, b in b })
        for n in fresh { all[n.night] = n }
        nights = all.values.sorted { $0.night < $1.night }
    }

    private func pages<Item: Codable & Sendable>(_ path: String, from: Day, through: Day) async throws -> [Item] {
        var out: [Item] = []
        var next: String?
        repeat {
            var c = URLComponents(string: "https://api.ouraring.com/v2/usercollection/\(path)")!
            c.queryItems = [URLQueryItem(name: "start_date", value: from.key), URLQueryItem(name: "end_date", value: through.key)]
            if let next { c.queryItems?.append(URLQueryItem(name: "next_token", value: next)) }
            let page: OuraPage<Item> = try await get(c.url!)
            out += page.data
            next = page.nextToken
        } while next != nil
        return out
    }

    private func get<T: Decodable>(_ url: URL, retried: Bool = false) async throws -> T {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 && !retried {
            tokens?.expires = .distantPast
            return try await get(url, retried: true)
        }
        if status == 401 || status == 403 { throw OuraError.signedOut }
        guard status == 200 else { throw OuraError.http(status) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// A current access token, renewed through the helper when it's about to run out.
    private func accessToken() async throws -> String {
        guard let current = tokens else { throw OuraError.signedOut }
        if current.expires > Date().addingTimeInterval(120) { return current.access }
        guard let refresh = current.refresh else { throw OuraError.signedOut }
        do {
            var renewed = try await helper("refresh", ["refresh_token": refresh])
            // Oura's refresh tokens work once; if it didn't send a new one, keep the old.
            if renewed.refresh == nil { renewed.refresh = refresh }
            tokens = renewed
            renewed.save()
            return renewed.access
        } catch OuraError.http(let status) where (400..<500).contains(status) {
            throw OuraError.signedOut
        }
    }

    private func helper(_ path: String, _ body: [String: String]) async throws -> Tokens {
        guard let host = Self.host, let url = URL(string: "https://\(host)/oura/\(path)") else { throw OuraError.signedOut }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw OuraError.http(status) }
        let answer = try JSONDecoder().decode(TokenAnswer.self, from: data)
        return Tokens(access: answer.accessToken, refresh: answer.refreshToken,
                      expires: Date().addingTimeInterval(answer.expiresIn ?? 86_400))
    }
}

private enum OuraError: Error {
    case signedOut
    case http(Int)
}

private struct TokenAnswer: Decodable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Double?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token", refreshToken = "refresh_token", expiresIn = "expires_in"
    }
}

/// Oura access, kept in the Keychain on this iPhone only.
private struct Tokens: Codable {
    var access: String
    var refresh: String?
    var expires: Date

    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "deets.oura",
        kSecAttrAccount as String: "tokens",
    ]

    static var saved: Tokens? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Tokens.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.delete()
        var q = Self.query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
