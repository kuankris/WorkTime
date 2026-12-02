import ActivityKit
import Foundation

/// 靈動島／鎖定畫面「即時動態」的資料，App 與小工具共用
struct WorkTimeAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// 上班打卡時間
        var start: Date
        /// 做滿標準工時的時間（預計下班）
        var targetEnd: Date
        /// 開始算加班的時間
        var overtimeStart: Date
        /// 是否休息中（休息中倒數會暫停）
        var isOnBreak: Bool
        /// 休息中時，距離下班還剩多少秒
        var remainingAtPause: TimeInterval
        /// 本月已算進上限的加班時數
        var monthOvertimeHours: Double
        /// 下班後的結果；有值就顯示「今日工作達成」畫面
        var finished: Finish? = nil
    }

    struct Finish: Codable, Hashable {
        var end: Date
        var workedHours: Double
        var overtimeHours: Double
        var reached: Bool
    }

    /// 打卡的工作地點
    var placeName: String?
}
