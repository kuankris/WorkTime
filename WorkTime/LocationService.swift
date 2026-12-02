import Foundation
import CoreLocation

/// 工作地點地理圍欄：抵達自動上班打卡、離開自動下班打卡。
/// 使用系統的區域監控，App 關閉時 iOS 也會在進出範圍時把 App 叫醒。
@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationService()

    @Published private(set) var authorization: CLAuthorizationStatus = .notDetermined
    @Published private(set) var lastMessage: String = ""
    @Published private(set) var isLocating = false

    private let manager = CLLocationManager()
    private let regionPrefix = "wp-"
    private let legacyRegionID = "office"
    private var fixHandlers: [@MainActor (CLLocationCoordinate2D?) -> Void] = []
    /// 離開後多久內回來會接續同一段工時（秒）
    private let resumeWindow: TimeInterval = 15 * 60

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        authorization = manager.authorizationStatus
    }

    /// 系統最近一次的定位（可能是舊的，只拿來當地圖的起始位置）
    var lastKnownCoordinate: CLLocationCoordinate2D? { manager.location?.coordinate }

    /// App 啟動時呼叫（包含被定位事件在背景喚醒）
    func start() {
        syncMonitoring()
    }

    func requestAlways() {
        manager.requestAlwaysAuthorization()
    }

    /// 取得目前位置一次
    func requestCurrentLocation(_ handler: @escaping @MainActor (CLLocationCoordinate2D?) -> Void) {
        switch manager.authorizationStatus {
        case .denied, .restricted:
            lastMessage = "沒有定位權限，請到 iPhone 設定允許「工時」使用定位"
            handler(nil)
        case .notDetermined:
            fixHandlers.append(handler)
            isLocating = true
            // 等使用者回應權限後，在 locationManagerDidChangeAuthorization 再定位
            manager.requestAlwaysAuthorization()
        default:
            fixHandlers.append(handler)
            isLocating = true
            manager.requestLocation()
        }
    }

    private func regionID(for place: Workplace) -> String {
        regionPrefix + place.id.uuidString
    }

    private func place(forRegion id: String) -> Workplace? {
        Store.shared.settings.workplaces.first { regionID(for: $0) == id }
    }

    /// 依設定開始或停止監控每個工作地點
    func syncMonitoring() {
        let s = Store.shared.settings
        let available = CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self)
        var wanted: [String: Workplace] = [:]
        if s.autoClockEnabled && available {
            for p in s.workplaces.prefix(WorkSettings.maxWorkplaces) {
                wanted[regionID(for: p)] = p
            }
        }

        var kept = Set<String>()
        for region in manager.monitoredRegions {
            let id = region.identifier
            guard id == legacyRegionID || id.hasPrefix(regionPrefix) else { continue }
            if let circle = region as? CLCircularRegion,
               let p = wanted[id],
               abs(circle.center.latitude - p.latitude) < 0.000001,
               abs(circle.center.longitude - p.longitude) < 0.000001,
               abs(circle.radius - clampedRadius(p.radius)) < 1 {
                // 已經在監控同一個範圍就不要重設，避免吃掉剛送達的進出事件
                kept.insert(id)
            } else {
                manager.stopMonitoring(for: region)
            }
        }

        for (id, p) in wanted where !kept.contains(id) {
            let region = CLCircularRegion(center: p.coordinate, radius: clampedRadius(p.radius), identifier: id)
            region.notifyOnEntry = true
            region.notifyOnExit = true
            manager.startMonitoring(for: region)
        }
    }

    private func clampedRadius(_ r: Double) -> Double {
        min(max(r, 100), manager.maximumRegionMonitoringDistance)
    }

    // MARK: 事件處理（主執行緒）

    private func handleEnter(regionID id: String) {
        let store = Store.shared
        guard store.settings.autoClockEnabled, let place = place(forRegion: id) else { return }
        guard store.active == nil else { return }
        let now = Date()
        if store.resumeRecentShift(within: resumeWindow, now: now, place: place) {
            lastMessage = "\(Fmt.hm(now)) 回到\(place.name)，接續剛才的工時"
            Notifier.post(title: "已回到\(place.name)", body: "\(Fmt.hm(now)) 回到\(place.name)，接續剛才的工時。")
            return
        }
        store.clockIn(at: now, auto: true, place: place)
        lastMessage = "\(Fmt.hm(now)) 抵達\(place.name)，自動上班打卡"
        Notifier.post(title: "已自動上班打卡", body: "\(Fmt.hm(now)) 抵達\(place.name)，開始計時。")
    }

    private func handleExit(regionID id: String) {
        let store = Store.shared
        guard store.settings.autoClockEnabled, let active = store.active,
              let place = place(forRegion: id) else { return }
        // 上班打卡時在別的地點，離開這裡不算下班
        if let activePlace = active.placeID, activePlace != place.id { return }
        let now = Date()
        guard let shift = store.clockOut(at: now, notify: false) else { return }
        let today = store.days(at: now)[Calendar.current.startOfDay(for: shift.start)]?.worked ?? shift.netSeconds
        lastMessage = "\(Fmt.hm(now)) 離開\(place.name)，自動下班打卡"
        Notifier.post(title: "已自動下班打卡",
                      body: "\(Fmt.hm(now)) 離開\(place.name)，今天共工作 \(today.hoursText) 小時。15 分鐘內回來會接續計時。")
    }

    private func finishFix(_ coordinate: CLLocationCoordinate2D?) {
        isLocating = false
        let handlers = fixHandlers
        fixHandlers = []
        handlers.forEach { $0(coordinate) }
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            if !self.fixHandlers.isEmpty {
                if status == .authorizedAlways || status == .authorizedWhenInUse {
                    self.manager.requestLocation()
                } else if status == .denied || status == .restricted {
                    self.lastMessage = "沒有定位權限，請到 iPhone 設定允許定位"
                    self.finishFix(nil)
                }
            }
            self.syncMonitoring()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let lat = loc.coordinate.latitude
        let lon = loc.coordinate.longitude
        Task { @MainActor in
            self.finishFix(CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in
            self.lastMessage = "定位失敗：\(message)"
            self.finishFix(nil)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        let id = region.identifier
        Task { @MainActor in self.handleEnter(regionID: id) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        let id = region.identifier
        Task { @MainActor in self.handleExit(regionID: id) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in self.lastMessage = "無法監控工作地點：\(message)" }
    }
}
