import SwiftUI
import DeetsCore

enum AppTab: String, CaseIterable {
    case today = "Today", history = "History", trends = "Trends"
}

/// Opens Log a drink set to a particular day.
struct LogRequest: Identifiable {
    let id = UUID()
    let day: Day
}

struct RootView: View {
    @State private var tab: AppTab = .today
    @State private var logRequest: LogRequest?
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch tab {
                case .today:
                    TodayView(onLog: { logRequest = LogRequest(day: AppClock.today) },
                              onSettings: { showSettings = true })
                case .history:
                    HistoryView(onLog: { logRequest = LogRequest(day: $0) })
                case .trends:
                    TrendsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            TabBar(tab: $tab)
        }
        .background(Theme.paper.ignoresSafeArea())
        .sheet(item: $logRequest) { request in LogView(initialDay: request.day) }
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
                    .accessibilityLabel(item.rawValue)
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
        }
        .background(Theme.paper)
    }
}
