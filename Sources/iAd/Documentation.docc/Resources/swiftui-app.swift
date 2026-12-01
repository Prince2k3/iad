import SwiftUI
import iAd

@main @MainActor
struct ExampleApp: App {
    private let client: AdClient

    init() {
        do { client = try makeDemoClient() }
        catch { fatalError("Invalid advertising configuration: \(error)") }
    }

    var body: some Scene {
        WindowGroup {
            ContentScreen()
                .adHost(client: client)
        }
    }
}
