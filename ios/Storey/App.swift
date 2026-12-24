import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ a: UIApplication, configurationForConnecting s: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let c = UISceneConfiguration(name: nil, sessionRole: s.role)
        c.delegateClass = SceneDelegate.self
        return c
    }
    /// What a hardware keyboard and the menu bar of an iPad offer. The page knows the same keys itself.
    override func buildMenu(with b: any UIMenuBuilder) {
        super.buildMenu(with: b)
        guard b.system == .main else { return }
        func item(_ words: String, _ key: String, _ more: UIKeyModifierFlags = .command, _ act: Selector) -> UIKeyCommand { UIKeyCommand(title: words, action: act, input: key, modifierFlags: more) }
        b.remove(menu: .format)
        b.insertChild(UIMenu(options: .displayInline, children: [item("New Project", "n", .command, #selector(PlannerController.newProject)), item("Your Projects", "o", .command, #selector(PlannerController.projects)), item("Share", "s", [.command, .shift], #selector(PlannerController.share))]), atStartOfMenu: .file)
        b.replaceChildren(ofMenu: .undoRedo) { _ in [item("Undo", "z", .command, #selector(PlannerController.takeBack)), item("Redo", "z", [.command, .shift], #selector(PlannerController.doAgain))] }
        b.replaceChildren(ofMenu: .help) { _ in [item("Help and Keys", "/", .command, #selector(PlannerController.help))] }
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let planner = PlannerController()
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let s = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: s)
        w.rootViewController = planner
        w.makeKeyAndVisible()
        window = w
        s.sizeRestrictions?.minimumSize = CGSize(width: 340, height: 480)
        options.urlContexts.forEach { planner.receive($0.url) }
        #if DEBUG
        Check.start(planner)
        #endif
    }
    func scene(_ scene: UIScene, openURLContexts all: Set<UIOpenURLContext>) { all.forEach { planner.receive($0.url) } }
    /// The last change is written before the app sleeps.
    func sceneDidEnterBackground(_ scene: UIScene) { planner.rest() }
    func sceneWillResignActive(_ scene: UIScene) { planner.rest() }
}
