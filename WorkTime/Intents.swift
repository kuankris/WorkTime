import AppIntents

/// 「捷徑」App 與 Siri 可用的動作：不用打開 App 就能打卡
struct ClockInIntent: AppIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "上班打卡"
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = Store.shared
        if let a = store.active {
            return .result(dialog: IntentDialog(stringLiteral: "你已經在上班中了（\(Fmt.hm(a.start)) 打卡）"))
        }
        store.clockIn()
        return .result(dialog: IntentDialog(stringLiteral: "已上班打卡 \(Fmt.hm(.now))"))
    }
}

struct ClockOutIntent: AppIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "下班打卡"
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = Store.shared
        guard let shift = store.clockOut() else {
            return .result(dialog: IntentDialog(stringLiteral: "目前沒有上班中的紀錄"))
        }
        let today = store.days(at: .now)[Calendar.current.startOfDay(for: shift.start)]?.worked ?? shift.netSeconds
        return .result(dialog: IntentDialog(stringLiteral: "已下班打卡 \(Fmt.hm(shift.end))，今天共 \(today.hoursText) 小時"))
    }
}

struct WorkTimeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ClockInIntent(),
                    phrases: ["用\(.applicationName)上班打卡", "\(.applicationName)上班打卡"],
                    shortTitle: "上班打卡",
                    systemImageName: "clock.badge.checkmark")
        AppShortcut(intent: ClockOutIntent(),
                    phrases: ["用\(.applicationName)下班打卡", "\(.applicationName)下班打卡"],
                    shortTitle: "下班打卡",
                    systemImageName: "figure.walk.departure")
        AppShortcut(intent: ToggleClockIntent(),
                    phrases: ["\(.applicationName)打卡"],
                    shortTitle: "上班／下班打卡",
                    systemImageName: "clock")
    }
}
