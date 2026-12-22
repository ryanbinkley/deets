import Foundation
import UIKit
import CryptoKit
import SwiftData
import DeetsCore

// Sharing with accountability partners, the owner's side. Each partner has their own share on the
// sharing server (server/share) and their own key. Deets builds a snapshot of the sections that
// partner may see, compresses it, seals it with their key and sends the sealed bytes. The server
// can't open them; only the partner's iPhone, which got the key in the invite link, can.

/// Secrets kept in this iPhone's Keychain (not synced): an owner's token and key per partner, and a
/// partner's read token and key per person they follow. Readable after the first unlock, so updates
/// can go out in the background.
enum ShareVault {
    static func save<T: Encodable>(_ value: T, service: String, account: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        delete(service: service, account: account)
        var q = query(service: service, account: account)
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func load<T: Decodable>(_ type: T.Type, service: String, account: String) -> T? {
        var q = query(service: service, account: account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func delete(service: String, account: String) {
        SecItemDelete(query(service: service, account: account) as CFDictionary)
    }

    private static func query(service: String, account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}

/// Compress, then seal with ChaCha20-Poly1305; and the reverse.
enum ShareSeal {
    static func newKey() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { (b: UnsafeRawBufferPointer) -> Data in Data(b) }
    }

    static func seal(_ snapshot: ShareSnapshot, key: Data) throws -> Data {
        let plain = try snapshot.encoded()
        let packed = try (plain as NSData).compressed(using: .lzfse) as Data
        return try ChaChaPoly.seal(packed, using: SymmetricKey(data: key)).combined
    }

    static func open(_ sealed: Data, key: Data) throws -> ShareSnapshot {
        let box = try ChaChaPoly.SealedBox(combined: sealed)
        let packed = try ChaChaPoly.open(box, using: SymmetricKey(data: key))
        let plain = try (packed as NSData).decompressed(using: .lzfse) as Data
        return try ShareSnapshot.decode(plain)
    }
}

/// The sharing server's routes.
enum ShareAPI {
    static var host: String? {
        let h = (Bundle.main.object(forInfoDictionaryKey: "DeetsShareHost") as? String)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return h.isEmpty || h.hasPrefix("$(") ? nil : h
    }

    struct Created: Decodable { let id: String; let ownerToken: String }
    struct Joined: Decodable { let readToken: String }
    /// Times are milliseconds since 1970, or nil.
    struct Summary: Decodable { let joined: Bool; let joinedAt: Double?; let readAt: Double?; let sentAt: Double? }

    enum Failure: Error { case notSetUp, refused(Int), offline }

    static func request(_ method: String, _ path: String, token: String? = nil, body: Data? = nil) async throws -> (Data, HTTPURLResponse) {
        guard let host, let url = URL(string: "https://\(host)\(path)") else { throw Failure.notSetUp }
        var r = URLRequest(url: url, timeoutInterval: 30)
        r.httpMethod = method
        r.cachePolicy = .reloadIgnoringLocalCacheData
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            r.httpBody = body
            r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: r)
            guard let http = response as? HTTPURLResponse else { throw Failure.offline }
            return (data, http)
        } catch let f as Failure {
            throw f
        } catch {
            throw Failure.offline
        }
    }

    static func date(_ ms: Double?) -> Date? { ms.map { Date(timeIntervalSince1970: $0 / 1000) } }
}

/// Someone the owner shares with, as listed on the owner's iPhone.
struct SharePartner: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var sections: [ShareSection]
    var createdAt: Date
    /// When they opened the invite; nil while it's waiting.
    var joinedAt: Date?
    /// When their Deets last fetched an update.
    var readAt: Date?
    var sentAt: Date?
    /// They stopped following (or the share is gone): nothing more is sent.
    var ended: Bool = false
}

private struct OwnerSecret: Codable {
    let ownerToken: String
    let key: Data
}

@MainActor
final class Sharing: ObservableObject {
    static let shared = Sharing()

    @Published private(set) var partners: [SharePartner] = []
    @Published private(set) var sending = false
    /// The drinks store, handed over at launch so updates can be built without a screen open.
    var container: ModelContainer?

    private static let partnersKey = "sharePartners"
    private static let vault = "deets.share.owner"
    private var lastSent: Date?
    /// What each partner was last sent (a hash of it), so unchanged stats aren't sent again and again.
    private var sentHash: [String: Data] = [:]
    private var running: Task<Void, Never>?

    var isAvailable: Bool { ShareAPI.host != nil }
    var hasPartners: Bool { partners.contains { (p: SharePartner) -> Bool in !p.ended } }

    private init() {
        if AppClock.isDemo {
            partners = DemoData.sharePartners(today: AppClock.today)
            return
        }
        if let data = UserDefaults.standard.data(forKey: Self.partnersKey),
           let saved = try? JSONDecoder().decode([SharePartner].self, from: data) {
            partners = saved
        }
    }

