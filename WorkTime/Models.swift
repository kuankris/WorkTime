import Foundation
import SwiftUI
import UIKit
import CoreLocation

// MARK: - 資料模型

/// 一段已完成的工作紀錄（上班 → 下班）
struct Shift: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var start: Date
    var end: Date
    /// 扣除的休息分鐘數（含午休與手動休息）
    var breakMinutes: Int
    var note: String = ""
    /// 是否由定位自動打卡產生
    var isAuto: Bool = false
    /// 打卡的工作地點名稱（手動打卡為 nil）
    var placeName: String? = nil

    /// 實際工時（秒）
    var netSeconds: TimeInterval {
        max(0, end.timeIntervalSince(start) - Double(breakMinutes) * 60)
    }
}

/// 目前正在進行中的上班狀態
struct ActiveShift: Codable, Hashable {
    var start: Date
    var breakStart: Date? = nil
    var breakSeconds: TimeInterval = 0
    var isAuto: Bool = false
    var placeID: UUID? = nil
    var placeName: String? = nil

    var isOnBreak: Bool { breakStart != nil }

    /// 手動休息累計（秒），含正在進行中的休息
    func manualBreak(at now: Date) -> TimeInterval {
        breakSeconds + (breakStart.map { now.timeIntervalSince($0) } ?? 0)
    }
}

/// 工作地點（自動打卡用的範圍）
struct Workplace: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var latitude: Double
    var longitude: Double
    var radius: Double = 150
    var address: String = ""

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// 使用者設定
struct WorkSettings: Codable, Hashable {
    /// 每日標準工時固定 8 小時（上班 9 小時含午休 1 小時）
    static let fixedTargetHours: Double = 8
    var targetHours: Double { Self.fixedTargetHours }
    var lunchEnabled: Bool = true
    var lunchStartMinutes: Int = 12 * 60
    var lunchEndMinutes: Int = 13 * 60
    var overtimeUnitMinutes: Int = 30
    /// 下班後到開始算加班之間的休息（分鐘，不計工時）
    var overtimeBreakMinutes: Int = 30
    /// 加班至少要滿這麼久才開始算（分鐘）
    var overtimeMinimumMinutes: Int = 60
    /// 每月底薪（NT$），加班費時薪 = 月薪 ÷ 30 ÷ 8
    var monthlySalary: Double = 0
    /// 休息日是星期幾（1 = 週日 … 7 = 週六，0 = 沒有）
    var restWeekday: Int = 7
    /// 使用者自己標記的日期類型（key = yyyy-MM-dd），例如農曆節日、補假
    var dayKindOverrides: [String: Int] = [:]
    /// 每年特休天數
    var annualLeaveDays: Double = 7
    /// 加班每月幾號重置（例如 24 = 每月 24 號開始新的一期）
    var overtimeCycleDay: Int = 24
    /// 手動重置加班的日期（這天起算新的一期）
    var overtimeResetDate: Date? = nil
    /// 打卡異常提醒
    var notifyAnomalies: Bool = true
    /// 使用者確認過、不用再提醒的異常
    var dismissedAnomalies: [String] = []

    /// 加班費用的平日每小時工資額（勞動部：月薪 ÷ 30 ÷ 8）
    var hourlyRate: Double { monthlySalary / 240 }
    var notifyEndOfDay: Bool = true
    /// 上班時間（從午夜起算的分鐘），用來提醒打卡
    var workStartMinutes: Int = 9 * 60
    /// 平日到了上班時間還沒打卡就提醒
    var notifyClockIn: Bool = true
    /// 滿標準工時前幾分鐘提醒（0 = 不提醒）
    var notifyBeforeEndMinutes: Int = 15
    /// 加班開始計時、滿第一段加班時提醒
    var notifyOvertime: Bool = true
    /// 之後每多一個加班計算單位就提醒
    var notifyOvertimeSteps: Bool = false
    /// 開始算加班後幾小時還沒打下班卡就提醒（0 = 不提醒）
    var notifyForgotClockOutHours: Int = 3
    var autoClockEnabled: Bool = false
    var workplaces: [Workplace] = []

