import Foundation
import WatchConnectivity
import WatchKit
import WidgetKit

/// 手錶端：保存 iPhone 傳來的狀態，打卡時把指令送回 iPhone
@MainActor
final class WatchModel: NSObject, ObservableObject {
    static let shared = WatchModel()
    private let saveKey = "wt.watchState"

    @Published private(set) var state: WatchState?
    @Published var celebrate: WatchState?
    @Published private(set) var reachable = false
    /// 送出打卡、還沒收到 iPhone 回覆
    @Published private(set) var pending = false

    override init() {
        super.init()
        state = WatchState.loadShared() ?? WatchState.decode(UserDefaults.standard.data(forKey: saveKey))
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    func toggle() { send(.toggle) }
    func toggleBreak() { send(.toggleBreak) }

    /// 請 iPhone 傳一次最新狀態
    func requestSync() {
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { return }
        s.sendMessage([WatchState.actionKey: WatchAction.sync.rawValue], replyHandler: { _ in }, errorHandler: nil)
    }

    private func send(_ action: WatchAction) {
        let msg = [WatchState.actionKey: action.rawValue]
        let s = WCSession.default
        pending = true
        WKInterfaceDevice.current().play(.click)
        if s.isReachable {
            s.sendMessage(msg, replyHandler: { _ in }, errorHandler: { _ in
                s.transferUserInfo(msg)
            })
        } else {
            // iPhone 暫時連不到：排隊，連上後 iPhone 會處理
            s.transferUserInfo(msg)
        }
    }

    fileprivate func apply(_ new: WatchState) {
        guard new.updated >= (state?.updated ?? .distantPast) else { return }
        let wasWorking = state?.isWorking ?? false
        state = new
        pending = false
        UserDefaults.standard.set(new.encoded(), forKey: saveKey)
        new.saveShared()
        WidgetCenter.shared.reloadAllTimelines()
        if wasWorking && !new.isWorking {
            WKInterfaceDevice.current().play(.success)
            celebrate = new
        } else if !wasWorking && new.isWorking {
            WKInterfaceDevice.current().play(.start)
        }
    }
}

extension WatchModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let ctx = session.receivedApplicationContext[WatchState.key]
        let r = session.isReachable
        Task { @MainActor in
            self.reachable = r
            if let st = WatchState.decode(ctx) { self.apply(st) }
            self.requestSync()
        }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let r = session.isReachable
        Task { @MainActor in self.reachable = r; if r { self.requestSync() } }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext ctx: [String: Any]) {
        let d = ctx[WatchState.key]
        Task { @MainActor in if let st = WatchState.decode(d) { self.apply(st) } }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let d = message[WatchState.key]
        Task { @MainActor in if let st = WatchState.decode(d) { self.apply(st) } }
    }
}
