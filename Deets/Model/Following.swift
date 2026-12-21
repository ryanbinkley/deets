import Foundation
import SwiftUI
import SwiftData
import DeetsCore

// Sharing, the partner's side: the people whose Deets someone follows. Joining an invite gets a read
// token from the sharing server (the link then stops working for anyone else); the key that opens the
// sealed copies came in the link itself. Both stay in this iPhone's Keychain. The last sealed copy is
// kept on the phone (complete file protection, no backups) so it opens straight away.

struct FollowedShare: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var joinedAt: Date
    /// When the owner's iPhone sent the copy we have, and when we last checked for a newer one.
    var sentAt: Date?
    var checkedAt: Date?
    /// They stopped sharing: the copy we had is gone.
    var ended: Bool = false
}

private struct ReaderSecret: Codable {
    let readToken: String
    let key: Data
}

@MainActor
final class Following: ObservableObject {
    static let shared = Following()

    @Published private(set) var shares: [FollowedShare] = []
    /// Opened copies, by share.
    @Published private(set) var snapshots: [String: ShareSnapshot] = [:]
    @Published private(set) var joining = false
    /// The share to show now (after opening an invite).
    @Published var showing: FollowedShare?
    @Published var problem: String?

    private static let sharesKey = "followedShares"
    private static let vault = "deets.share.reader"
    private var lastURL: (url: URL, at: Date)?

    private init() {
        if AppClock.isDemo {
            if AppClock.has("-following") {
                let s = DemoData.shareSnapshot(today: AppClock.today)
                let f = FollowedShare(id: "demo-share-0000000000", name: s.name, joinedAt: .now, sentAt: s.sentAt, checkedAt: .now)
                shares = [f]
                snapshots[f.id] = s
                showing = f
            }
            return
        }
        if let data = UserDefaults.standard.data(forKey: Self.sharesKey),
           let saved = try? JSONDecoder().decode([FollowedShare].self, from: data) {
            shares = saved
        }
        for f in shares where !f.ended { openCached(f.id) }
    }

    var isFollowing: Bool { !shares.isEmpty }

    // MARK: Invites

    /// A link that reached the app (tapped in Messages, or from the invite page).
    func open(_ url: URL) {
        let isInvite = (url.scheme == "deets" && url.host == "join") || (url.scheme == "https" && url.path.hasPrefix("/j/"))
        guard isInvite else { return }
        // The same link can arrive more than one way at launch; act once.
        if let last = lastURL, last.url == url, Date().timeIntervalSince(last.at) < 5 { return }
        lastURL = (url, .now)
        guard let invite = ShareInvite.parse(url) else {
            problem = "That link isn’t complete. Ask them to send it again."
            return
        }
        if let existing = shares.first(where: { (f: FollowedShare) -> Bool in f.id == invite.id }) {
            showing = existing
            return
        }
        Task { await join(invite) }
    }

    func join(_ invite: ShareInvite) async {
        joining = true
        defer { joining = false }
        do {
            let (data, http) = try await ShareAPI.request("POST", "/v1/shares/\(invite.id)/join")
            if http.statusCode == 409 {
                problem = "This invite has already been opened. Ask \(invite.name.isEmpty ? "them" : invite.name) to send a new one."
                return
            }
            guard http.statusCode == 200, let joined = try? JSONDecoder().decode(ShareAPI.Joined.self, from: data) else {
                problem = "Couldn’t open the invite just now. Try the link again in a moment."
                return
            }
            ShareVault.save(ReaderSecret(readToken: joined.readToken, key: invite.key), service: Self.vault, account: invite.id)
            let f = FollowedShare(id: invite.id, name: invite.name.isEmpty ? "Shared with you" : invite.name, joinedAt: .now)
            shares.append(f)
            save()
            ShareBackground.start()
            await refresh(f.id)
            showing = shares.first { (x: FollowedShare) -> Bool in x.id == f.id }
        } catch {
            problem = "Couldn’t reach JoshDeets’ sharing server. Check you’re online and tap the link again."
        }
    }

    // MARK: Updates

    func refreshAll() async {
        for f in shares where !f.ended { await refresh(f.id) }
    }

    func refresh(_ id: String) async {
        guard !AppClock.isDemo,
              let secret = ShareVault.load(ReaderSecret.self, service: Self.vault, account: id),
              let reply = try? await ShareAPI.request("GET", "/v1/shares/\(id)", token: secret.readToken)
        else { return }
        let (data, http) = reply
        update(id) { (f: inout FollowedShare) in f.checkedAt = .now }
        switch http.statusCode {
        case 200:
            guard let snapshot = try? ShareSeal.open(data, key: secret.key) else {
                problem = "This update needs a newer JoshDeets. Update the app to see it."
                return
            }
            snapshots[id] = snapshot
            writeCache(id, data)
            update(id) { (f: inout FollowedShare) in
                f.sentAt = snapshot.sentAt
                if !snapshot.name.isEmpty { f.name = snapshot.name }
            }
        case 403:
            // They stopped sharing.
            snapshots[id] = nil
            removeCache(id)
            update(id) { (f: inout FollowedShare) in f.ended = true }
        default:
            break
        }
    }

