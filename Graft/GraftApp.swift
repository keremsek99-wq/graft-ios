import SwiftUI
import GraftKit

@main
struct GraftApp: App {
    @State private var backend = Backend.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(backend)
                .onOpenURL { url in
                    Task { await backend.handle(url: url) }
                }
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