    /// iOS 一個 App 最多同時監控 20 個範圍
    static let maxWorkplaces = 20

    var targetSeconds: TimeInterval { targetHours * 3600 }

    init() {}

    enum CodingKeys: String, CodingKey {
        case lunchEnabled, lunchStartMinutes, lunchEndMinutes
        case overtimeUnitMinutes, overtimeBreakMinutes, overtimeMinimumMinutes, monthlySalary, restWeekday, dayKindOverrides, annualLeaveDays, overtimeCycleDay, overtimeResetDate, notifyAnomalies, dismissedAnomalies, notifyEndOfDay, autoClockEnabled, workplaces
        case workStartMinutes, notifyClockIn, notifyBeforeEndMinutes, notifyOvertime, notifyOvertimeSteps, notifyForgotClockOutHours
    }

    /// 舊版只有一個公司位置的欄位，讀進來後轉成工作地點
    private enum LegacyKeys: String, CodingKey {
        case officeLatitude, officeLongitude, officeRadius, hourlyRate
    }

    // 缺少的欄位用預設值，之後新增設定也不會讀不到舊資料
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lunchEnabled = try c.decodeIfPresent(Bool.self, forKey: .lunchEnabled) ?? lunchEnabled
        lunchStartMinutes = try c.decodeIfPresent(Int.self, forKey: .lunchStartMinutes) ?? lunchStartMinutes
        lunchEndMinutes = try c.decodeIfPresent(Int.self, forKey: .lunchEndMinutes) ?? lunchEndMinutes
        overtimeUnitMinutes = try c.decodeIfPresent(Int.self, forKey: .overtimeUnitMinutes) ?? overtimeUnitMinutes
        overtimeBreakMinutes = try c.decodeIfPresent(Int.self, forKey: .overtimeBreakMinutes) ?? overtimeBreakMinutes
        overtimeMinimumMinutes = try c.decodeIfPresent(Int.self, forKey: .overtimeMinimumMinutes) ?? overtimeMinimumMinutes
        restWeekday = try c.decodeIfPresent(Int.self, forKey: .restWeekday) ?? restWeekday
        dayKindOverrides = try c.decodeIfPresent([String: Int].self, forKey: .dayKindOverrides) ?? [:]
        annualLeaveDays = try c.decodeIfPresent(Double.self, forKey: .annualLeaveDays) ?? annualLeaveDays
        overtimeCycleDay = try c.decodeIfPresent(Int.self, forKey: .overtimeCycleDay) ?? overtimeCycleDay
        overtimeResetDate = try c.decodeIfPresent(Date.self, forKey: .overtimeResetDate)
        notifyAnomalies = try c.decodeIfPresent(Bool.self, forKey: .notifyAnomalies) ?? notifyAnomalies
        dismissedAnomalies = try c.decodeIfPresent([String].self, forKey: .dismissedAnomalies) ?? []
        if let salary = try c.decodeIfPresent(Double.self, forKey: .monthlySalary) {
            monthlySalary = salary
        } else if let old = try? decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(Double.self, forKey: .hourlyRate) {
            // 舊版存的是時薪
            monthlySalary = old * 240
        }
        notifyEndOfDay = try c.decodeIfPresent(Bool.self, forKey: .notifyEndOfDay) ?? notifyEndOfDay
        workStartMinutes = try c.decodeIfPresent(Int.self, forKey: .workStartMinutes) ?? workStartMinutes
        notifyClockIn = try c.decodeIfPresent(Bool.self, forKey: .notifyClockIn) ?? notifyClockIn
        notifyBeforeEndMinutes = try c.decodeIfPresent(Int.self, forKey: .notifyBeforeEndMinutes) ?? notifyBeforeEndMinutes
        notifyOvertime = try c.decodeIfPresent(Bool.self, forKey: .notifyOvertime) ?? notifyOvertime
        notifyOvertimeSteps = try c.decodeIfPresent(Bool.self, forKey: .notifyOvertimeSteps) ?? notifyOvertimeSteps
        notifyForgotClockOutHours = try c.decodeIfPresent(Int.self, forKey: .notifyForgotClockOutHours) ?? notifyForgotClockOutHours
        autoClockEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoClockEnabled) ?? autoClockEnabled
        workplaces = try c.decodeIfPresent([Workplace].self, forKey: .workplaces) ?? []

        if workplaces.isEmpty,
           let legacy = try? decoder.container(keyedBy: LegacyKeys.self),
           let lat = try? legacy.decodeIfPresent(Double.self, forKey: .officeLatitude),
           let lon = try? legacy.decodeIfPresent(Double.self, forKey: .officeLongitude) {
            let radius = (try? legacy.decodeIfPresent(Double.self, forKey: .officeRadius)) ?? 150
            workplaces = [Workplace(name: "公司", latitude: lat, longitude: lon, radius: radius)]
        }
    }
}

