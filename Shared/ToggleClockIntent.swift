import AppIntents

/// 控制中心、鎖定畫面按鈕用：沒上班就上班打卡，上班中就下班打卡。
/// 這個檔案同時放在 App 與小工具裡，系統會在 App 裡執行它。
struct ToggleClockIntent: AppIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "上班／下班打卡"
    static let description = IntentDescription("沒上班就上班打卡，上班中就下班打卡。")

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await MainActor.run {
            let store = Store.shared
            if store.active == nil {
                store.clockIn()
            } else {
                store.clockOut()
            }
        }
        #endif
        return .result()
    }
}
