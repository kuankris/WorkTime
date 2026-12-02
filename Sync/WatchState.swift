import Foundation

/// iPhone 傳給手錶的最新打卡狀態
struct WatchState: Codable, Equatable {
    var updated: Date
    var isWorking: Bool
    var isOnBreak: Bool
    var start: Date?
    /// 做滿標準工時的時間
    var targetEnd: Date?
    /// 開始算加班的時間（標準工時＋休息）
    var overtimeStart: Date?
    var targetSeconds: TimeInterval
    /// 寫入當下今天已工作秒數
    var todayWorked: TimeInterval
    /// 本期加班（小時）
    var periodOvertimeHours: Double
    var periodStart: Date
    var periodEnd: Date
    /// 今天最後一次下班
    var lastOut: Date?

    static let key = "state"
    static let actionKey = "action"

    enum Phase { case off, working, canLeave, overtime }

    func phase(at now: Date) -> Phase {
        guard isWorking else { return .off }
        if let o = overtimeStart, now >= o { return .overtime }
        if let t = targetEnd, now >= t { return .canLeave }
        return .working
    }

    /// 今日進度 0...1
    func progress(at now: Date) -> Double {
        guard targetSeconds > 0 else { return 1 }
        var worked = todayWorked
        if isWorking, !isOnBreak, let t = targetEnd {
            // 依預計下班時間反推（已考慮午休）
            worked = targetSeconds - max(0, t.timeIntervalSince(now))
            if now > t { worked = targetSeconds }
        }
        return min(max(worked / targetSeconds, 0), 1)
    }

    func encoded() -> Data? { try? JSONEncoder().encode(self) }
    static func decode(_ data: Any?) -> WatchState? {
        guard let d = data as? Data else { return nil }
        return try? JSONDecoder().decode(WatchState.self, from: d)
    }
}

/// 手錶要求 iPhone 做的事
enum WatchAction: String { case toggle, toggleBreak, sync }

// MARK: - 手錶 App 與錶面複雜功能共用
extension WatchState {
    /// App Group：由 bundle ID 推出（例如 com.ray.worktime.widget → group.com.ray.worktime），換帳號只要改 APP_ID_BASE
    static let groupID: String = {
        let id = Bundle.main.bundleIdentifier ?? "com.kris.worktime"
        let parts = id.split(separator: ".")
        let end = (parts.firstIndex(of: "worktime") ?? parts.count - 1) + 1
        return "group." + parts.prefix(end).joined(separator: ".")
    }()
    private static let storeKey = "wt.watchState"
    private static var defaults: UserDefaults { UserDefaults(suiteName: groupID) ?? .standard }

    static func loadShared() -> WatchState? { decode(defaults.data(forKey: storeKey)) }
    func saveShared() { Self.defaults.set(encoded(), forKey: Self.storeKey) }

    /// 會換顯示內容的時間點（給 Widget 時間軸用）
    func changePoints(after now: Date) -> [Date] {
        [targetEnd, overtimeStart].compactMap { $0 }.filter { $0 > now }
    }
}
