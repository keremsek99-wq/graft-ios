import SwiftUI
import GraftKit

@main
struct GraftApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
        }
    }
}

/// Where this copy of the app came from. Tester shortcuts exist only in debug and TestFlight builds.
enum Build {
    static let isTester: Bool = {
        #if DEBUG
        return true
        #else
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }()
}
