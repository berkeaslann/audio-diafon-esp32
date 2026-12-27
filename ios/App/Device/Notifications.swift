import ActivityKit
import UIKit
import UserNotifications

/// The bell notification, its buttons and the tokens of the lock screen card.
@MainActor
final class Notifications: NSObject {
    static let shared = Notifications()
    unowned var model: AppModel!
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let m = UNUserNotificationCenter.current()
        m.delegate = self
        let open = UNNotificationAction(identifier: "DOOR", title: "Kapıyı aç", options: [.authenticationRequired], icon: .init(systemImageName: "lock.open.fill"))
        let answer = UNNotificationAction(identifier: "ANSWER", title: "Cevapla", options: [.foreground], icon: .init(systemImageName: "phone.fill"))
        let handling = UNNotificationAction(identifier: "HANDLING", title: "Ben bakıyorum", options: [], icon: .init(systemImageName: "hand.raised.fill"))
        m.setNotificationCategories([
            UNNotificationCategory(identifier: "BELL", actions: [open, answer, handling], intentIdentifiers: []),
            UNNotificationCategory(identifier: "SECURITY", actions: [answer, handling], intentIdentifiers: []),
        ])
        Task { for await j in Activity<BellAttributes>.pushToStartTokenUpdates { model.registerToken("card", j.hex) } }
        Task { for await k in Activity<BellAttributes>.activityUpdates { watch(k) } }
    }

    private func watch(_ k: Activity<BellAttributes>) {
        Task {
            for await j in k.pushTokenUpdates {
                // The card is on screen: the separate notification for the same bell is now redundant.
                let s = try? await Server.send("activity", ["id": k.attributes.id, "token": j.hex])
                if s?.ended == true { await k.finish(.ended, after: 0) }
                try? await Task.sleep(for: .seconds(4))
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["bell-" + k.attributes.id])
            }
        }
    }

    func requestPermission() async -> Bool {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if granted { UIApplication.shared.registerForRemoteNotifications() }
        return granted
    }

    static func permission() async -> UNAuthorizationStatus { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }

    private func showLocal(_ title: String, _ text: String) {
        let i = UNMutableNotificationContent()
        i.title = title; i.body = text; i.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "result", content: i, trigger: nil))
    }
}

extension Notifications: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions {
        // While the app is open the ringing screen shows itself, no banner on top. Keep it in the list: if the phone was locked just then, it shows on the lock screen.
        let i = n.request.content
        return i.categoryIdentifier.isEmpty ? (i.sound == nil ? [] : [.banner, .sound]) : [.sound, .list]
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let action = r.actionIdentifier, id = r.notification.request.content.userInfo["id"] as? String ?? ""
        await handle(action, id)
    }

    private func handle(_ action: String, _ id: String) async {
        let backgroundTask = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(backgroundTask) }
        do {
            switch action {
            case "DOOR": try await Server.send("door", ["id": id])
            case "HANDLING": try await Server.send("handling", ["id": id])
            case "ANSWER": await model.answer()
            default: break
            }
        } catch { showLocal(action == "DOOR" ? "Kapı açılmadı" : "Olmadı", error.localizedDescription) }
    }
}