    /// Stop following: the server wipes the copy, and it's gone from this phone.
    func leave(_ id: String) async {
        if let secret = ShareVault.load(ReaderSecret.self, service: Self.vault, account: id) {
            _ = try? await ShareAPI.request("DELETE", "/v1/shares/\(id)/partner", token: secret.readToken)
        }
        ShareVault.delete(service: Self.vault, account: id)
        removeCache(id)
        snapshots[id] = nil
        shares.removeAll { (f: FollowedShare) -> Bool in f.id == id }
        if showing?.id == id { showing = nil }
        save()
    }

    // MARK: Keeping the last copy

    private func update(_ id: String, _ change: (inout FollowedShare) -> Void) {
        guard let i = shares.firstIndex(where: { (f: FollowedShare) -> Bool in f.id == id }) else { return }
        change(&shares[i])
        save()
    }

    private func save() {
        guard !AppClock.isDemo, let data = try? JSONEncoder().encode(shares) else { return }
        UserDefaults.standard.set(data, forKey: Self.sharesKey)
    }

    private static var folder: URL? {
        guard var dir = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true) else { return nil }
        dir.appendPathComponent("Shared", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }

    private func cacheURL(_ id: String) -> URL? { Self.folder?.appendingPathComponent("\(id).sealed") }

    private func writeCache(_ id: String, _ sealed: Data) {
        guard let url = cacheURL(id) else { return }
        try? sealed.write(to: url, options: [.atomic, .completeFileProtection])
    }

    private func removeCache(_ id: String) {
        guard let url = cacheURL(id) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func openCached(_ id: String) {
        guard let url = cacheURL(id), let sealed = try? Data(contentsOf: url),
              let secret = ShareVault.load(ReaderSecret.self, service: Self.vault, account: id),
              let snapshot = try? ShareSeal.open(sealed, key: secret.key) else { return }
        snapshots[id] = snapshot
    }
}

/// A partner's copy, ready for the usual screens: the Health stores filled with their numbers, an
/// in-memory store with their drinks, and their plans in a settings suite of their own.
@MainActor
final class PartnerStores: ObservableObject {
    let snapshot: ShareSnapshot
    let sleep: SleepHealth
    let activity: ActivityHealth
    let weight: WeightHealth
    let mindful: MindfulHealth
    let container: ModelContainer
    let defaults: UserDefaults

    init(id: String, snapshot: ShareSnapshot) {
        self.snapshot = snapshot
        sleep = SleepHealth(partner: snapshot.sleep?.nights ?? [])
        activity = ActivityHealth(partner: snapshot.activity?.days ?? [])
        weight = WeightHealth(partner: snapshot.weight?.weighIns ?? [],
                              unit: WeightUnit(rawValue: snapshot.weight?.unit ?? "") ?? .lb)
        mindful = MindfulHealth(partner: snapshot.meditation?.sessions ?? [])

        let suite = "deets.partner.\(id)"
        let d = UserDefaults(suiteName: suite) ?? .standard
        d.removePersistentDomain(forName: suite)
        // Their plans, under the keys the screens read; the viewer's own units and display choices.
        d.set(snapshot.meditation?.plan ?? "", forKey: "meditationGoal")
        d.set(snapshot.sleep?.plans ?? "", forKey: "sleepPlans.v2")
        d.set(snapshot.activity?.plans ?? "", forKey: ActivityPlansStore.key)
        d.set(snapshot.weight?.plan ?? "", forKey: "weightPlan")
        d.set(snapshot.weight?.dotLow ?? 0, forKey: "weightDotLow")
        d.set(snapshot.weight?.dotHigh ?? 0, forKey: "weightDotHigh")
        for key in ["units", "showWHO"] {
            if let v = UserDefaults.standard.object(forKey: key) { d.set(v, forKey: key) }
        }
        defaults = d

        let schema = Schema([Entry.self, YearPlan.self, UsualOverride.self, PlanRecord.self, RuleCheck.self])
        let config = ModelConfiguration("partner-\(id)", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        // An in-memory store can't fail to open short of running out of memory.
        container = try! ModelContainer(for: schema, configurations: [config])
        if let drinks = snapshot.drinks { Self.fill(container.mainContext, drinks) }
    }

    private static func fill(_ context: ModelContext, _ drinks: ShareSnapshot.Drinks) {
        for e in drinks.entries {
            guard let day = Day(key: e.day) else { continue }
            let recipe = DrinkRecipe(kind: DrinkKind(rawValue: e.kind) ?? .wine, name: e.name, volumeML: e.volumeML, abv: e.abv)
            context.insert(Entry(day: day, recipe: recipe, count: e.count, note: e.note, loggedAt: e.loggedAt))
        }
        for c in drinks.checks {
            guard let day = Day(key: c.day) else { continue }
            let check = RuleCheck(day: day, rule: c.rule, answer: c.answer)
            check.updatedAt = c.updatedAt
            context.insert(check)
        }
        for p in drinks.plans {
            guard let plan = try? JSONDecoder().decode(DrinkingPlan.self, from: p.plan) else { continue }
            let record = PlanRecord(plan: plan, want: "", answers: Answers())
            record.createdAt = p.createdAt
            context.insert(record)
        }
        for y in drinks.yearPlans { context.insert(YearPlan(year: y.year, amount: y.amount)) }
        try? context.save()
    }
}

/// True inside a partner's copy: the screens hide anything that adds, edits or connects.
private struct ReadOnlyKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var readOnly: Bool {
        get { self[ReadOnlyKey.self] }
        set { self[ReadOnlyKey.self] = newValue }
    }
}
