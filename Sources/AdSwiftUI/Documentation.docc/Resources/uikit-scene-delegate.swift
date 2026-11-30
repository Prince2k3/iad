import UIKit
import AdRuntime
import AdUIKit

@MainActor
final class ExampleSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var ads: SceneAds?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene,
              let app = UIApplication.shared.delegate as? ExampleAppDelegate else { return }
        let ads = app.adClient.makeScene()
        self.ads = ads

        let content = ExampleContentController(ads: ads)
        let root = AdContainerViewController(content: content, banner: Placements.footer, ads: ads)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = root
        self.window = window
        window.makeKeyAndVisible()

        ads.registerAnchor(root)
        ads.setActive(windowScene.activationState == .foregroundActive)
    }

    func sceneDidBecomeActive(_ scene: UIScene) { ads?.setActive(true) }
    func sceneWillResignActive(_ scene: UIScene) { ads?.setActive(false) }
    func sceneDidDisconnect(_ scene: UIScene) {
        ads?.dispose()
        ads = nil
    }
}
