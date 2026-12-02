import Foundation
import WatchConnectivity

/// iPhone 端：把狀態推給手錶、接收手錶的打卡指令
final class PhoneSync: NSObject, WCSessionDelegate {
    static let shared = PhoneSync()
    private var last: WatchState?

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    @MainActor
    func push(_ store: Store, now: Date = .now) {
        let s = store.settings
        let period = store.overtimePeriod(containing: now)
        let cal = Calendar.current
        let days = store.days(at: now)
        let today = days[cal.startOfDay(for: now)]
        var targetEnd: Date?, otStart: Date?, worked = today?.worked ?? 0
        if let a = store.active {
            worked = days[cal.startOfDay(for: a.start)]?.worked ?? 0
            let remaining = s.targetSeconds - worked
            let te = remaining <= 0 ? now.addingTimeInterval(remaining)
                : (store.timeWhenWorked(reaches: s.targetSeconds, now: now) ?? now.addingTimeInterval(remaining))
            let otBreak = Double(max(0, s.overtimeBreakMinutes)) * 60
            targetEnd = te
            otStart = store.timeWhenWorked(reaches: s.targetSeconds + otBreak, now: now) ?? te.addingTimeInterval(otBreak)
        }
        let st = WatchState(updated: now,
                            isWorking: store.active != nil,
                            isOnBreak: store.active?.isOnBreak ?? false,
                            start: store.active?.start,
                            targetEnd: targetEnd,
                            overtimeStart: otStart,
                            targetSeconds: s.targetSeconds,
                            todayWorked: worked,
                            periodOvertimeHours: store.monthOvertime(containing: now, now: now) / 3600,
                            periodStart: period.start,
                            periodEnd: period.end,
                            lastOut: today?.hasLive == false ? today?.lastOut : nil)
        last = st
        send(st)
    }

    private func send(_ st: WatchState) {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated,
              let data = st.encoded() else { return }
        try? session.updateApplicationContext([WatchState.key: data])
        if session.isReachable {
            session.sendMessage([WatchState.key: data], replyHandler: nil, errorHandler: nil)
        }
    }

    private func handle(_ msg: [String: Any]) {
        guard let raw = msg[WatchState.actionKey] as? String, let action = WatchAction(rawValue: raw) else { return }
        DispatchQueue.main.async {
            let store = Store.shared
            switch action {
            case .toggle:
                if store.active == nil { store.clockIn() } else { store.clockOut() }
            case .toggleBreak:
                store.toggleBreak()
            case .sync:
                break
            }
            self.push(store)
        }
    }

    // MARK: WCSessionDelegate
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async { self.push(Store.shared) }
    }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    func sessionWatchStateDidChange(_ session: WCSession) {
        DispatchQueue.main.async { self.push(Store.shared) }
    }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { handle(message) }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        handle(message); replyHandler([:])
    }
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { handle(userInfo) }
}
