import Foundation

/// App 寫給主畫面小工具、控制中心按鈕讀的最新狀態（放在 App Group 共用資料夾）
struct WidgetSnapshot: Codable {
    /// App Group：由 bundle ID 推出（例如 com.ray.worktime.widget → group.com.ray.worktime），換帳號只要改 APP_ID_BASE
    static let groupID: String = {
        let id = Bundle.main.bundleIdentifier ?? "com.kris.worktime"
        let parts = id.split(separator: ".")
        let end = (parts.firstIndex(of: "worktime") ?? parts.count - 1) + 1
        return "group." + parts.prefix(end).joined(separator: ".")
    }()

    /// 寫入這份資料的時間
    var updated: Date
    var isWorking: Bool
    var isOnBreak: Bool
    var start: Date?
    /// 預計下班（做滿標準工時）
    var targetEnd: Date?
    /// 寫入當下，今天已工作的秒數（已扣午休與休息）
    var todayWorked: TimeInterval
    var targetSeconds: TimeInterval
    var lunchStartMinutes: Int?
    var lunchEndMinutes: Int?
    var monthOvertimeHours: Double
    var monthPay: Double?
    /// 今天最後一次下班
    var lastOut: Date?

    static var url: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appendingPathComponent("widget.json")
    }

    static func load() -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save() {
        guard let url = Self.url, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// 推算某個時間點今天已工作多久（上班中會持續增加，午休時間不算）
    func worked(at date: Date) -> TimeInterval {
        guard isWorking, !isOnBreak, date > updated else { return todayWorked }
        var extra = date.timeIntervalSince(updated)
        if let ls = lunchStartMinutes, let le = lunchEndMinutes, le > ls {
            let day = Calendar.current.startOfDay(for: updated)
            let lunchStart = day.addingTimeInterval(Double(ls) * 60)
            let lunchEnd = day.addingTimeInterval(Double(le) * 60)
            let overlap = min(date, lunchEnd).timeIntervalSince(max(updated, lunchStart))
            if overlap > 0 { extra -= overlap }
        }
        return todayWorked + max(0, extra)
    }
}
