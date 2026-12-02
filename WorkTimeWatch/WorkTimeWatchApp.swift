import SwiftUI

@main
struct WorkTimeWatchApp: App {
    @StateObject private var model = WatchModel.shared
    var body: some Scene {
        WindowGroup {
            WatchContentView().environmentObject(model)
                .onAppear { model.requestSync() }
        }
    }
}
