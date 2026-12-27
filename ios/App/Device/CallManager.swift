import AVFoundation
import CallKit
import PushKit
import UIKit

/// A security call rings like a real phone call. The "mute" button of the call screen works as push-to-talk:
/// when it opens you are muted and hear the other side; unmute to talk.
/// iOS gives the app pure silence while a call is muted (measured on a real phone), so the call is only muted while the app is not in front:
/// in the app our own button decides when the microphone is sent.
@MainActor
final class CallManager: NSObject {
    static let shared = CallManager()
    unowned var model: AppModel!

    private(set) var active: (uuid: UUID, id: String)?
    private(set) var answered = false
    private var lineOpen = false
    private var muted = false                   // the state we asked for last, or the one iOS told us
    private let provider: CXProvider
    private let controller = CXCallController()
    private var registry: PKPushRegistry?
    private var recentlyEnded: [String] = []

    override init() {
        let a = CXProviderConfiguration()
        a.supportsVideo = false
        a.maximumCallGroups = 1
        a.maximumCallsPerCallGroup = 1
        a.supportedHandleTypes = [.generic]
        a.includesCallsInRecents = false
        a.iconTemplateImageData = UIImage(named: "CallIcon")?.pngData()
        provider = CXProvider(configuration: a)
        super.init()
        provider.setDelegate(self, queue: .main)
    }

    func register() {
        guard registry == nil, !AudioLine.fakeMic else { return }   // the simulator has no call screen and ends an answered call at once
        let k = PKPushRegistry(queue: .main)
        k.delegate = self
        k.desiredPushTypes = [.voIP]
        registry = k
    }

    // MARK: From the app to the call screen

    func answer() async -> Bool {
        guard let a = active, !answered else { return false }
        return (try? await controller.request(CXTransaction(action: CXAnswerCallAction(call: a.uuid)))) != nil
    }

    func hangUp() {
        guard let a = active else { return }
        controller.request(CXTransaction(action: CXEndCallAction(call: a.uuid))) { _ in }
    }

    /// Muted on the call screen, open in the app. Called when the line opens and when the app comes to the front or leaves it.
    func matchMute() { setMuted(!model.isActive) }

    /// iOS may mute the call by itself: open it again at the next press of the button in the app.
    func openMic() { setMuted(false) }

    private func setMuted(_ m: Bool) {
        guard let a = active, lineOpen, muted != m else { return }
        muted = m
        controller.request(CXTransaction(action: CXSetMutedCallAction(call: a.uuid, muted: m))) { failure in
            if failure != nil { Task { @MainActor in CallManager.shared.muted = !m } }
        }
    }

    /// The state on the server changed: fall silent here if the call is over or somebody else answered.
    func watch(_ d: Status) {
        guard let a = active else { return }
        if d.call?.id != a.id { ended(answered ? .remoteEnded : .unanswered) }
        else if !answered, d.call?.answer != nil { ended(.answeredElsewhere) }
    }

    private func ended(_ reason: CXCallEndedReason) {
        guard let a = active else { return }
        provider.reportCall(with: a.uuid, endedAt: nil, reason: reason)
        reset()
    }

    private func reset() {
        if let a = active { recentlyEnded = [a.id] + recentlyEnded.prefix(4) }
        active = nil; answered = false; lineOpen = false; muted = false
        model.callEnded()
    }

    private func incoming(_ id: String) {
        let g = CXCallUpdate()
        g.localizedCallerName = "Site güvenliği"
        g.remoteHandle = CXHandle(type: .generic, value: "Diafon")
        g.supportsHolding = false; g.supportsGrouping = false; g.supportsUngrouping = false; g.supportsDTMF = false
        let uuid = UUID()
        // iOS rule: every push of this kind must show a call. For a repeat or a finished call, show it and close it right away.
        let invalid = active != nil || recentlyEnded.contains(id)
        if !invalid { active = (uuid, id); answered = false }
        provider.reportNewIncomingCall(with: uuid, update: g) { [self] failure in
            MainActor.assumeIsolated {
                if invalid { provider.reportCall(with: uuid, endedAt: nil, reason: .remoteEnded) }
                else if failure != nil { active = nil }   // Do Not Disturb may be on
                else { model.callArrived(id) }
            }
        }
    }
}

extension CallManager: PKPushRegistryDelegate {
    nonisolated func pushRegistry(_ r: PKPushRegistry, didUpdate k: PKPushCredentials, for t: PKPushType) {
        let j = k.token.hex
        MainActor.assumeIsolated { model.registerToken("voip", j) }
    }

    nonisolated func pushRegistry(_ r: PKPushRegistry, didInvalidatePushTokenFor t: PKPushType) {
        MainActor.assumeIsolated { model.registerToken("voip", "") }
    }

    nonisolated func pushRegistry(_ r: PKPushRegistry, didReceiveIncomingPushWith p: PKPushPayload, for t: PKPushType, completion: @escaping () -> Void) {
        let id = p.dictionaryPayload["id"] as? String ?? UUID().uuidString
        MainActor.assumeIsolated { incoming(id) }
        completion()
    }
}

extension CallManager: CXProviderDelegate {
    nonisolated func providerDidReset(_ p: CXProvider) { MainActor.assumeIsolated { reset() } }

    nonisolated func provider(_ p: CXProvider, perform a: CXAnswerCallAction) {
        MainActor.assumeIsolated {
            guard active?.uuid == a.callUUID else { return a.fail() }
            answered = true
            try? AudioLine.prepareSession()
            Task {
                guard await model.openLine(fromCallScreen: true) else {
                    a.fail(); ended(.failed); return
                }
                a.fulfill()
                lineOpen = true; matchMute()
            }
        }
    }

    nonisolated func provider(_ p: CXProvider, perform a: CXEndCallAction) {
        MainActor.assumeIsolated { reset() }
        a.fulfill()
    }

    nonisolated func provider(_ p: CXProvider, perform a: CXSetMutedCallAction) {
        MainActor.assumeIsolated {
            muted = a.isMuted
            if a.isMuted { model.stopTalking() } else if !model.isActive { model.startTalking(handsFree: true) }
        }
        a.fulfill()
    }

    nonisolated func provider(_ p: CXProvider, didActivate s: AVAudioSession) { MainActor.assumeIsolated { model.startEngine() } }
    nonisolated func provider(_ p: CXProvider, didDeactivate s: AVAudioSession) { MainActor.assumeIsolated { model.stopEngine() } }
}

extension Data {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}
