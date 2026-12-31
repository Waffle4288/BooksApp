import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ app: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool { true }
    func application(_ app: UIApplication, configurationForConnecting s: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: "Default", sessionRole: s.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    let web = WebViewController()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: ws)
        w.rootViewController = web
        w.makeKeyAndVisible()
        window = w
        open(options.urlContexts)
    }
    func scene(_ scene: UIScene, openURLContexts c: Set<UIOpenURLContext>) { open(c) }

    private func open(_ c: Set<UIOpenURLContext>) {
        for x in c where x.url.isFileURL {
            let ok = x.url.startAccessingSecurityScopedResource()
            defer { if ok { x.url.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: x.url) { web.receive(name: x.url.lastPathComponent, data: d) }
        }
    }
}
