import AppIntents
import SwiftUI
import WidgetKit

/// 控制中心、鎖定畫面的打卡按鈕
struct ClockControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "WorkTimeClockControl", provider: Provider()) { isWorking in
            ControlWidgetButton(action: ToggleClockIntent()) {
                Label(isWorking ? "下班打卡" : "上班打卡",
                      systemImage: isWorking ? "figure.walk.departure" : "clock.badge.checkmark")
            }
        }
        .displayName("WorkTime 打卡")
        .description("一鍵上班或下班打卡。")
    }

    struct Provider: ControlValueProvider {
        var previewValue: Bool { false }
        func currentValue() async throws -> Bool { WidgetSnapshot.load()?.isWorking ?? false }
    }
}
