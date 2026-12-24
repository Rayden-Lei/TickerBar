import AppKit
import QuoteCore
import UserNotifications

/// 到价提醒。优先用系统通知；没授权或者不可用时，在菜单栏下面弹一个小条。
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    var fallback: (String) -> Void = { _ in }
    // 没打包成 .app 时调用通知中心会直接崩溃
    private let center = Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()

    func prepare() { center?.delegate = self }

    /// 加提醒时就先问。等到价了才问的话，人不在电脑前，第一条就漏了
    func askPermission() {
        guard let center else { return }
        Task {
            do { _ = try await center.requestAuthorization(options: [.alert, .sound]) }
            catch { NSLog("要通知权限失败：%@", String(describing: error)) }
        }
    }

    func send(title: String, body: String) {
        guard let center else { return fallback("\(title)　\(body)") }
        Task {
            do {
                guard try await center.requestAuthorization(options: [.alert, .sound]) else { return fallback("\(title)　\(body)") }
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
                try await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
            } catch {
                NSLog("系统通知发不出去：%@", String(describing: error))
                fallback("\(title)　\(body)")
            }
        }
    }

    /// 程序在前台时也照样弹出来
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
