import UIKit

// Verified Swift functions compiled directly into the ARM64 iOS app binary.

@inline(never)
public func double(_ x: UInt64) -> UInt64 {
    x &* 2
}

@inline(never)
public func add(_ x: UInt64, _ y: UInt64) -> UInt64 {
    x &+ y
}

@inline(never)
public func increment(_ x: UInt64) -> UInt64 {
    x &+ 1
}

@inline(never)
public func maximum(_ x: UInt64, _ y: UInt64) -> UInt64 {
    x > y ? x : y
}

@inline(never)
public func isEven(_ x: UInt64) -> Bool {
    x & 1 == 0
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Reference all verified functions so the linker retains them.
        let seed = UInt64(ProcessInfo.processInfo.processIdentifier)
        let summary = "\(double(seed)), \(add(seed, 5)), \(increment(seed)), \(maximum(seed, 42)), \(isEven(seed))"
        let vc = UIViewController()
        vc.view.backgroundColor = .systemBackground
        let label = UILabel()
        label.text = "SwiftVerify ExampleApp: \(summary)"
        label.numberOfLines = 0
        label.frame = CGRect(x: 20, y: 100, width: 320, height: 120)
        vc.view.addSubview(label)
        let win = UIWindow(frame: UIScreen.main.bounds)
        win.rootViewController = vc
        win.makeKeyAndVisible()
        self.window = win
        return true
    }
}
