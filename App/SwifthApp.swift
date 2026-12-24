import SwiftUI

/// Swifth 入口（批次0骨架）。
/// 主题跟随系统，不设 preferredColorScheme。
@main
struct SwifthApp: App {
    var body: some Scene {
        WindowGroup {
            ShellRootView()
        }
    }
}
