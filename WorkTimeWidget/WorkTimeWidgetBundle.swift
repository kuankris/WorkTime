import SwiftUI
import WidgetKit

@main
struct WorkTimeWidgetBundle: WidgetBundle {
    var body: some Widget {
        WorkTimeLiveActivity()
        WorkTimeStatusWidget()
        ClockControl()
    }
}
