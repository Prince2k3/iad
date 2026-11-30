import UIKit
import AdRuntime

@main @MainActor
final class ExampleAppDelegate: UIResponder, UIApplicationDelegate {
    let adClient: AdClient

    override init() {
        do { adClient = try makeDemoClient() }
        catch { fatalError("Invalid advertising configuration: \(error)") }
        super.init()
    }

    func application(_ application: UIApplication,
                     configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default", sessionRole: session.role)
        configuration.delegateClass = ExampleSceneDelegate.self
        return configuration
    }
}
