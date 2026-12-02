import ActivityKit
import Foundation

/// 上班中在靈動島與鎖定畫面顯示下班倒數；下班就結束
@MainActor
enum LiveActivityManager {
    private static var finishedID: UUID?

    static func sync(_ store: Store, now: Date = .now) {
        let current = Activity<WorkTimeAttributes>.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }
        guard let a = store.active else {
            if let f = store.lastFinish, now.timeIntervalSince(f.end) < 60 {
                guard finishedID != f.id else { return }
                finishedID = f.id
                finish(current, info: f, store: store, now: now)
            } else {
                for activity in current {
                    Task { await activity.end(nil, dismissalPolicy: .immediate) }
                }
            }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let st = state(store, active: a, now: now)
        // 到「預計下班」或「加班起算」時過期，系統會重畫一次，讓畫面切到下一個階段
        let next = [st.targetEnd, st.overtimeStart].filter { $0 > now }.min()
        let content = ActivityContent(state: st, staleDate: a.isOnBreak ? nil : next)
        if let first = current.first {
            Task { await first.update(content) }
            for extra in current.dropFirst() {
                Task { await extra.end(nil, dismissalPolicy: .immediate) }
            }
        } else {
            // 只能在 App 開在前景時開始；背景自動打卡的話，下次打開 App 會補上
            _ = try? Activity.request(attributes: WorkTimeAttributes(placeName: a.placeName), content: content)
        }
    }

    /// 剛下班：靈動島展開顯示「今日工作達成」，之後結束，鎖定畫面保留 15 分鐘
    private static func finish(_ activities: [Activity<WorkTimeAttributes>], info f: CelebrationInfo,
                               store: Store, now: Date) {
        let state = WorkTimeAttributes.ContentState(
            start: f.start, targetEnd: f.end, overtimeStart: f.end,
            isOnBreak: false, remainingAtPause: 0,
            monthOvertimeHours: store.monthOvertime(containing: f.end, now: now) / 3600,
            finished: .init(end: f.end, workedHours: f.worked / 3600,
                            overtimeHours: f.overtime / 3600, reached: f.reached))
        let content = ActivityContent(state: state, staleDate: nil)
        let alert = AlertConfiguration(title: f.reached ? "今日工作達成！" : "下班囉",
                                       body: "共 \(f.worked.hoursText) 小時",
                                       sound: .default)
        for activity in activities {
            Task {
                await activity.update(content, alertConfiguration: alert)
                try? await Task.sleep(for: .seconds(8))
                await activity.end(content, dismissalPolicy: .after(.now.addingTimeInterval(15 * 60)))
            }
        }
    }

    private static func state(_ store: Store, active a: ActiveShift, now: Date) -> WorkTimeAttributes.ContentState {
        let s = store.settings
        let target = s.targetSeconds
        let otBreak = Double(max(0, s.overtimeBreakMinutes)) * 60
        let worked = store.days(at: now)[Calendar.current.startOfDay(for: a.start)]?.worked ?? 0
        let remaining = target - worked

        let targetEnd: Date
        if remaining <= 0 {
            targetEnd = now.addingTimeInterval(remaining)
        } else {
            targetEnd = store.timeWhenWorked(reaches: target, now: now) ?? now.addingTimeInterval(remaining)
        }
        let overtimeStart = store.timeWhenWorked(reaches: target + otBreak, now: now)
            ?? targetEnd.addingTimeInterval(otBreak)

        return .init(start: a.start,
                     targetEnd: targetEnd,
                     overtimeStart: overtimeStart,
                     isOnBreak: a.isOnBreak,
                     remainingAtPause: max(0, remaining),
                     monthOvertimeHours: store.monthOvertime(containing: a.start, now: now) / 3600)
    }
}
