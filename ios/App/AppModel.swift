import AVFoundation
import SwiftUI
import UserNotifications

/// The single state of the app: live information from the server, the ongoing conversation and the short message on screen.
@MainActor @Observable
final class AppModel {
    enum Connection { case waiting, connected, lost }
    enum DoorState { case idle, opening, opened }
    struct Message: Equatable { var text: String; var good: Bool }
    struct Conversation: Equatable {
        var type: Status.CallType?          // nil: listening outside without a bell
        var id: String?
        var isTest: Bool { id?.hasPrefix("TEST") == true }
        var startedAt = Date.now
        var ready = false
        var talking = false
    }

    private(set) var paired = Identity.key != nil
    private(set) var status: Status?
    private(set) var connection = Connection.waiting
    private(set) var door = DoorState.idle
    private(set) var conversation: Conversation?
    private(set) var autoOpenUntil: Date?      // the next bell before this time opens the door by itself
    private(set) var wave = [Float](repeating: 0, count: 34)
    private(set) var message: Message?
    var setupDone: Bool { didSet { UserDefaults.standard.set(setupDone, forKey: "setupDone") } }
    var setupCode: String?          // pairing code that arrived through a link

    private let audio = AudioLine()
    private var stream: Task<Void, Never>?
    private var meter: Task<Void, Never>?
    private var messageTimer: Task<Void, Never>?
    private var hangupAt: Double?
    private var inForeground = false
    private var micAllowed = false             // asking iOS every time delays the button; iOS restarts the app when this is turned off
    private(set) var isActive = false          // in front and usable; false on the call screen and the lock screen
    private var tokens: [String: String] = [:]
    private var bell: AVAudioPlayer?

    init() {
        setupDone = UserDefaults.standard.bool(forKey: "setupDone")
        CallManager.shared.model = self
        Notifications.shared.model = self
        audio.onTalkError = { [weak self] m in self?.conversation?.talking = false; self?.show(m, good: false) }
    }

    func start() {
        Notifications.shared.start()
        guard paired else { return }
        CallManager.shared.register()
        Task {
            switch await Notifications.permission() {
            case .authorized: UIApplication.shared.registerForRemoteNotifications()
            case .denied: registerToken("alert", "")   // permission was turned off: let the server fall back to the old route
            default: break
            }
        }
    }

    // MARK: Derived state

    var call: Status.Call? { status?.call }
    var ringing: Bool { call != nil && call?.answer == nil }
    var lineReady: Bool { connection == .connected && status?.connected == true && status?.powered == true }

    var statusText: String {
        switch connection {
        case .waiting: "Bağlanıyor"
        case .lost: "Eve ulaşılamıyor"
        case .connected: status?.connected != true ? "Diafon bağlı değil" : status?.powered != true ? "Diafonun elektriği yok" : "Bağlı"
        }
    }

    // MARK: Live stream

    func setForeground(_ o: Bool) {
        inForeground = o
        if o { openStream() } else if conversation == nil && CallManager.shared.active == nil { closeStream() }
    }

    func setActive(_ a: Bool) {
        guard a != isActive else { return }
        isActive = a
        guard CallManager.shared.active != nil else { return }
        stopTalking()                          // talking was left on in the call screen: from here on the button in the app decides
        CallManager.shared.matchMute()
    }

    private func openStream() {
        guard paired, stream == nil else { return }
        stream = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    for try await d in Server.stream() { self?.update(d) }
                } catch let h as Server.Failure where h.code == 401 {
                    self?.unpair(); return
                } catch {}
                if Task.isCancelled { return }
                self?.connection = .lost
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    private func closeStream() {
        stream?.cancel(); stream = nil
        if connection == .connected { connection = .waiting }
    }

    private func update(_ d: Status) {
        let old = status
        status = d; connection = .connected
        if let k = hangupAt, d.hangupAt != k, conversation != nil { endConversation("Görüşme bitti") }
        hangupAt = d.hangupAt
        if d.autoOpen != old?.autoOpen { autoOpenUntil = d.autoOpen.map { .now + ($0.until - d.now) / 1000 } }
        if let g = conversation, g.isTest, d.call?.id != g.id { endConversation("Deneme bitti") }
        if d.call?.answer?.kind == .door, old?.call?.answer?.kind != .door { doorOpened() }
        if let c = d.call, c.answer == nil, c.id != old?.call?.id || c.count != old?.call?.count { startedRinging() }
        if d.call == nil || d.call?.answer != nil { bell?.stop() }
        CallManager.shared.watch(d)
    }

    private func startedRinging() {
        message = nil
        // Do not play a second sound when our own notification or the call screen already does.
        guard inForeground, tokens["alert"] == nil, let u = Bundle.main.url(forResource: "bell", withExtension: "wav") else { return }
        bell = try? AVAudioPlayer(contentsOf: u)
        bell?.play()
    }

