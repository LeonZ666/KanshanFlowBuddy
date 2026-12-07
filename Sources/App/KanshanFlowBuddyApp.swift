import SwiftUI

@main
struct KanshanFlowBuddyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            QuickConfigView(coordinator: appDelegate.coordinator)
        }
    }
}
