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
/// Oura's API straight to the phone, and a copy stays on this iPhone (see `SleepCache`) so Sleep
/// opens straight away; disconnecting deletes it.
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
    /// True once the first load since launch has finished (or failed), so Sleep can tell "still
    /// coming" from "nothing there".
    @Published private(set) var fetchedOnce = false

    private var tokens: Tokens?
    private var loadedHistory = false
    /// What Oura sent, kept so each new batch adds to the nights rather than replacing them.
    private var sleepDocs: [String: OuraSleep] = [:]
    private var dailyDocs: [String: OuraDailySleep] = [:]
    private var lastLoad: Date?
    private var running: Task<Void, Never>?
    /// The sign-in renewal under way: Oura's refresh tokens work once, so requests share one renewal.
    private var renewing: Task<Tokens, Error>?
    private var restoring: Task<Void, Never>?

    private init() {
        if AppClock.isDemo {
            isConnected = true
            nights = DemoData.ouraNights(today: AppClock.today)
            fetchedOnce = true
        } else {
            tokens = Tokens.saved
            isConnected = tokens != nil
            if tokens == nil { SleepCache.delete(SleepCache.oura) }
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
            sleepDocs = [:]
            dailyDocs = [:]
            await load(force: true)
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
        sleepDocs = [:]
        dailyDocs = [:]
        loadedHistory = false
        lastLoad = nil
        problem = nil
        activityScores = nil
        SleepCache.delete(SleepCache.oura)
    }

    // MARK: Sleep

    /// First every score since five Januaries ago (small) and this year's nights, so Nights and This
    /// Year fill in together; then the older years' nights, a year per request, all at once. After
    /// that, only the last few weeks, at most every ten minutes, and one load at a time.
    func load(force: Bool = false) async {
        guard !AppClock.isDemo, isConnected else { return }
        await restore()
        if let running {
            await running.value
            return
        }
        if !force, let lastLoad, Date().timeIntervalSince(lastLoad) < 10 * 60 { return }
        let task = Task { await self.fetchAll() }
        running = task
        await task.value
        running = nil
    }

    private func fetchAll() async {
        let today = AppClock.today
        let tomorrow = today.adding(days: 1)
        let firstYear = today.year - 5
        do {
            if loadedHistory {
                let recent = today.adding(days: -40)
                try await fetch(sleepFrom: recent, dailyFrom: recent, through: tomorrow)
            } else {
                try await fetch(sleepFrom: Day(year: today.year, month: 1, day: 1),
                                dailyFrom: Day(year: firstYear, month: 1, day: 1), through: tomorrow)
                fetchedOnce = true
                saveCache()
                let years = Array(firstYear..<today.year)
                let older = await withTaskGroup(of: [OuraSleep]?.self, returning: ([OuraSleep], Bool).self) { group in
                    for year in years {
                        group.addTask {
                            try? await self.pages("sleep", from: Day(year: year, month: 1, day: 1),
                                                  through: Day(year: year, month: 12, day: 31))
                        }
                    }
                    var docs: [OuraSleep] = []
                    var missed = false
                    for await batch in group {
                        if let batch { docs += batch } else { missed = true }
                    }
                    return (docs, missed)
                }
                add(sleep: older.0, daily: [])
                await rebuild()
                // A year that didn't come is asked for again next time.
                loadedHistory = !older.1
            }
            lastLoad = Date()
            problem = nil
            saveCache()
        } catch OuraError.signedOut {
            disconnect()
            problem = "Oura signed JoshDeets out. Connect again to bring back your sleep score."
        } catch {
            problem = "Oura didn’t answer. Your sleep from Apple Health is still here."
        }
        fetchedOnce = true
    }

    private func fetch(sleepFrom: Day, dailyFrom: Day, through: Day) async throws {
        async let sleep: [OuraSleep] = pages("sleep", from: sleepFrom, through: through)
        async let daily: [OuraDailySleep] = pages("daily_sleep", from: dailyFrom, through: through)
        let (s, d) = try await (sleep, daily)
        add(sleep: s, daily: d)
        await rebuild()
    }

    /// What Oura sent last time, from the copy on this iPhone, shown at once while new nights come.
    private func restore() async {
        if restoring == nil { restoring = Task { await self.readCache() } }
        await restoring?.value
    }

    private func readCache() async {
        let cache = await Task.detached(priority: .userInitiated) {
            SleepCache.load(OuraSleepCache.self, from: SleepCache.oura)
        }.value
        guard let cache, isConnected, sleepDocs.isEmpty, dailyDocs.isEmpty else { return }
        add(sleep: cache.sleep, daily: cache.daily)
        loadedHistory = cache.hasHistory
        await rebuild()
        fetchedOnce = true
    }

    private func saveCache() {
        let cache = OuraSleepCache(sleep: Array(sleepDocs.values), daily: Array(dailyDocs.values), hasHistory: loadedHistory)
        Task.detached(priority: .utility) { SleepCache.save(cache, as: SleepCache.oura) }
    }

    private func add(sleep: [OuraSleep], daily: [OuraDailySleep]) {
        for doc in sleep { sleepDocs[doc.day + "|" + doc.bedtimeStart] = doc }
        for doc in daily { dailyDocs[doc.day] = doc }
    }

    /// The nights, from everything Oura has sent, worked out off the main thread.
    private func rebuild() async {
        let sleep = Array(sleepDocs.values)
        let daily = Array(dailyDocs.values)
        nights = await Task.detached(priority: .userInitiated) { OuraNight.nights(sleep: sleep, daily: daily) }.value
    }

    // MARK: Activity

    private var activityScores: (from: Day, through: Day, scores: [Day: Int], at: Date)?

    /// Oura's daily activity scores, `from` through `through`, to set beside Deets' active days.
    /// Straight from Oura and kept in memory only (ten minutes); nil when Oura isn't connected or
    /// didn't answer. Unlike sleep, a failure here never signs Oura out.
    func activityScores(from: Day, through: Day) async -> [Day: Int]? {
        if AppClock.isDemo {
            return DemoData.ouraActivity(today: AppClock.today).filter { (d: Day, _: Int) -> Bool in d >= from && d <= through }
        }
        guard isConnected else { return nil }
        if let kept = activityScores, kept.from == from, kept.through == through,
           Date().timeIntervalSince(kept.at) < 10 * 60 {
            return kept.scores
        }
        do {
            let docs: [OuraDailyActivity] = try await pages("daily_activity", from: from, through: through.adding(days: 1))
            let scores = OuraDailyActivity.scores(docs).filter { (d: Day, _: Int) -> Bool in d >= from && d <= through }
            activityScores = (from, through, scores, Date())
            return scores
        } catch {
            return nil
        }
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

    private func get<T: Decodable & Sendable>(_ url: URL, retried: Bool = false) async throws -> T {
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
        // Years of nights is megabytes of JSON: read it off the main thread.
        return try await Task.detached(priority: .userInitiated) { try JSONDecoder().decode(T.self, from: data) }.value
    }

    /// A current access token, renewed through the helper when it's about to run out. Requests that
    /// need it at the same moment share one renewal, since a refresh token works only once.
    private func accessToken() async throws -> String {
        guard let current = tokens else { throw OuraError.signedOut }
        if current.expires > Date().addingTimeInterval(120) { return current.access }
        if let renewing { return try await renewing.value.access }
        guard let refresh = current.refresh else { throw OuraError.signedOut }
        let task = Task { () throws -> Tokens in
            var renewed = try await self.helper("refresh", ["refresh_token": refresh])
            // Oura's refresh tokens work once; if it didn't send a new one, keep the old.
            if renewed.refresh == nil { renewed.refresh = refresh }
            return renewed
        }
        renewing = task
        defer { renewing = nil }
        do {
            let renewed = try await task.value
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
