import SwiftUI

enum AppTab: String, CaseIterable {
    case today = "Today", history = "History", trends = "Trends"
}

struct RootView: View {
    @State private var tab: AppTab = .today
    @State private var showLog = false
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch tab {
                case .today:
                    TodayView(showLog: $showLog, showSettings: $showSettings)
                case .history:
                    ComingSoonView(title: "History", note: "The year of dots arrives in the next build.")
                case .trends:
                    ComingSoonView(title: "Trends", note: "Charts and projections arrive in the next build.")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            TabBar(tab: $tab)
        }
        .background(Theme.paper.ignoresSafeArea())
        .sheet(isPresented: $showLog) { LogView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }
}

struct TabBar: View {
    @Binding var tab: AppTab

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack {
                ForEach(AppTab.allCases, id: \.self) { item in
                    Button { tab = item } label: {
                        VStack(spacing: 5) {
                            Text(item.rawValue)
                                .font(.system(size: 13, weight: tab == item ? .medium : .regular))
                                .foregroundStyle(tab == item ? Theme.ink : Theme.muted)
                            Circle()
                                .fill(tab == item ? Theme.accent : Color.clear)
                                .frame(width: 4, height: 4)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
        }
        .background(Theme.paper)
    }
}

struct ComingSoonView: View {
    let title: String
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 17, weight: .semibold)).frame(height: 44)
            Spacer()
            Text(note)
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
            Spacer()
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 24)
    }
}
