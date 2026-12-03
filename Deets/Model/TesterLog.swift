import Foundation
import CloudKit
import DeetsCore

/// While Deets is in testing, testers can choose to share their first launch (their answers, how
/// Deets read them, and the plan they chose) so the reading can be tuned. Only TestFlight builds ask
/// (CI sets DeetsTestingBuild); App Store builds never do, and nothing is sent without a yes.
enum Testing {
    static var isTestingBuild: Bool {
        if AppClock.isDemo { return AppClock.has("-testingBuild") }
        return (Bundle.main.object(forInfoDictionaryKey: "DeetsTestingBuild") as? String)?.uppercased() == "YES"
    }

    /// 0 not asked yet, 1 share, 2 keep on the phone.
    static let choiceKey = "testingShareChoice"

    static var hasChosen: Bool { UserDefaults.standard.integer(forKey: choiceKey) != 0 }
    static var shares: Bool { isTestingBuild && UserDefaults.standard.integer(forKey: choiceKey) == 1 }

    static func choose(share: Bool) {
        UserDefaults.standard.set(share ? 1 : 2, forKey: choiceKey)
    }

    /// A random ID made on this phone, so one tester's launches can be seen together. Not their name.
    static var tester: String {
        if let id = UserDefaults.standard.string(forKey: "testerID") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "testerID")
        return id
    }

    /// "1.0 (152)"
    static var build: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }
}

/// Shared first launches go to the app's public iCloud database (record type OnboardingLog), which only
/// the developer can read. They wait on the phone until they're sent, so none are lost while offline
/// or before the iCloud schema is set up.
actor TesterUploads {
    static let shared = TesterUploads()
    static let recordType = "OnboardingLog"
    private static let pendingKey = "pendingOnboardingLogs"
    private var sending = false

    static func enqueue(_ log: OnboardingLog) {
        var pending = UserDefaults.standard.stringArray(forKey: pendingKey) ?? []
        pending.append(log.json())
        UserDefaults.standard.set(pending, forKey: pendingKey)
    }

    static var pendingCount: Int { UserDefaults.standard.stringArray(forKey: pendingKey)?.count ?? 0 }

    /// Sends whatever is waiting; anything that fails stays for next time.
    func flush() async {
        guard Testing.isTestingBuild, !sending else { return }
        let waiting = UserDefaults.standard.stringArray(forKey: Self.pendingKey) ?? []
        guard !waiting.isEmpty else { return }
        sending = true
        defer { sending = false }
        let db = CKContainer.default().publicCloudDatabase
        var sent = Set<String>()
        for json in waiting {
            guard let log = OnboardingLog.from(json: json) else { sent.insert(json); continue }
            let record = CKRecord(recordType: Self.recordType, recordID: CKRecord.ID(recordName: log.id))
            record["createdAt"] = log.createdAt as CKRecordValue
            record["build"] = log.build as CKRecordValue
            record["tester"] = log.tester as CKRecordValue
            record["payload"] = json as CKRecordValue
            do {
                _ = try await db.save(record)
                sent.insert(json)
            } catch let error as CKError where error.code == .serverRecordChanged {
                sent.insert(json)   // already there from an earlier try
            } catch {
                continue
            }
        }
        // Keep anything added while this was sending.
        let now = UserDefaults.standard.stringArray(forKey: Self.pendingKey) ?? []
        UserDefaults.standard.set(now.filter { !sent.contains($0) }, forKey: Self.pendingKey)
    }
}

/// Reading the shared launches back, for the developer's Tester answers screen.
enum TesterLogs {
    static func fetchAll() async throws -> [OnboardingLog] {
        let db = CKContainer.default().publicCloudDatabase
        let query = CKQuery(recordType: TesterUploads.recordType, predicate: NSPredicate(value: true))
        query.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
        var logs: [OnboardingLog] = []
        func take(_ results: [(CKRecord.ID, Result<CKRecord, Error>)]) {
            for (_, result) in results {
                if case .success(let record) = result, let json = record["payload"] as? String,
                   let log = OnboardingLog.from(json: json) {
                    logs.append(log)
                }
            }
        }
        var page = try await db.records(matching: query, resultsLimit: 100)
        take(page.matchResults)
        while let cursor = page.queryCursor {
            page = try await db.records(continuingMatchFrom: cursor, resultsLimit: 100)
            take(page.matchResults)
        }
        return logs
    }

    /// This iCloud account's user record name, for giving it the developer role in the CloudKit Console.
    static func userRecordName() async -> String? {
        try? await CKContainer.default().userRecordID().recordName
    }
}
