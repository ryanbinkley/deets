import XCTest
@testable import DeetsCore

final class SharingTests: XCTestCase {
    private func sample() -> ShareSnapshot {
        let d = Day(year: 2026, month: 12, day: 14)
        let t = Date(timeIntervalSince1970: 1_797_000_000)
        return ShareSnapshot(
            name: "Ryan", sentAt: t,
            drinks: .init(entries: [SharedDrink(day: d.key, loggedAt: t, kind: "wine", name: "Wine", volumeML: 177,
                                                abv: 13, count: 1, note: "")],
                          checks: [SharedRuleCheck(day: d.key, rule: "Water between drinks", answer: 2, updatedAt: t)],
                          plans: [SharedPlanRecord(kind: "steady", plan: Data("{}".utf8), createdAt: t)],
                          yearPlans: [SharedYearPlan(year: 2026, amount: 250)]),
            meditation: .init(sessions: [MeditationSession(start: t, end: t.addingTimeInterval(1200), source: "Oura")],
                              plan: "{\"perDay\":2}"),
            sleep: .init(nights: [SleepNight(night: d, bedtime: t, wake: t.addingTimeInterval(8 * 3600), asleep: 450,
                                             awake: 30, source: "Oura")],
                         plans: "", oura: true),
            activity: .init(days: [ActivityDay(day: d, steps: 11_130, maxHeartRate: 162, timesOver: 2)], plans: ""),
            weight: .init(weighIns: [WeighIn(day: d, kg: 83.6, bodyFat: 21.6)], plan: "", dotLow: 185, dotHigh: 195,
                          unit: "lb"))
    }

    func testASnapshotSurvivesTheTrip() throws {
        let s = sample()
        XCTAssertEqual(s.sections, ShareSection.allCases)
        let back = try ShareSnapshot.decode(try s.encoded())
        XCTAssertEqual(back, s)
        XCTAssertEqual(back.weight?.weighIns.first?.kg, 83.6)
        XCTAssertEqual(back.sleep?.nights.first?.asleep, 450)
    }

    func testEachPartnerGetsOnlyTheirSections() {
        let s = sample().only([.activity, .weight])
        XCTAssertEqual(s.sections, [.activity, .weight])
        XCTAssertNil(s.drinks)
        XCTAssertNil(s.sleep)
        XCTAssertNotNil(s.weight)
        XCTAssertEqual(sample().only([]).sections, [])
    }

    func testASnapshotFromANewerDeetsAsksForAnUpdate() throws {
        var s = sample()
        s.version = ShareSnapshot.currentVersion + 1
        XCTAssertThrowsError(try ShareSnapshot.decode(try s.encoded())) { (e: Error) in
            XCTAssertEqual(e as? ShareError, .newerVersion)
        }
    }

    func testHowLongAgo() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(ShareSnapshot.ageText(now.addingTimeInterval(-30), now: now), "just now")
        XCTAssertEqual(ShareSnapshot.ageText(now.addingTimeInterval(-12 * 60), now: now), "12 min ago")
        XCTAssertEqual(ShareSnapshot.ageText(now.addingTimeInterval(-3 * 3600 - 100), now: now), "3 h ago")
        XCTAssertEqual(ShareSnapshot.ageText(now.addingTimeInterval(-30 * 3600), now: now), "yesterday")
        XCTAssertEqual(ShareSnapshot.ageText(now.addingTimeInterval(-4 * 86_400), now: now), "4 days ago")
        XCTAssertEqual(ShareSnapshot.ageText(now.addingTimeInterval(60), now: now), "just now")
    }

    func testInviteLinksCarryTheKeyAfterTheHash() throws {
        let key = Data((0..<32).map { (i: Int) -> UInt8 in UInt8(i * 7 % 256) })
        let invite = ShareInvite(id: "abcDEF0123456789xyz", key: key, name: "Ryan B")
        let web = invite.webURL(host: "deets-share.example.workers.dev")
        XCTAssertTrue(web.absoluteString.hasPrefix("https://deets-share.example.workers.dev/j/abcDEF0123456789xyz#k="))
        XCTAssertTrue(web.absoluteString.hasSuffix("&n=Ryan%20B"))
        XCTAssertFalse(web.absoluteString.contains("+"))
        XCTAssertEqual(ShareInvite.parse(web), invite)
        XCTAssertEqual(ShareInvite.parse(invite.appURL), invite)
        XCTAssertEqual(invite.appURL.scheme, "deets")
    }

    func testBrokenInviteLinksAreRefused() {
        let good = ShareInvite(id: "abcDEF0123456789xyz", key: Data(repeating: 1, count: 32), name: "R")
        XCTAssertNil(ShareInvite.parse(URL(string: "https://x.dev/j/abcDEF0123456789xyz")!))      // no key
        XCTAssertNil(ShareInvite.parse(URL(string: "https://x.dev/j/short#k=AQ&n=R")!))            // bad id, short key
        XCTAssertNil(ShareInvite.parse(URL(string: "deets://oura/abcDEF0123456789xyz#k=AQ")!))     // not a join link
        let shortKey = "https://x.dev/j/abcDEF0123456789xyz#k=\(ShareInvite.base64URL(Data(repeating: 1, count: 16)))"
        XCTAssertNil(ShareInvite.parse(URL(string: shortKey)!))
        XCTAssertNotNil(ShareInvite.parse(good.webURL(host: "x.dev")))
    }
}