/// 某一天的彙總
struct DaySummary: Identifiable {
    let day: Date
    var worked: TimeInterval = 0
    var shifts: [Shift] = []
    var hasLive: Bool = false
    var firstIn: Date? = nil
    var lastOut: Date? = nil
    var breakSeconds: TimeInterval = 0
    var id: Date { day }
}

// MARK: - 計算

enum WorkCalc {
    /// 午休規則：不管幾點上班，上班滿 4 小時後的那 1 小時算午休（不計工時）。
    /// 例：09:00 上班 → 13:00–14:00 午休；07:00 上班 → 11:00–12:00 午休。
    /// 所以待滿 9 小時 = 工作 8 小時。
    static let lunchAfter: TimeInterval = 4 * 3600
    static let lunchLength: TimeInterval = 3600

    /// 這段上班（shiftStart 開始）裡，a~b 之間落在午休的秒數
    static func lunchOverlap(shiftStart: Date, from a: Date, to b: Date, settings s: WorkSettings) -> TimeInterval {
        guard s.lunchEnabled, b > a else { return 0 }
        let ls = shiftStart.addingTimeInterval(lunchAfter)
        let le = ls.addingTimeInterval(lunchLength)
        return max(0, min(b, le).timeIntervalSince(max(a, ls)))
    }

    /// 一整段上班 a~b 要扣的午休秒數
    static func lunchOverlap(from a: Date, to b: Date, settings s: WorkSettings) -> TimeInterval {
        lunchOverlap(shiftStart: a, from: a, to: b, settings: s)
    }

    /// 回傳可計的加班秒數：
    /// 標準工時做滿後先扣加班前休息，第一段要滿「最低加班時數」才算，
    /// 之後依加班計算單位無條件捨去。
    /// 例（預設）：多做 1:20 → 扣休息 30 分剩 50 分，未滿 1 小時 → 0；
    /// 多做 2:10 → 剩 1:40 → 1 小時 + 0.5 小時 = 1.5 小時。
    static func overtime(_ worked: TimeInterval, on day: Date, settings s: WorkSettings) -> TimeInterval {
        let unit = Double(max(1, s.overtimeUnitMinutes)) * 60
        if dayKind(day, settings: s) != .workday {
            // 休息日、國定假日、例假日出勤：整天都算加班，依計算單位無條件捨去
            return (worked / unit).rounded(.down) * unit
        }
        let raw = worked - s.targetSeconds - Double(max(0, s.overtimeBreakMinutes)) * 60
        let minimum = Double(max(0, s.overtimeMinimumMinutes)) * 60
        guard raw > 0, raw >= minimum else { return 0 }
        return minimum + ((raw - minimum) / unit).rounded(.down) * unit
    }

