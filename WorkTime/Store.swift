import Foundation
import Combine
import WidgetKit
import UIKit

/// 所有打卡資料與設定。存成 App 內的 JSON 檔，App 在背景被定位喚醒時也能讀寫。
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var shifts: [Shift] = []
    @Published private(set) var active: ActiveShift?
    @Published private(set) var leaves: [Leave] = []
    @Published var settings = WorkSettings() {
        didSet {
            guard !isLoading, settings != oldValue else { return }
            save()
            rescheduleReminder()
        }
    }

    /// 下班後還沒在 App 裡播過的慶祝動畫（存起來，下次打開 App 補播）
    @Published var pendingCelebration: CelebrationInfo? {
        didSet {
            let data = pendingCelebration.flatMap { try? JSONEncoder().encode($0) }
            UserDefaults.standard.set(data, forKey: Self.celebrationKey)
        }
    }
    /// 剛下班的結果，給靈動島顯示完成畫面
    private(set) var lastFinish: CelebrationInfo?
    private static let celebrationKey = "wt.pendingCelebration"

    private var isLoading = false
    private let fileURL: URL = FileManager.default
        .urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("worktime.json")

    private struct Snapshot: Codable {
        var shifts: [Shift]
        var active: ActiveShift?
        var settings: WorkSettings
        var leaves: [Leave]?
        /// 備份檔的版本與時間（App 自己存的檔案沒有）
        var backupVersion: Int?
        var backupDate: Date?
    }

    init() {
        load()
        if let data = UserDefaults.standard.data(forKey: Self.celebrationKey),
           let info = try? JSONDecoder().decode(CelebrationInfo.self, from: data),
           Date.now.timeIntervalSince(info.end) < 12 * 3600 {
            pendingCelebration = info
        }
    }

    // MARK: 存取

    private func load() {
        isLoading = true
        defer { isLoading = false }
        guard let data = try? Data(contentsOf: fileURL),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        shifts = snap.shifts.sorted { $0.start > $1.start }
        active = snap.active
        settings = snap.settings
        leaves = (snap.leaves ?? []).sorted { $0.date > $1.date }
    }

    private func save() {
        guard !isLoading else { return }
        let snap = Snapshot(shifts: shifts, active: active, settings: settings, leaves: leaves)
        guard let data = try? JSONEncoder().encode(snap) else { return }
        // 讓手機鎖定時（第一次解鎖後）也能在背景寫入
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: 打卡動作

    func clockIn(at date: Date = .now, auto: Bool = false, place: Workplace? = nil) {
        guard active == nil else { return }
        active = ActiveShift(start: date, isAuto: auto, placeID: place?.id, placeName: place?.name)
        save()
        rescheduleReminder()
    }

    @discardableResult
    func clockOut(at date: Date = .now, celebrate: Bool = true, notify: Bool = true) -> Shift? {
        guard var a = active else { return nil }
        if let bs = a.breakStart {
            a.breakSeconds += date.timeIntervalSince(bs)
            a.breakStart = nil
        }
        let lunch = WorkCalc.lunchOverlap(from: a.start, to: date, settings: settings)
        let shift = Shift(start: a.start,
                          end: date,
                          breakMinutes: Int(((a.breakSeconds + lunch) / 60).rounded()),
                          isAuto: a.isAuto,
                          placeName: a.placeName)
        shifts.append(shift)
        shifts.sort { $0.start > $1.start }
        active = nil
        save()
        if celebrate { finishCelebration(for: shift, notify: notify) }
        rescheduleReminder()
        return shift
    }

    /// 下班後：記下慶祝動畫要用的資料；App 不在前景時發一則通知
    private func finishCelebration(for shift: Shift, notify: Bool) {
        let day = Calendar.current.startOfDay(for: shift.start)
        let worked = days(at: shift.end)[day]?.worked ?? shift.netSeconds
        let firstStart = shifts.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
            .map(\.start).min() ?? shift.start
        let info = CelebrationInfo(worked: worked,
                                   target: settings.targetSeconds,
                                   overtime: WorkCalc.overtime(worked, on: day, settings: settings),
                                   start: firstStart,
                                   end: shift.end,
                                   style: .random())
        lastFinish = info
        pendingCelebration = info

        guard notify, UIApplication.shared.applicationState != .active else { return }
        var body = "\(Fmt.hm(info.start)) – \(Fmt.hm(info.end))，共 \(info.worked.hoursText) 小時"
        if info.overtime > 0 {
            body += "，加班 \(info.overtime.hoursText) 小時"
        } else if !info.reached {
            body += "，還差 \((info.target - info.worked).hoursText) 小時達標"
        }
        Notifier.post(title: info.reached ? "🎉 今日工作達成！" : "下班囉，辛苦了", body: body)
    }

    func toggleBreak(at now: Date = .now) {
        guard var a = active else { return }
        if let bs = a.breakStart {
            a.breakSeconds += now.timeIntervalSince(bs)
            a.breakStart = nil
        } else {
            a.breakStart = now
        }
        active = a
        save()
        rescheduleReminder()
    }

    func updateActiveStart(_ date: Date) {
        guard var a = active else { return }
        a.start = date
        active = a
        save()
        rescheduleReminder()
    }

    /// 離開公司不久又回來（例如定位飄移、出去買午餐），接續同一段工時
    @discardableResult
    func resumeRecentShift(within seconds: TimeInterval, now: Date = .now, place: Workplace? = nil) -> Bool {
        guard active == nil, let last = shifts.first,
              now.timeIntervalSince(last.end) >= 0,
              now.timeIntervalSince(last.end) <= seconds else { return false }
        let lunch = WorkCalc.lunchOverlap(from: last.start, to: last.end, settings: settings)
        let manualBefore = max(0, Double(last.breakMinutes) * 60 - lunch)
        let gap = now.timeIntervalSince(last.end)
        shifts.removeAll { $0.id == last.id }
        pendingCelebration = nil
        lastFinish = nil
        active = ActiveShift(start: last.start, breakStart: nil,
                             breakSeconds: manualBefore + gap, isAuto: last.isAuto,
                             placeID: place?.id, placeName: place?.name ?? last.placeName)
        save()
        rescheduleReminder()
        return true
    }

    // MARK: 編輯紀錄

    func upsert(_ shift: Shift) {
        if let i = shifts.firstIndex(where: { $0.id == shift.id }) {
            shifts[i] = shift
        } else {
            shifts.append(shift)
        }
        shifts.sort { $0.start > $1.start }
        save()
        rescheduleReminder()
    }

    func delete(_ shift: Shift) {
        shifts.removeAll { $0.id == shift.id }
        save()
        rescheduleReminder()
    }

    func deleteAll() {
        shifts = []
        active = nil
        leaves = []
        save()
        rescheduleReminder()
    }

    // MARK: 備份與還原

    /// 全部資料（紀錄、請假、設定）打包成一個 JSON 備份檔
    func backupData() -> Data {
        let snap = Snapshot(shifts: shifts, active: active, settings: settings, leaves: leaves,
                            backupVersion: 1, backupDate: .now)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? enc.encode(snap)) ?? Data()
    }

    /// 讀備份檔但先不套用，回傳摘要給使用者確認
    func previewBackup(_ data: Data) throws -> (shifts: Int, leaves: Int, date: Date?) {
        let snap = try JSONDecoder().decode(Snapshot.self, from: data)
        return (snap.shifts.count, snap.leaves?.count ?? 0, snap.backupDate)
    }

    /// 用備份檔取代目前的全部資料
    func restoreBackup(_ data: Data) throws {
        let snap = try JSONDecoder().decode(Snapshot.self, from: data)
        isLoading = true
        shifts = snap.shifts.sorted { $0.start > $1.start }
        active = snap.active
        settings = snap.settings
        leaves = (snap.leaves ?? []).sorted { $0.date > $1.date }
        isLoading = false
        save()
        rescheduleReminder()
    }

    // MARK: 請假

    func upsertLeave(_ leave: Leave) {
        if let i = leaves.firstIndex(where: { $0.id == leave.id }) {
            leaves[i] = leave
        } else {
            leaves.append(leave)
        }
        leaves.sort { $0.date > $1.date }
        save()
        rescheduleReminder()
    }

    func deleteLeave(_ leave: Leave) {
        leaves.removeAll { $0.id == leave.id }
        save()
        rescheduleReminder()
    }

    /// 某天請假的總時數
    func leaveHours(on day: Date) -> Double {
        let cal = Calendar.current
        return leaves.filter { cal.isDate($0.date, inSameDayAs: day) }.reduce(0) { $0 + $1.hours }
    }

    /// 某年某種假用了幾小時
    func leaveHoursUsed(_ type: LeaveType, year: Int) -> Double {
        let cal = Calendar.current
        return leaves.filter { $0.type == type && cal.component(.year, from: $0.date) == year }
            .reduce(0) { $0 + $1.hours }
    }

    // MARK: 打卡異常

    /// 需要使用者確認的打卡紀錄（忘記下班、工時太長或太短、平日沒打卡）
    func anomalies(now: Date = .now) -> [Anomaly] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let dismissed = Set(settings.dismissedAnomalies)
        var list: [Anomaly] = []

        if let a = active, cal.startOfDay(for: a.start) < today {
            list.append(Anomaly(id: "open-\(Int(a.start.timeIntervalSince1970))", day: a.start, kind: .forgotClockOut,
                                message: "\(Fmt.md(a.start)) \(Fmt.hm(a.start)) 上班後還沒打下班卡"))
        }
        let recent = shifts.filter { $0.start >= cal.date(byAdding: .day, value: -14, to: today) ?? today }
        for s in recent {
            if s.netSeconds > 14 * 3600 {
                list.append(Anomaly(id: "long-\(s.id)", day: s.start, kind: .tooLong(s),
                                    message: "\(Fmt.md(s.start)) 工時 \(s.netSeconds.hoursText) 小時，可能忘了打卡"))
            } else if s.netSeconds < 30 * 60 {
                list.append(Anomaly(id: "short-\(s.id)", day: s.start, kind: .tooShort(s),
                                    message: "\(Fmt.md(s.start)) 只有 \(Int(s.netSeconds / 60)) 分鐘，可能打錯卡"))
            }
        }
        let worked = Set(shifts.map { cal.startOfDay(for: $0.start) } + (active.map { [cal.startOfDay(for: $0.start)] } ?? []))
        // 只檢查開始使用 App 之後的日子
        let firstDay = (shifts.map { cal.startOfDay(for: $0.start) } + (active.map { [cal.startOfDay(for: $0.start)] } ?? [])).min() ?? today
        for offset in 1...7 {
            guard let day = cal.date(byAdding: .day, value: -offset, to: today), day >= firstDay,
                  dayKind(day) == .workday, !worked.contains(day), leaveHours(on: day) < 8 else { continue }
            list.append(Anomaly(id: "missing-\(WorkCalc.dayKey(day))", day: day, kind: .missing,
                                message: "\(Fmt.md(day))（\(Fmt.weekday(day))）沒有打卡紀錄"))
        }
        return list.filter { !dismissed.contains($0.id) }.sorted { $0.day > $1.day }
    }

    /// 使用者確認沒問題，不再提醒
    func dismissAnomaly(_ a: Anomaly) {
        var ids = settings.dismissedAnomalies
        ids.append(a.id)
        settings.dismissedAnomalies = Array(ids.suffix(200))
    }

    // MARK: 工作地點

    func saveWorkplace(_ place: Workplace) {
        var s = settings
        if let i = s.workplaces.firstIndex(where: { $0.id == place.id }) {
            s.workplaces[i] = place
        } else if s.workplaces.count < WorkSettings.maxWorkplaces {
            s.workplaces.append(place)
        }
        settings = s
    }

    func deleteWorkplace(_ place: Workplace) {
        settings.workplaces.removeAll { $0.id == place.id }
    }

    // MARK: 計算

    func activeWorked(at now: Date) -> TimeInterval {
        guard let a = active else { return 0 }
        let lunch = WorkCalc.lunchOverlap(from: a.start, to: now, settings: settings)
        return max(0, now.timeIntervalSince(a.start) - a.manualBreak(at: now) - lunch)
    }

    /// 這一期加班的範圍：每月重置日起算；這期內有手動重置的話，從手動重置那天起算
    func overtimePeriod(containing date: Date) -> DateInterval {
        let cycle = WorkCalc.overtimeCycle(for: date, cycleDay: settings.overtimeCycleDay)
        let day = Calendar.current.startOfDay(for: date)
        if let r = settings.overtimeResetDate.map({ Calendar.current.startOfDay(for: $0) }),
           r > cycle.start, r <= day {
            return DateInterval(start: r, end: cycle.end)
        }
        return cycle
    }

    /// 手動重置加班：今天起算新的一期
    func resetOvertime(at date: Date = .now) {
        settings.overtimeResetDate = date
    }

    func undoOvertimeReset() {
        settings.overtimeResetDate = nil
    }

    /// 這一期的可計加班（秒），依上班那天計算
    func monthOvertime(containing date: Date, now: Date, excluding skipDay: Date? = nil) -> TimeInterval {
        let period = overtimePeriod(containing: date)
        return days(at: now).values
            .filter { $0.day >= period.start && $0.day < period.end && $0.day != skipDay }
            .reduce(0) { $0 + WorkCalc.limitOvertime($1.worked, on: $1.day, settings: settings) }
    }

    func dayKind(_ day: Date) -> DayKind { WorkCalc.dayKind(day, settings: settings) }

    /// 標記某天的類型；跟預設一樣就移除標記
    func setDayKind(_ kind: DayKind, for day: Date) {
        let key = WorkCalc.dayKey(day)
        if kind == WorkCalc.defaultDayKind(day, settings: settings) {
            settings.dayKindOverrides[key] = nil
        } else {
            settings.dayKindOverrides[key] = kind.rawValue
        }
    }

    /// 這一期的加班費試算
    func monthOvertimePay(containing date: Date, now: Date) -> Double {
        let period = overtimePeriod(containing: date)
        return days(at: now).values
            .filter { $0.day >= period.start && $0.day < period.end }
            .reduce(0) { sum, d in
                sum + WorkCalc.overtimePay(WorkCalc.overtime(d.worked, on: d.day, settings: settings), on: d.day, settings: settings)
            }
    }

    /// 以「上班那天」分組的每日彙總
    func days(at now: Date) -> [Date: DaySummary] {
        let cal = Calendar.current
        var map: [Date: DaySummary] = [:]

        func add(_ dayKey: Date, worked: TimeInterval, shift: Shift?, live: Bool,
                 first: Date, last: Date, brk: TimeInterval) {
            var d = map[dayKey] ?? DaySummary(day: dayKey)
            d.worked += worked
            if let shift { d.shifts.append(shift) }
            d.hasLive = d.hasLive || live
            d.firstIn = min(d.firstIn ?? first, first)
            d.lastOut = max(d.lastOut ?? last, last)
            d.breakSeconds += brk
            map[dayKey] = d
        }

        for s in shifts {
            add(cal.startOfDay(for: s.start), worked: s.netSeconds, shift: s, live: false,
                first: s.start, last: s.end, brk: Double(s.breakMinutes) * 60)
        }
        if let a = active {
            let brk = a.manualBreak(at: now) + WorkCalc.lunchOverlap(from: a.start, to: now, settings: settings)
            add(cal.startOfDay(for: a.start), worked: activeWorked(at: now), shift: nil, live: true,
                first: a.start, last: now, brk: brk)
        }
        for key in map.keys {
            map[key]?.shifts.sort { $0.start < $1.start }
        }
        return map
    }

    /// 今天預計滿工時的時間（休息中或已滿則為 nil）
    func estimatedEnd(now: Date) -> Date? {
        timeWhenWorked(reaches: settings.targetSeconds, now: now)
    }

    /// 照目前繼續上班，今天的工時何時會到達 total（已扣午休；休息中、沒上班或已經到達則為 nil）
    func timeWhenWorked(reaches total: TimeInterval, now: Date) -> Date? {
        guard let a = active, !a.isOnBreak else { return nil }
        let today = days(at: now)[Calendar.current.startOfDay(for: now)]?.worked ?? 0
        let remain = total - today
        guard remain > 0 else { return nil }
        var t = now.addingTimeInterval(remain)
        for _ in 0..<4 {
            t = now.addingTimeInterval(remain + WorkCalc.lunchOverlap(shiftStart: a.start, from: now, to: t, settings: settings))
        }
        return t
    }

    func rescheduleReminder() {
        Notifier.reschedule(plannedNotifications(now: .now))
        RainService.shared.refresh(store: self)
        LiveActivityManager.sync(self)
        updateWidgets()
    }

    /// 把最新狀態寫給主畫面小工具與控制中心按鈕，並請系統重畫
    func updateWidgets(now: Date = .now) {
        let cal = Calendar.current
        let today = days(at: now)[cal.startOfDay(for: now)]
        let activeDay = active.map { days(at: now)[cal.startOfDay(for: $0.start)] } ?? nil
        let s = settings
        WidgetSnapshot(updated: now,
                       isWorking: active != nil,
                       isOnBreak: active?.isOnBreak ?? false,
                       start: active?.start,
                       targetEnd: active == nil ? nil : (estimatedEnd(now: now) ?? now),
                       todayWorked: (activeDay ?? today)?.worked ?? 0,
                       targetSeconds: s.targetSeconds,
                       lunchFrom: s.lunchEnabled ? active.map { $0.start.addingTimeInterval(WorkCalc.lunchAfter) } : nil,
                       lunchTo: s.lunchEnabled ? active.map { $0.start.addingTimeInterval(WorkCalc.lunchAfter + WorkCalc.lunchLength) } : nil,
                       monthOvertimeHours: monthOvertime(containing: now, now: now) / 3600,
                       monthPay: s.monthlySalary > 0 ? monthOvertimePay(containing: now, now: now) : nil,
                       lastOut: today?.hasLive == false ? today?.lastOut : nil)
            .save()
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
        PhoneSync.shared.push(self, now: now)
    }

    /// 依目前打卡狀態與設定，算出接下來要跳的所有提醒
    func plannedNotifications(now: Date) -> [Notifier.Planned] {
        let s = settings
        var list: [Notifier.Planned] = []
        func at(_ worked: TimeInterval, _ id: String, _ title: String, _ body: String) {
            if let d = timeWhenWorked(reaches: worked, now: now) {
                list.append(.init(id: id, date: d, title: title, body: body))
            }
        }
        let target = s.targetSeconds
        let otStart = target + Double(max(0, s.overtimeBreakMinutes)) * 60
        let minimum = Double(max(0, s.overtimeMinimumMinutes)) * 60
        let unit = Double(max(1, s.overtimeUnitMinutes)) * 60

        if s.notifyBeforeEndMinutes > 0 {
            at(target - Double(s.notifyBeforeEndMinutes) * 60, "beforeEnd",
               "再 \(s.notifyBeforeEndMinutes) 分鐘下班", "今天的標準工時快做滿了。")
        }
        if s.notifyEndOfDay {
            let next = s.overtimeBreakMinutes > 0 ? "要加班的話，休息 \(s.overtimeBreakMinutes) 分鐘後開始算加班。" : "之後開始算加班。"
            at(target, "endOfDay", "已滿標準工時", "可以下班了。" + next)
        }
        if s.notifyOvertime {
            if otStart > target {
                let need = minimum > 0 ? "，滿 \(minimum.hoursText) 小時才算" : ""
                at(otStart, "otStart", "加班開始計時", "從現在起算加班時間\(need)。")
            }
            if minimum > 0 {
                at(otStart + minimum, "otFirst", "加班滿 \(minimum.hoursText) 小時",
                   "已經可以算 \(minimum.hoursText) 小時加班，之後每 \(Int(unit / 60)) 分鐘再加一段。")
            }
        }
        if s.notifyOvertime, let a = active {
            // 本月加班即將跨過上限時提醒
            let today = Calendar.current.startOfDay(for: a.start)
            let before = monthOvertime(containing: today, now: now, excluding: today)
            let limits: [(Double, String, String)] = [
                (OvertimeLimit.basic, "本月加班達 \(OvertimeLimit.basic.formatted()) 小時",
                 "已到基本上限，再加班需要特別申請（最多 \(OvertimeLimit.special.formatted()) 小時）。"),
                (OvertimeLimit.warning, "本月加班達 \(OvertimeLimit.warning.formatted()) 小時",
                 "再加下去會被長官關照，注意一下。"),
                (OvertimeLimit.special, "本月加班達 \(OvertimeLimit.special.formatted()) 小時上限",
                 "已到特別申請的最高上限，不能再加班了。"),
            ]
            for (i, (limit, title, body)) in limits.enumerated() {
                let need = limit * 3600 - before
                guard need > 0 else { continue }
                let ot = need <= minimum ? minimum : minimum + ((need - minimum) / unit).rounded(.up) * unit
                at(otStart + ot, "monthLimit\(i)", title, body)
            }
        }
        if s.notifyOvertimeSteps {
            // 第一段之後每個單位提醒一次，最多算到加班 4 小時
            var ot = max(minimum, unit)
            if minimum > 0 { ot = minimum + unit }
            var k = 0
            while ot <= 4 * 3600, k < 8 {
                at(otStart + ot, "otStep\(k)", "加班已累計 \(ot.hoursText) 小時", "還沒要下班的話，下一段是 \((ot + unit).hoursText) 小時。")
                ot += unit; k += 1
            }
        }
        if s.notifyForgotClockOutHours > 0 {
            at(otStart + Double(s.notifyForgotClockOutHours) * 3600, "forgotOut",
               "還在上班嗎？", "已經加班 \(s.notifyForgotClockOutHours) 小時了，如果已經離開，記得補打下班卡。")
        }
        if s.notifyClockIn {
            list += clockInReminders(now: now)
        }
        if s.notifyAnomalies {
            let cal = Calendar.current
            if let a = active,
               let nextMorning = cal.date(byAdding: .minute, value: 24 * 60 + s.workStartMinutes - 30,
                                          to: cal.startOfDay(for: a.start)) {
                list.append(.init(id: "openOvernight", date: nextMorning, title: "昨天忘了打下班卡？",
                                  body: "\(Fmt.hm(a.start)) 上班後一直沒有下班打卡，打開 App 補上下班時間。"))
            }
            let issues = anomalies(now: now).count
            if issues > 0, let tomorrow = cal.date(byAdding: .minute, value: 24 * 60 + 12 * 60 + 30, to: cal.startOfDay(for: now)) {
                list.append(.init(id: "anomalies", date: tomorrow, title: "有 \(issues) 筆打卡紀錄要確認",
                                  body: "打開 App，在「今日」頁確認或修正。"))
            }
        }
        // iOS 每個 App 最多保留 64 則排定的通知，只留最近的
        return Array(list.filter { $0.date > now }.sorted { $0.date < $1.date }.prefix(60))
    }

    /// 接下來 7 天的平日上班提醒，當天已經打卡就跳過
    private func clockInReminders(now: Date) -> [Notifier.Planned] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        var worked = Set(shifts.map { cal.startOfDay(for: $0.start) })
        if let a = active { worked.insert(cal.startOfDay(for: a.start)) }
        var list: [Notifier.Planned] = []
        for offset in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: today),
                  !cal.isDateInWeekend(day), !worked.contains(day), leaveHours(on: day) < 8,
                  dayKind(day) == .workday,
                  let when = cal.date(byAdding: .minute, value: settings.workStartMinutes, to: day),
                  when > now else { continue }
            list.append(.init(id: "clockIn\(offset)", date: when,
                              title: "還沒打上班卡", body: "上班時間到了，記得打卡。"))
        }
        return list
    }

    // MARK: 匯出

    func csv() -> String {
        func cell(_ s: String) -> String {
            s.contains(",") || s.contains("\"") || s.contains("\n")
                ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                : s
        }
        var lines = ["日期,上班,下班,休息(分),工時(小時),地點,備註,自動打卡"]
        for s in shifts.sorted(by: { $0.start < $1.start }) {
            lines.append([
                Fmt.ymd(s.start), Fmt.hm(s.start), Fmt.hm(s.end),
                String(s.breakMinutes), String(format: "%.2f", s.netSeconds / 3600),
                cell(s.placeName ?? ""), cell(s.note), s.isAuto ? "是" : ""
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }
}
