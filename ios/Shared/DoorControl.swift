import AppIntents
import UserNotifications

/// The "Kapıyı aç" control. A LiveActivityIntent runs in the app's process: only the app can read the pairing key.
/// A control has no room for a result, so a notification says what happened.
struct OpenDoorControlIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Kapıyı aç"
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication   // Face ID first when locked

    func perform() async throws -> some IntentResult {
        let i = UNMutableNotificationContent()
        do {
            i.title = try await Server.send("door").text ?? "Kapı açıldı"
        } catch {
            i.title = "Kapı açılmadı"; i.body = error.localizedDescription; i.sound = .default
        }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "result", content: i, trigger: nil))
        return .result()
    }
}
