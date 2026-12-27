import ActivityKit
import AppIntents
import Foundation

/// The bell card on the lock screen and in the Dynamic Island. The server starts, updates and ends it by push.
struct BellAttributes: ActivityAttributes {
    enum Phase: String, Codable, Hashable { case ringing, opening, opened, answered, handling, failed, ended }
    struct ContentState: Codable, Hashable {
        var phase: Phase
        var who: String?
        var count: Int = 1
    }
    var id: String
    var startedAt: Double
    var date: Date { Date(timeIntervalSince1970: startedAt / 1000) }
}

extension Activity where Attributes == BellAttributes {
    static func find(_ id: String) -> Activity<BellAttributes>? { activities.first { $0.attributes.id == id } }

    func show(_ phase: BellAttributes.Phase, who: String? = nil) async {
        await update(ActivityContent(state: .init(phase: phase, who: who, count: content.state.count), staleDate: nil))
    }

    func finish(_ phase: BellAttributes.Phase, who: String? = nil, after: TimeInterval) async {
        await end(ActivityContent(state: .init(phase: phase, who: who, count: content.state.count), staleDate: nil), dismissalPolicy: .after(.now + after))
    }
}

struct OpenDoorIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Kapıyı aç"
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication   // Face ID first when locked

    @Parameter(title: "Çağrı") var id: String
    init() {}
    init(id: String) { self.id = id }

    func perform() async throws -> some IntentResult {
        let card = Activity<BellAttributes>.find(id)
        await card?.show(.opening)
        do {
            try await Server.send("door", ["id": id])
            await card?.finish(.opened, who: Identity.name, after: 20)
        } catch { await card?.show(.failed) }
        return .result()
    }
}

struct HandlingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Ben bakıyorum"
    static let isDiscoverable = false

    @Parameter(title: "Çağrı") var id: String
    init() {}
    init(id: String) { self.id = id }

    func perform() async throws -> some IntentResult {
        let card = Activity<BellAttributes>.find(id)
        do {
            try await Server.send("handling", ["id": id])
            await card?.show(.handling, who: Identity.name)
        } catch { await card?.show(.failed) }
        return .result()
    }
}