    /// The name partners see ("Alex"), as typed on the invite screen.
    var myName: String {
        get { UserDefaults.standard.string(forKey: "shareName") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "shareName"); objectWillChange.send() }
    }

    // MARK: Inviting and stopping

    /// Makes a share for someone new, sends them the first update, and returns the invite to send.
    func invite(name: String, sections: Set<ShareSection>) async throws -> ShareInvite {
        let (data, http) = try await ShareAPI.request("POST", "/v1/shares")
        guard http.statusCode == 201, let made = try? JSONDecoder().decode(ShareAPI.Created.self, from: data) else {
            throw ShareAPI.Failure.refused(http.statusCode)
        }
        let key = ShareSeal.newKey()
        ShareVault.save(OwnerSecret(ownerToken: made.ownerToken, key: key), service: Self.vault, account: made.id)
        let partner = SharePartner(id: made.id, name: name, sections: ShareSection.allCases.filter { sections.contains($0) },
                                   createdAt: .now)
        partners.append(partner)
        save()
        await send(to: [partner.id], force: true)
        ShareBackground.start()
        return ShareInvite(id: made.id, key: key, name: myName)
    }

    /// The invite again (to resend it while they haven't opened it yet).
    func invite(for id: String) -> ShareInvite? {
        guard let secret = ShareVault.load(OwnerSecret.self, service: Self.vault, account: id) else { return nil }
        return ShareInvite(id: id, key: secret.key, name: myName)
    }

    func setSections(_ sections: Set<ShareSection>, for id: String) {
        guard let i = partners.firstIndex(where: { (p: SharePartner) -> Bool in p.id == id }) else { return }
        partners[i].sections = ShareSection.allCases.filter { sections.contains($0) }
        save()
        Task { await send(to: [id], force: true) }
    }

    func rename(_ id: String, to name: String) {
        guard let i = partners.firstIndex(where: { (p: SharePartner) -> Bool in p.id == id }) else { return }
        partners[i].name = name
        save()
    }

    /// Stops sharing: the server wipes their copy, and their Deets says you've stopped.
    func stop(_ id: String) async {
        if let secret = ShareVault.load(OwnerSecret.self, service: Self.vault, account: id) {
            _ = try? await ShareAPI.request("DELETE", "/v1/shares/\(id)", token: secret.ownerToken)
        }
        ShareVault.delete(service: Self.vault, account: id)
        partners.removeAll { (p: SharePartner) -> Bool in p.id == id }
        sentHash[id] = nil
        save()
    }

    /// Whether each invite has been opened and when they last looked.
    func refreshStatus() async {
        for p in partners where !p.ended {
            guard let secret = ShareVault.load(OwnerSecret.self, service: Self.vault, account: p.id),
                  let reply = try? await ShareAPI.request("GET", "/v1/shares/\(p.id)/status", token: secret.ownerToken)
            else { continue }
            let (data, http) = reply
            if http.statusCode == 403 { mark(p.id, ended: true); continue }
            if let s = try? JSONDecoder().decode(ShareAPI.Summary.self, from: data) { apply(s, to: p.id) }
        }
    }

    // MARK: Sending

    /// Sends what's changed, at most every few minutes unless `force`. Called on opening the app,
    /// after logging, and when Apple Health wakes Deets in the background with new data.
    func sendIfDue(force: Bool = false) async {
        guard isAvailable, hasPartners, !AppClock.isDemo else { return }
        // Locked, Apple Health (and the copies kept on this iPhone) can't be read: wait for the unlock.
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        if !force, let lastSent, Date().timeIntervalSince(lastSent) < 5 * 60 { return }
        await send(to: partners.filter { (p: SharePartner) -> Bool in !p.ended }.map(\.id), force: force)
    }

    private func send(to ids: [String], force: Bool) async {
        if let running { await running.value }
        let task = Task { @MainActor in
            sending = true
            defer { sending = false }
            let wanted = Set(partners.filter { (p: SharePartner) -> Bool in ids.contains(p.id) }.flatMap(\.sections))
            guard let full = await ShareSnapshotBuilder.build(name: myName, sections: wanted, container: container) else { return }
            for id in ids {
                guard let p = partners.first(where: { (x: SharePartner) -> Bool in x.id == id }), !p.ended,
                      let secret = ShareVault.load(OwnerSecret.self, service: Self.vault, account: id) else { continue }
                let mine = full.only(Set(p.sections))
                let hash = Self.hash(mine)
                // Unchanged stats go again once an hour, so "updated" on their side stays honest.
                let stale = p.sentAt.map { (d: Date) -> Bool in Date().timeIntervalSince(d) > 3600 } ?? true
                if !force, !stale, sentHash[id] == hash { continue }
                guard let sealed = try? ShareSeal.seal(mine, key: secret.key),
                      let reply = try? await ShareAPI.request("PUT", "/v1/shares/\(id)", token: secret.ownerToken, body: sealed)
                else { continue }
                let (data, http) = reply
                if http.statusCode == 403 { mark(id, ended: true); continue }
                guard http.statusCode == 200 else { continue }
                sentHash[id] = hash
                if let s = try? JSONDecoder().decode(ShareAPI.Summary.self, from: data) { apply(s, to: id) }
            }
            lastSent = .now
        }
        running = task
        await task.value
        running = nil
    }

    private static func hash(_ s: ShareSnapshot) -> Data {
        var fixed = s
        fixed.sentAt = Date(timeIntervalSince1970: 0)
        let data = (try? fixed.encoded()) ?? Data()
        return Data(SHA256.hash(data: data))
    }

    private func apply(_ s: ShareAPI.Summary, to id: String) {
        guard let i = partners.firstIndex(where: { (p: SharePartner) -> Bool in p.id == id }) else { return }
        partners[i].joinedAt = ShareAPI.date(s.joinedAt)
        partners[i].readAt = ShareAPI.date(s.readAt)
        partners[i].sentAt = ShareAPI.date(s.sentAt)
        save()
    }

    private func mark(_ id: String, ended: Bool) {
        guard let i = partners.firstIndex(where: { (p: SharePartner) -> Bool in p.id == id }) else { return }
        partners[i].ended = ended
        save()
    }

    private func save() {
        guard !AppClock.isDemo, let data = try? JSONEncoder().encode(partners) else { return }
        UserDefaults.standard.set(data, forKey: Self.partnersKey)
    }
}

