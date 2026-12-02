import Foundation
import CoreLocation
import UserNotifications

/// 下班天氣提醒：上班中查一次下班那個小時的降雨機率（Open‑Meteo，免金鑰），
/// 超過門檻就在下班前 30 分鐘提醒帶傘。只送出座標，不送任何個人資料。
@MainActor
final class RainService: ObservableObject {
    static let shared = RainService()

    struct Forecast: Equatable {
        var hour: Date          // 下班那個整點
        var probability: Int    // 降雨機率 %
        var fetched: Date
    }

    @Published private(set) var forecast: Forecast?

    static let enabledKey = "rain.enabled"
    static let thresholdKey = "rain.threshold"
    private static let notificationID = "rain.endOfDay"

    var enabled: Bool { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
    var threshold: Int { UserDefaults.standard.object(forKey: Self.thresholdKey) as? Int ?? 50 }

    private var inFlight = false

    /// 上班狀態改變或回到前景時呼叫；沒上班就清掉提醒
    func refresh(store: Store, now: Date = .now) {
        guard enabled, store.active != nil, let end = store.estimatedEnd(now: now) else {
            clear()
            return
        }
        let hour = Calendar.current.dateInterval(of: .hour, for: end)!.start
        // 同一個下班整點 30 分鐘內查過就不重查
        if let f = forecast, f.hour == hour, now.timeIntervalSince(f.fetched) < 1800 {
            schedule(end: end)
            return
        }
        guard !inFlight, let coord = coordinate(store) else { return }
        inFlight = true
        Task {
            defer { inFlight = false }
            guard let p = await Self.fetchProbability(at: coord, hour: hour) else { return }
            forecast = Forecast(hour: hour, probability: p, fetched: .now)
            schedule(end: end)
        }
    }

    private func coordinate(_ store: Store) -> CLLocationCoordinate2D? {
        if let id = store.active?.placeID, let p = store.settings.workplaces.first(where: { $0.id == id }) {
            return p.coordinate
        }
        return LocationService.shared.lastKnownCoordinate ?? store.settings.workplaces.first?.coordinate
    }

    private func schedule(end: Date) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
        guard let f = forecast, f.probability >= threshold else { return }
        let fire = end.addingTimeInterval(-30 * 60)
        let delay = max(5, fire.timeIntervalSinceNow)
        guard end.timeIntervalSinceNow > 0 else { return }
        let content = UNMutableNotificationContent()
        content.title = "☔️ 下班可能會下雨"
        content.body = "\(Fmt.hm(f.hour)) 左右降雨機率 \(f.probability)%，記得帶傘！"
        content.sound = .default
        center.add(UNNotificationRequest(identifier: Self.notificationID, content: content,
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)))
    }

    func clear() {
        forecast = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
    }

    private struct Response: Decodable {
        struct Hourly: Decodable {
            let time: [Int]
            let precipitation_probability: [Int?]
        }
        let hourly: Hourly
    }

    private static func fetchProbability(at c: CLLocationCoordinate2D, hour: Date) async -> Int? {
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            .init(name: "latitude", value: String(format: "%.3f", c.latitude)),
            .init(name: "longitude", value: String(format: "%.3f", c.longitude)),
            .init(name: "hourly", value: "precipitation_probability"),
            .init(name: "timeformat", value: "unixtime"),
            .init(name: "forecast_days", value: "2"),
        ]
        guard let url = comps.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let r = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        let target = Int(hour.timeIntervalSince1970)
        guard let i = r.hourly.time.firstIndex(of: target) else { return nil }
        return r.hourly.precipitation_probability[i]
    }
}

import SwiftUI

struct RainSection: View {
    @EnvironmentObject private var store: Store
    @AppStorage(RainService.enabledKey) private var enabled = true
    @AppStorage(RainService.thresholdKey) private var threshold = 50

    var body: some View {
        Section {
            Toggle("下班可能下雨時提醒帶傘", isOn: $enabled)
            if enabled {
                Picker("降雨機率超過", selection: $threshold) {
                    ForEach([30, 40, 50, 60, 70], id: \.self) { Text("\($0)%").tag($0) }
                }
            }
        } header: {
            Text("天氣")
        } footer: {
            Text("上班中會查詢下班那個小時的降雨機率，在下班前 30 分鐘提醒。只會把大概位置（公司或目前位置）送到 Open‑Meteo 查天氣。")
        }
        .onChange(of: enabled) { RainService.shared.refresh(store: store) }
        .onChange(of: threshold) { RainService.shared.refresh(store: store) }
    }
}

/// 今日頁的小提示：下班時段會下雨才顯示
struct RainChip: View {
    @ObservedObject private var rain = RainService.shared
    @AppStorage(RainService.thresholdKey) private var threshold = 50

    var body: some View {
        if let f = rain.forecast, f.probability >= threshold {
            Label("\(Fmt.hm(f.hour)) 下班時降雨機率 \(f.probability)%，記得帶傘", systemImage: "umbrella.fill")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.cyan)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .cardBackground(16, tint: Color.cyan.opacity(0.12))
        }
    }
}