    /// 固定日期的國定假日（月-日）。農曆節日、補假請在紀錄裡自己標記。
    static let fixedHolidays: Set<String> = ["01-01", "02-28", "04-04", "05-01", "09-28", "10-10", "10-25", "12-25"]

    static func dayKey(_ day: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 沒有手動標記時的預設類型
    static func defaultDayKind(_ day: Date, settings s: WorkSettings) -> DayKind {
        if fixedHolidays.contains(String(dayKey(day).suffix(5))) { return .holiday }
        let wd = Calendar.current.component(.weekday, from: day)
        if s.restWeekday != 0 && wd == s.restWeekday { return .restDay }
        // 休息日是週六時，週日就是例假日；反之亦然
        if (s.restWeekday == 7 && wd == 1) || (s.restWeekday == 1 && wd == 7) { return .regularLeave }
        return .workday
    }

    static func dayKind(_ day: Date, settings s: WorkSettings) -> DayKind {
        if let raw = s.dayKindOverrides[dayKey(day)], let k = DayKind(rawValue: raw) { return k }
        return defaultDayKind(day, settings: s)
    }

    /// 算進每月加班上限的時數：國定假日、例假日正常 8 小時內不算，超過的才算
    static func limitOvertime(_ worked: TimeInterval, on day: Date, settings s: WorkSettings) -> TimeInterval {
        switch dayKind(day, settings: s) {
        case .holiday, .regularLeave:
            let unit = Double(max(1, s.overtimeUnitMinutes)) * 60
            return (max(0, worked - 8 * 3600) / unit).rounded(.down) * unit
        default:
            return overtime(worked, on: day, settings: s)
        }
    }

    /// 加班費（勞基法第 24 條，時薪 = 月薪 ÷ 30 ÷ 8）
    /// 平日：前 2 小時 ×1⅓，第 3 小時起 ×1⅔
    /// 休息日：前 2 小時 ×1⅓，第 3–8 小時 ×1⅔，第 9 小時起 ×2⅔
    /// 國定假日、例假日（第 39、40 條）：8 小時內不論做多久都加給一日工資，
    /// 超過 8 小時的部分前 2 小時 ×1⅓、之後 ×1⅔
    static func overtimePay(_ overtime: TimeInterval, on day: Date, settings s: WorkSettings) -> Double {
        let h = overtime / 3600
        let r = s.hourlyRate
        switch dayKind(day, settings: s) {
        case .restDay:
            return min(h, 2) * r * 4 / 3 + min(max(0, h - 2), 6) * r * 5 / 3 + max(0, h - 8) * r * 8 / 3
        case .holiday, .regularLeave:
            guard h > 0 else { return 0 }
            let over = max(0, h - 8)
            return 8 * r + min(over, 2) * r * 4 / 3 + max(0, over - 2) * r * 5 / 3
        case .workday:
            return min(h, 2) * r * 4 / 3 + max(0, h - 2) * r * 5 / 3
        }
    }

    /// 本週第一天（週一）
    /// 加班週期：從「每月 cycleDay 號」到下個月 cycleDay 號的前一天
    static func overtimeCycle(for date: Date, cycleDay: Int) -> DateInterval {
        let cal = Calendar.current
        let day = min(max(cycleDay, 1), 28)
        let today = cal.startOfDay(for: date)
        var c = cal.dateComponents([.year, .month], from: today)
        c.day = day
        var start = cal.date(from: c) ?? today
        if start > today { start = cal.date(byAdding: .month, value: -1, to: start) ?? start }
        let end = cal.date(byAdding: .month, value: 1, to: start) ?? start
        return DateInterval(start: start, end: end)
    }

    static func weekStart(for date: Date) -> Date {
        let cal = Calendar.current
        let today = cal.startOfDay(for: date)
        let weekday = cal.component(.weekday, from: today) // 1 = 週日
        let back = (weekday + 5) % 7
        return cal.date(byAdding: .day, value: -back, to: today) ?? today
    }
}

// MARK: - 格式

enum Fmt {
    private static func formatter(_ format: String, locale: String = "en_US_POSIX") -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: locale)
        f.dateFormat = format
        return f
    }
    static func hm(_ d: Date) -> String { formatter("HH:mm").string(from: d) }
    static func ymd(_ d: Date) -> String { formatter("yyyy-MM-dd").string(from: d) }
    static func md(_ d: Date) -> String { formatter("M/d").string(from: d) }
    static func yearMonth(_ d: Date) -> String { formatter("yyyy 年 M 月").string(from: d) }
    static func weekday(_ d: Date) -> String { formatter("EEE", locale: "zh_Hant_TW").string(from: d) }
    static func monthDayWeek(_ d: Date) -> String { formatter("M月d日 EEE", locale: "zh_Hant_TW").string(from: d) }
    static func dayNumber(_ d: Date) -> String { formatter("d").string(from: d) }

    static func minutesOfDay(_ m: Int) -> String {
        let v = ((m % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", v / 60, v % 60)
    }
}

extension TimeInterval {
    /// 例：8.5
    var hoursText: String { String(format: "%.1f", Swift.max(0, self) / 3600) }
    /// 例：1:05
    var hmText: String {
        let m = Int(Swift.max(0, self) / 60)
        return String(format: "%d:%02d", m / 60, m % 60)
    }
    /// 例：7:42:15
    var hmsText: String {
        let s = Int(Swift.max(0, self))
        return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
}

// MARK: - 顏色

/// 假別
enum LeaveType: String, Codable, CaseIterable, Identifiable {
    case annual = "特休"
    case sick = "病假"
    case personal = "事假"
    case compensatory = "補休"
    case other = "其他"
    var id: String { rawValue }
}

/// 一筆請假
struct Leave: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var date: Date
    var type: LeaveType
    /// 請假時數（一天 = 8 小時）
    var hours: Double
    var note: String = ""
}

/// 需要使用者確認的打卡紀錄
struct Anomaly: Identifiable {
    enum Kind {
        case forgotClockOut
        case tooLong(Shift)
        case tooShort(Shift)
        case missing
    }
    let id: String
    let day: Date
    let kind: Kind
    let message: String
}

/// 這一天的出勤類型（影響加班與加班費的算法）
enum DayKind: Int, Codable, CaseIterable, Identifiable {
    case workday = 0
    case restDay = 1
    case holiday = 2
    case regularLeave = 3

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .workday: return "平日"
        case .restDay: return "休息日"
        case .holiday: return "國定假日"
        case .regularLeave: return "例假日"
        }
    }
}

/// 每月加班上限（小時）
enum OvertimeLimit {
    /// 基本上限
    static let basic: Double = 46
    /// 超過會被長官關照
    static let warning: Double = 69.5
    /// 特別申請後的最高上限
    static let special: Double = 92

    static func status(hours h: Double) -> (text: String, color: Color) {
        if h >= special { return ("已達特別申請上限 \(special.formatted()) 小時", .red) }
        if h >= warning { return ("超過 \(warning.formatted()) 小時，會被長官關照", .red) }
        if h >= basic { return ("超過基本 \(basic.formatted()) 小時，需特別申請", Theme.amber) }
        return ("基本上限內，還可加 \((basic - h).formatted(.number.precision(.fractionLength(0...1)))) 小時", Theme.accent)
    }
}

enum Theme {
    static let accent = Color(uiColor: UIColor(dynamicProvider: { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.54, green: 0.62, blue: 0.96, alpha: 1)
            : UIColor(red: 0.20, green: 0.32, blue: 0.82, alpha: 1)
    }))
    static let amber = Color(uiColor: UIColor(dynamicProvider: { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.94, green: 0.64, blue: 0.31, alpha: 1)
            : UIColor(red: 0.71, green: 0.33, blue: 0.04, alpha: 1)
    }))
}
