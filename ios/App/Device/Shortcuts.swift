import AppIntents

/// Siri and the Shortcuts app: only the door, with or without a ringing bell. Security calls are answered by hand.
/// The answer is spoken, an error too.
struct OpenDoorShortcut: AppIntent {
    static let title: LocalizedStringResource = "Kapıyı aç"
    static let description = IntentDescription("Sokak kapısını açar.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = try await Server.send("door")
        return .result(dialog: "\(s.text ?? "Kapı açıldı")")
    }
}

struct DiafonShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenDoorShortcut(), phrases: ["\(.applicationName) ile kapıyı aç", "\(.applicationName) kapıyı aç"], shortTitle: "Kapıyı aç", systemImageName: "lock.open.fill")
    }
}