    // MARK: Door

    /// Every request says which call it is for: a button of a finished test cannot open the real door.
    private var callId: [String: String] { (conversation?.id ?? call?.id).map { ["id": $0] } ?? [:] }

    func openDoor() async {
        guard door != .opening else { return }
        door = .opening
        do {
            let s = try await Server.send("door", callId)
            doorOpened(); show(s.text ?? "Kapı açıldı", good: true)
        } catch {
            door = .idle; show(error.localizedDescription, good: false)
        }
    }

    /// Starts or extends the wait for a visitor; 0 cancels it. The server opens the door for the next bell, once.
    func openOnBell(minutes: Int) async {
        do { try await Server.send("auto-open", ["minutes": "\(minutes)"]) } catch { show(error.localizedDescription, good: false) }
    }

    private func doorOpened() {
        guard door != .opened else { return }
        door = .opened
        Task { try? await Task.sleep(for: .seconds(6)); if door == .opened { door = .idle } }
    }

    func markHandling() async {
        do { try await Server.send("handling", callId) } catch { show(error.localizedDescription, good: false) }
    }

    // MARK: Conversation

    func answer() async {
        if CallManager.shared.active != nil, await CallManager.shared.answer() { return }
        _ = await openLine(fromCallScreen: false)
    }

    /// Opens the line and starts the audio. When coming from the call screen, iOS starts the audio engine through `didActivate`.
    func openLine(fromCallScreen: Bool) async -> Bool {
        guard conversation == nil else { return true }
        openStream()
        conversation = Conversation(type: call?.type ?? (fromCallScreen ? .security : nil), id: fromCallScreen ? CallManager.shared.active?.id : call?.id)
        message = nil; bell?.stop()
        audio.open()
        if !fromCallScreen {
            Task {   // gets ready in parallel while the line opens
                do { try await audio.startEngine(session: true) } catch { endConversation(nil); show("Ses açılamadı, tekrar dene", good: false) }
            }
        }
        startMeter()
        do {
            try await Server.send("answer", callId)
            conversation?.ready = true; conversation?.startedAt = .now
            return conversation != nil
        } catch {
            endConversation(nil); show(error.localizedDescription, good: false)
            return false
        }
    }

    func startEngine() { Task { try? await audio.startEngine() } }
    func stopEngine() { audio.stopEngine() }

    func hangUp() {
        if CallManager.shared.active != nil { CallManager.shared.hangUp() } else { endConversation(nil) }
    }

    private func endConversation(_ m: String?) {
        guard conversation != nil else { return }
        conversation = nil
        meter?.cancel(); meter = nil
        audio.close()
        wave = wave.map { _ in 0 }
        if CallManager.shared.active == nil { audio.releaseSession() }
        if let m { show(m, good: true) }
        if !inForeground { closeStream() }
    }

    /// `touchedAt`: when the finger went down, only to log the delay.
    func startTalking(handsFree: Bool = false, touchedAt: Date? = nil) {
        guard let g = conversation, g.ready, !g.talking else { return }
        if !AudioLine.fakeMic, !micAllowed, AVAudioApplication.shared.recordPermission != .granted {
            Task {
                if await AVAudioApplication.requestRecordPermission() { audio.rebuild(); show("Şimdi basılı tutup konuşabilirsin", good: true) }
                else { show("Mikrofon kapalı. Ayarlar, Diafon, Mikrofon'dan açabilirsin", good: false) }
            }
            return
        }
        if let k = status?.talker, k != Identity.name { return show("\(k) konuşuyor", good: false) }
        micAllowed = true; message = nil
        conversation?.talking = true
        if !handsFree { CallManager.shared.openMic() }
        audio.startTalking(touchedAt: touchedAt)
    }

    func stopTalking() {
        guard conversation?.talking == true else { return }
        conversation?.talking = false
        audio.stopTalking()
    }

