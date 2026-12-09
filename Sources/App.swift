import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private var saver: Timer?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        SessionStore.shared.restore()
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = MainViewController()
        w.makeKeyAndVisible()
        window = w
        application.isIdleTimerDisabled = true
        // حفظ الجلسات كل نصف دقيقة وعند الخروج
        saver = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in SessionStore.shared.save() }
        return true
    }

    func applicationWillResignActive(_ application: UIApplication) { SessionStore.shared.save() }
    func applicationDidEnterBackground(_ application: UIApplication) { SessionStore.shared.save() }
    func applicationWillTerminate(_ application: UIApplication) { SessionStore.shared.save() }
}
