import SwiftUI
import SwiftData
import DeetsCore

/// Someone else's Deets, read-only: the sections they share, in the same screens, with their name and
/// how fresh it is at the top. `onDone` closes it (when it was opened over your own Deets);
/// `onTrackYourself` starts your own first launch (when following is all this iPhone does so far).
struct FollowedView: View {
    let share: FollowedShare
    var onDone: (() -> Void)?
    var onTrackYourself: (() -> Void)?
    @ObservedObject private var following = Following.shared
    @State private var section: AppSection?
    @State private var confirmLeave = false

    var body: some View {
        let current = following.shares.first { (f: FollowedShare) -> Bool in f.id == share.id } ?? share
        VStack(spacing: 0) {
            header(current)
                .padding(.horizontal, 24)
                .frame(height: 52)
            if let snapshot = following.snapshots[current.id] {
                FollowedScreens(id: current.id, snapshot: snapshot, section: $section)
                    .id(snapshot.sentAt)
            } else {
                waiting(current)
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .task { await following.refresh(share.id) }
        .confirmationDialog("Stop following \(current.name)?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Stop following", role: .destructive) {
                Task {
                    await following.leave(current.id)
                    onDone?()
                }
            }
        } message: {
            Text("Their Deets disappears from this iPhone. They’d need to invite you again.")
        }
    }

    private func header(_ f: FollowedShare) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(f.name)
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            if let sent = f.sentAt, !f.ended {
                Text("updated \(ShareSnapshot.ageText(sent, now: .now))")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Menu {
                Button { Task { await following.refresh(f.id) } } label: { Label("Check for updates", systemImage: "arrow.clockwise") }
                if let onTrackYourself {
                    Button(action: onTrackYourself) { Label("Track your own", systemImage: "plus.circle") }
                }
                Button(role: .destructive) { confirmLeave = true } label: { Label("Stop following", systemImage: "person.crop.circle.badge.xmark") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .light))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 36, height: 44)
            }
            .accessibilityLabel("More")
            if let onDone {
                Button("Done", action: onDone)
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.ink)
                    .frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder
    private func waiting(_ f: FollowedShare) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(f.ended ? "\(f.name) stopped sharing" : "Nothing here yet")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.ink)
            Text(f.ended
                 ? "Their Deets is no longer shared with you, so it’s gone from this iPhone."
                 : "Their stats appear as soon as their iPhone sends the first update.")
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if f.ended {
                Button("Remove") { Task { await following.leave(f.id); onDone?() } }
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The shared sections, each drawn by its usual screen from the partner's copy.
private struct FollowedScreens: View {
    @StateObject private var stores: PartnerStores
    @Binding var section: AppSection?

    init(id: String, snapshot: ShareSnapshot, section: Binding<AppSection?>) {
        _stores = StateObject(wrappedValue: PartnerStores(id: id, snapshot: snapshot))
        _section = section
    }

    private var sections: [AppSection] { stores.snapshot.sections.map(\.appSection) }

    var body: some View {
        let shown = section.flatMap { (s: AppSection) -> AppSection? in sections.contains(s) ? s : nil } ?? sections.first
        VStack(spacing: 0) {
            Group {
                switch shown {
                case .drinks: PartnerDrinks()
                case .meditate: MeditationView()
                case .sleep: SleepView()
                case .activity: ActivityView()
                case .weight: WeightView()
                case nil:
                    Text("Nothing is shared with you right now.")
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .padding(24)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if sections.count > 1, let shown {
                SectionBar(section: Binding(get: { shown }, set: { (s: AppSection) in section = s }), sections: sections)
            }
        }
        .environmentObject(stores.sleep)
        .environmentObject(stores.activity)
        .environmentObject(stores.weight)
        .environmentObject(stores.mindful)
        .modelContainer(stores.container)
        .defaultAppStorage(stores.defaults)
        .environment(\.readOnly, true)
    }
}

/// Drinks without Today: the calendar and Trends.
private struct PartnerDrinks: View {
    @Query private var entries: [Entry]
    @State private var tab: AppTab = .history
    @State private var year = AppClock.today.year

    var body: some View {
        let today = AppClock.today
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                DrinksTabs(tab: $tab, tabs: [.history, .trends])
                Spacer(minLength: 8)
                if tab == .history {
                    YearPicker(year: $year, first: min(entries.totals.firstDay?.year ?? today.year, today.year), last: today.year)
                } else {
                    Text(String(today.year)).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.muted)
                }
            }
            .foregroundStyle(Theme.ink)
            .frame(height: 44)
            .padding(.horizontal, 24)

            TabView(selection: $tab) {
                HistoryView(year: $year, onLog: { (_: Day) in })
                    .tag(AppTab.history)
                TrendsView()
                    .tag(AppTab.trends)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
    }
}