    /// Sound bars and time limits: talking lasts at most 55 s (the board releases the key at 60 s), listening without a bell 25 s (the line closes by itself).
    private func startMeter() {
        meter?.cancel()
        meter = Task { [weak self] in
            var talkTicks = 0, silent = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(60))
                guard let self, let g = conversation else { return }
                wave.removeFirst()
                wave.append(min(1, sqrtf(g.talking ? audio.spokenLevel : audio.heardLevel * 2)))
                talkTicks = g.talking ? talkTicks + 1 : 0
                silent = g.talking || !g.ready ? 0 : silent + 1
                if talkTicks > 916 { stopTalking(); CallManager.shared.matchMute(); show("Süre doldu, yeniden bas", good: false) }
                if g.type == nil && call == nil && silent > 416 { endConversation("Hat kapandı") }
            }
        }
    }

    // MARK: Call screen

    func callArrived(_ id: String) {
        openStream()
        Task {   // if home cannot be reached the screen must not ring forever
            try? await Task.sleep(for: .seconds(60))
            if CallManager.shared.active?.id == id, !CallManager.shared.answered, connection != .connected { CallManager.shared.hangUp() }
        }
    }

    func callEnded() {
        endConversation("Görüşme bitti")
        if !inForeground && conversation == nil { closeStream() }
    }

    // MARK: Pairing

    func pair(name: String, code: String) async throws {
        var last: Error = Server.Failure.unreachable
        for attempt in 0..<8 {   // on the first request iOS asks for "local network" access; connections are refused until it is answered
            do {
                let s = try await Server.send("pair", ["name": name, "code": code, "type": "app"])
                guard let a = s.key else { throw Server.Failure(code: 0, text: "Olmadı, tekrar dene") }
                Identity.key = a; Identity.name = s.name ?? name
                paired = true; setupCode = nil
                start(); openStream()
                return
            } catch let h as Server.Failure where h.code == 0 { last = h; if attempt < 7 { try await Task.sleep(for: .seconds(1.2)) } }
        }
        throw last
    }

    func unpair() {
        stream?.cancel(); stream = nil
        endConversation(nil)
        Identity.key = nil
        paired = false; status = nil; connection = .waiting; tokens = [:]
    }

    func openLink(_ u: URL) {
        guard u.host() == "pair", let p = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems else { return }
        setupCode = p.first { $0.name == "code" }?.value
        if let name = p.first(where: { $0.name == "name" })?.value, Identity.name.isEmpty { Identity.name = name }
    }

    /// The tokens Apple gave to this phone. The server sends notifications to them.
    func registerToken(_ type: String, _ token: String) {
        tokens[type] = token.isEmpty ? nil : token
        guard paired else { return }
        Task {
            for delay in [0, 5, 30, 120] {
                try? await Task.sleep(for: .seconds(delay))
                if (try? await Server.send("tokens", [type: token, "environment": environment])) != nil { return }
            }
        }
    }

    private var environment: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }

    func show(_ m: String, good: Bool) {
        message = Message(text: m, good: good)
        messageTimer?.cancel()
        messageTimer = Task { try? await Task.sleep(for: .seconds(good ? 5 : 9)); if !Task.isCancelled { message = nil } }
    }

    #if DEBUG
    /// A fake scene for screenshots. Compiled only in debug builds.
    func showScene(_ name: String) {
        stream?.cancel(); stream = Task {}
        paired = name != "setup"; setupDone = name != "permissions"
        let s = Date.now.timeIntervalSince1970 * 1000, g = 86_400_000.0
        let ali = { (kind: Status.AnswerKind, t: Double) in Status.Answer(who: "Ali iPhone", kind: kind, ts: t) }
        var d = Status(call: nil, connected: true, powered: true, hangupAt: 0, talker: nil, history: [
            .init(ts: s - 5_400_000, type: .door, count: nil, answer: ali(.door, s)),
            .init(ts: s - 9_100_000, type: .security, count: 1, answer: ali(.answer, s)),
            .init(ts: s - 9_400_000, type: .bell, count: 2, answer: nil),
            .init(ts: s - g, type: .bell, count: 1, answer: .init(who: "Kiosk", kind: .door, ts: s)),
            .init(ts: s - g - 4e6, type: .security, count: 1, answer: .init(who: "Diafon", kind: .intercom, ts: s)),
            .init(ts: s - g * 3, type: .bell, count: 1, answer: .init(who: "Ece iPhone", kind: .handling, ts: s)),
        ], now: s)
        connection = .connected
        switch name {
        case "bell": d.call = .init(id: "A1B2C3D4", type: .bell, startedAt: s - 4000, count: 1, answer: nil)
        case "security": d.call = .init(id: "A1B2C3D4", type: .security, startedAt: s - 4000, count: 1, answer: nil)
        case "opened": d.call = .init(id: "A1B2C3D4", type: .bell, startedAt: s - 9000, count: 1, answer: ali(.door, s)); door = .opened
        case "conversation", "talking":
            d.call = .init(id: "A1B2C3D4", type: name == "conversation" ? .bell : .security, startedAt: s - 9000, count: 1, answer: ali(.answer, s))
            conversation = Conversation(type: d.call!.type, startedAt: .now - 14, ready: true, talking: name == "talking")
            for i in 0..<34 { let x = Double(i), y = abs(sin(x * 0.71) * cos(x * 0.23)); wave[i] = Float(0.12 + 0.75 * y) }
        case "waiting": d.autoOpen = .init(who: "Ali iPhone", until: s + 581_000); autoOpenUntil = .now + 581
        case "offline": d.connected = false
        default: break
        }
        status = d
    }
    #endif
}
