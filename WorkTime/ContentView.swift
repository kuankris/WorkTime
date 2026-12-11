import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            TodayView()
                .tabItem { Label("今日", systemImage: "clock") }
            HistoryView()
                .tabItem { Label("紀錄", systemImage: "calendar") }
            StatsView()
                .tabItem { Label("統計", systemImage: "chart.bar") }
            SettingsView()
                .tabItem { Label("設定", systemImage: "slider.horizontal.3") }
        }
        .tint(Theme.accent)
        .overlay {
            if let info = store.pendingCelebration {
                ClockOutCelebration(info: info) {
                    withAnimation(.easeOut(duration: 0.3)) { store.pendingCelebration = nil }
                }
                .id(info.id)
                .transition(.opacity)
            }
        }
        .task { Notifier.requestAuthorization() }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active {
                // 已拿掉手動休息；舊版留下還在休息中的狀態就直接結束
                if store.active?.isOnBreak == true { store.toggleBreak() }
                store.rescheduleReminder()
                LocationService.shared.syncMonitoring()
            }
        }
    }
}

/// 編輯表單要開啟的對象
enum EditorTarget: Identifiable {
    case new
    case edit(Shift)
    case active

    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let s): return s.id.uuidString
        case .active: return "active"
        }
    }
}

/// 一筆紀錄的列
struct ShiftRow: View {
    let shift: Shift

    private var crossesDay: Bool {
        !Calendar.current.isDate(shift.start, inSameDayAs: shift.end)
    }

    private var detail: String {
        var parts = ["休息 \(shift.breakMinutes) 分"]
        if let place = shift.placeName { parts.append(place) }
        if shift.isAuto { parts.append("自動打卡") }
        if !shift.note.isEmpty { parts.append(shift.note) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Fmt.hm(shift.start)) – \(Fmt.hm(shift.end))\(crossesDay ? " (+1)" : "")")
                    .font(.body.monospacedDigit())
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text("\(shift.netSeconds.hoursText) h")
                .font(.body.weight(.semibold).monospacedDigit())
        }
        .foregroundStyle(.primary)
        .contentShape(Rectangle())
    }
}

/// 小數字卡片
struct StatTile: View {
    let title: String
    let value: String
    var unit: String = ""
    var tint: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(tint)
                if !unit.isEmpty {
                    Text(unit).font(.caption).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .cardBackground(14)
    }
}
