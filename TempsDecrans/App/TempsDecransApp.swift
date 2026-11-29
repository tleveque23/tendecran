import SwiftUI
import SwiftData

@main
struct TempsDecransApp: App {
#if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
#else
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
#endif

    private let environment = AppEnvironment.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(environment.store)
                .environment(environment.sync)
                .environment(environment.session)
        }
        .modelContainer(environment.container)
#if os(macOS)
        .defaultSize(width: 1100, height: 760)
#endif
    }
}