/// Gathers everything a snapshot holds from where the app keeps it: drinks from the store, the rest
/// from Apple Health (read fresh first) and the plans from settings.
@MainActor
enum ShareSnapshotBuilder {
    /// Nil when a section that's been read before hasn't loaded this time (say the phone locked
    /// part-way), so a partner is never sent an empty copy in place of a full one.
    static func build(name: String, sections: Set<ShareSection>, container: ModelContainer?) async -> ShareSnapshot? {
        let d = UserDefaults.standard
        if sections.contains(.sleep) { await SleepData.refresh() }
        if sections.contains(.activity) { await ActivityHealth.shared.refresh() }
        if sections.contains(.weight) { await WeightHealth.shared.refresh() }
        if sections.contains(.meditation) { await MindfulHealth.shared.refresh() }
        if sections.contains(.sleep), SleepHealth.shared.access == .asked, !SleepHealth.shared.loaded { return nil }
        if sections.contains(.activity), ActivityHealth.shared.access == .asked, !ActivityHealth.shared.loaded { return nil }
        if sections.contains(.weight), WeightHealth.shared.access == .asked, !WeightHealth.shared.loaded { return nil }
        if sections.contains(.meditation), MindfulHealth.shared.access == .asked, !MindfulHealth.shared.loaded { return nil }

        var s = ShareSnapshot(name: name, sentAt: .now)
        if sections.contains(.drinks), let context = container?.mainContext {
            s.drinks = drinks(context)
        }
        if sections.contains(.meditation) {
            s.meditation = .init(sessions: MindfulHealth.shared.sessions, plan: d.string(forKey: "meditationGoal") ?? "")
        }
        if sections.contains(.sleep) {
            let all = SleepNights(health: SleepHealth.shared.nights, oura: OuraLink.shared.nights)
            // Stage-by-stage detail stays on the phone: the screens only use each night's totals.
            let nights = all.days.compactMap { (day: Day) -> SleepNight? in
                guard var n = all.byNight[day] else { return nil }
                n.segments = []
                return n
            }
            s.sleep = .init(nights: nights, plans: d.string(forKey: "sleepPlans.v2") ?? "", oura: OuraLink.shared.isConnected)
        }
        if sections.contains(.activity) {
            s.activity = .init(days: ActivityHealth.shared.days, plans: d.string(forKey: ActivityPlansStore.key) ?? "")
        }
        if sections.contains(.weight) {
            s.weight = .init(weighIns: WeightHealth.shared.weighIns, plan: d.string(forKey: "weightPlan") ?? "",
                             dotLow: d.double(forKey: "weightDotLow"), dotHigh: d.double(forKey: "weightDotHigh"),
                             unit: WeightHealth.shared.unit.rawValue)
        }
        return s
    }

    static func drinks(_ context: ModelContext) -> ShareSnapshot.Drinks {
        let entries = ((try? context.fetch(FetchDescriptor<Entry>())) ?? []).map { (e: Entry) -> SharedDrink in
            SharedDrink(day: e.dayKey, loggedAt: e.loggedAt, kind: e.kindRaw, name: e.name, volumeML: e.volumeML,
                        abv: e.abv, count: e.count, note: e.note)
        }
        let checks = ((try? context.fetch(FetchDescriptor<RuleCheck>())) ?? []).map { (c: RuleCheck) -> SharedRuleCheck in
            SharedRuleCheck(day: c.dayKey, rule: c.rule, answer: c.answer, updatedAt: c.updatedAt)
        }
        let plans = ((try? context.fetch(FetchDescriptor<PlanRecord>())) ?? []).map { (r: PlanRecord) -> SharedPlanRecord in
            SharedPlanRecord(kind: r.kindRaw, plan: r.planData, createdAt: r.createdAt)
        }
        let years = ((try? context.fetch(FetchDescriptor<YearPlan>())) ?? []).map { (y: YearPlan) -> SharedYearPlan in
            SharedYearPlan(year: y.year, amount: y.amount)
        }
        return .init(entries: entries, checks: checks, plans: plans, yearPlans: years)
    }
}
