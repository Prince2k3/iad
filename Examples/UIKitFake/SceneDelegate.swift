import UIKit
import AdRuntime
import AdUIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var ads: SceneAds?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let ads = DemoConfiguration.shared.client.makeScene()
        self.ads = ads
        let tabs = UITabBarController()
        let game = DemoController(ads: ads)
        game.tabBarItem = UITabBarItem(title: "Play", image: UIImage(systemName: "gamecontroller"), tag: 0)
        let article = ArticleController(ads: ads)
        article.tabBarItem = UITabBarItem(title: "Article", image: UIImage(systemName: "doc.text"), tag: 1)
        tabs.viewControllers = [game, article]
        let root = AdContainerViewController(content: tabs, banner: DemoConfiguration.footer, ads: ads)
        game.reloadBanners = { [weak root, weak article] in root?.banner.reload(); article?.reload() }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = root; window.makeKeyAndVisible(); self.window = window
        _ = ads.registerAnchor(root)
        ads.setActive(scene.activationState == .foregroundActive)
    }
    func sceneDidBecomeActive(_ scene: UIScene) { ads?.setActive(true) }
    func sceneWillResignActive(_ scene: UIScene) { ads?.setActive(false) }
    func sceneDidDisconnect(_ scene: UIScene) { ads?.dispose(); ads = nil }
}
