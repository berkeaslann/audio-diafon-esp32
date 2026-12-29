import AVFoundation
import os

/// Two-way audio with the intercom. Listening: 16 kHz mono streamed from the server. Talking: the microphone in 60 ms pieces.
/// The line is one-way: the other side is muted while you talk.
final class AudioLine: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let rate = 16_000.0

    var onTalkError: (@MainActor (String) -> Void)?

    private let engine = AVAudioEngine()
    private let ring = RingBuffer()
    private let mic = Microphone()
    private var source: AVAudioSourceNode?
    private var micAttached = false
    private var voiceProcessing = false
    private var stream: URLSession?
    private var isOpen = false
    private var sending: Task<Void, Never>?
    private var observer: NSObjectProtocol?
    private let queue = DispatchQueue(label: "diafon.audio", qos: .userInitiated)   // starting the engine must not block the screen

    #if DEBUG
    /// The simulator has no microphone: playback only, and a generated 440 Hz tone while talking.
    static let fakeMic = ProcessInfo.processInfo.environment["DIAFON_FAKE_MIC"] != nil
    #else
    static let fakeMic = false
    #endif

    var heardLevel: Float { ring.takePeak() }
    var spokenLevel: Float { mic.takePeak() }

    // MARK: Session

    /// Like a real call: iOS then uses its call volume, not the one of music and videos. It needs a chat mode and voice processing together
    /// (a chat mode alone only plays more quietly), and voice processing needs the microphone.
    private static var asCall: Bool { !fakeMic && AVAudioApplication.shared.recordPermission == .granted }

    static func prepareSession() throws { try prepareSession(asCall: asCall) }

    private static func prepareSession(asCall: Bool) throws {
        let o = AVAudioSession.sharedInstance()
        if fakeMic { return try o.setCategory(.playback) }
        try o.setCategory(.playAndRecord, mode: asCall ? .videoChat : .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try o.setPreferredIOBufferDuration(0.02)
    }

    /// Opens the network stream. When answered from the call screen, `startEngine` starts the engine at the moment iOS gives.
    func open() {
        guard !isOpen else { return }
        isOpen = true
        ring.reset()
        connect()
    }

    /// `session`: without the call screen we also activate the audio session ourselves.
    func startEngine(session: Bool = false) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                do {
                    if session { try Self.prepareSession(); try AVAudioSession.sharedInstance().setActive(true) }
                    if isOpen { try setUp() }
                    c.resume()
                } catch { c.resume(throwing: error) }
            }
        }
    }

    private func setUp() throws {
        guard !engine.isRunning else { return }
        observer = observer ?? NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            // Headphones were plugged in or out: the engine has stopped and the microphone format may have changed, rebuild.
            // Voice processing also reports a change while it starts (so listen before starting); an engine that still runs is left alone.
            self?.rebuild(onlyIfStopped: true)
        }
        do { try start(asCall: Self.asCall) } catch {
            guard Self.asCall else { throw error }
            detachMic(); engine.stop()
            try start(asCall: false)   // the media volume is better than no sound
        }
    }

    private func start(asCall: Bool) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1)!
        if !Self.fakeMic, AVAudioSession.sharedInstance().mode != (asCall ? .videoChat : .default) { try Self.prepareSession(asCall: asCall) }
        if asCall != voiceProcessing {   // before anything is connected: it replaces the engine's input and output
            try engine.inputNode.setVoiceProcessingEnabled(asCall)
            voiceProcessing = asCall
            engine.connect(engine.mainMixerNode, to: engine.outputNode, format: asCall ? format : nil)
        }
        if source == nil {
            let k = AVAudioSourceNode(format: format) { [ring] _, _, count, list in
                let l = UnsafeMutableAudioBufferListPointer(list)
                if let p = l.first?.mData?.assumingMemoryBound(to: Float.self) { ring.read(p, Int(count)) }
                return noErr
            }
            engine.attach(k)
            engine.connect(k, to: engine.mainMixerNode, format: format)
            source = k
        }
        if Self.fakeMic || AVAudioApplication.shared.recordPermission == .granted { attachMic() }
        engine.prepare()
        try engine.start()
    }

    func rebuild(onlyIfStopped: Bool = false) {
        queue.async { [weak self] in
            guard let self, self.isOpen, !(onlyIfStopped && self.engine.isRunning) else { return }
            self.detachMic(); self.engine.stop(); try? self.setUp()
        }
    }

    func stopEngine() {
        queue.async { [self] in detachMic(); engine.stop() }
    }

    func releaseSession() {
        queue.async { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        stopTalking()
        stream?.invalidateAndCancel(); stream = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        stopEngine()
    }

    // MARK: Listening

    private func connect() {
        let a = URLSessionConfiguration.ephemeral
        a.timeoutIntervalForRequest = 8
        let o = URLSession(configuration: a, delegate: self, delegateQueue: nil)
        stream = o
        o.dataTask(with: Server.request("audio")).resume()
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse) async -> URLSession.ResponseDisposition {
        (response as? HTTPURLResponse)?.statusCode == 200 ? .allow : .cancel
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { ring.write(data) }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        s.finishTasksAndInvalidate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self, self.isOpen, self.stream === s else { return }
            self.connect()
        }
    }

    // MARK: Talking

    private func attachMic() {
        guard !micAttached else { return }
        if Self.fakeMic { micAttached = true; startFake(); return }
        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [mic] buffer, _ in mic.take(buffer) }
        micAttached = true
    }

    private func detachMic() {
        guard micAttached else { return }
        micAttached = false
        if !Self.fakeMic { engine.inputNode.removeTap(onBus: 0) }
    }

    private func startFake(_ n: Int = 0) {
        guard micAttached else { return }
        let p = (0..<2400).map { sinf(2 * .pi * 440 * Float(n + $0) / 48_000) * 0.05 }
        mic.take(p, 2400, 48_000)
        queue.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.startFake((n + 2400) % 48_000) }
    }

    func startTalking(touchedAt: Date? = nil) {
        guard isOpen, sending == nil else { return }
        let touched = touchedAt ?? .now, late = Date.now.timeIntervalSince(touched)
        ring.mute(true)
        mic.start()
        sending = Task.detached(priority: .userInitiated) { [mic, ring, weak self] in
            var failure: String?
            while true {
                let done = Task.isCancelled || !mic.isOn
                let chunk = mic.chunk(atLeast: done ? 0 : 960)
                if chunk == nil && !done { try? await Task.sleep(for: .milliseconds(12)); continue }
                do { try await Self.shielded { try await Server.sendAudio(chunk ?? Data(), last: done, delays: done ? (late, mic.firstSound?.timeIntervalSince(touched)) : nil) } } catch {
                    if !(error is CancellationError) { failure = error.localizedDescription }
                    break
                }
                if done { break }
            }
            mic.stop(); ring.mute(false)
            await self?.sendingDone(failure)
        }
    }

    func stopTalking() { mic.stop() }

    /// The last piece ("release the key") must go out even if the task is cancelled.
    private static func shielded(_ work: @escaping @Sendable () async throws -> Void) async throws {
        try await Task.detached { try await work() }.value
    }

    @MainActor private func sendingDone(_ failure: String?) {
        sending = nil
        if let failure { onTalkError?(failure) }
    }
}

/// Ring buffer for incoming audio. The board's clock differs slightly from the phone's: the reading speed follows the fill level in tiny steps.
final class RingBuffer: @unchecked Sendable {
    private static let size = 16_000 * 8
    private let data = UnsafeMutablePointer<Float>.allocate(capacity: size)
    private struct Position { var written = 0, readPosition = 0.0, flowing = false, muted = false, peak: Float = 0, leftover: UInt8? }
    private let lock = OSAllocatedUnfairLock(initialState: Position())

    init() { data.initialize(repeating: 0, count: Self.size) }
    deinit { data.deallocate() }

    func reset() { lock.withLock { $0 = Position() } }
    func mute(_ s: Bool) { lock.withLock { $0.muted = s } }
    func takePeak() -> Float { lock.withLock { let t = $0.peak; $0.peak *= 0.6; return $0.muted ? 0 : t } }

    func write(_ d: Data) {
        lock.withLock { y in
            var low: UInt8? = y.leftover
            for b in d {
                guard let a = low else { low = b; continue }
                let x = Float(Int16(bitPattern: UInt16(a) | UInt16(b) << 8)) / 32768
                data[y.written % Self.size] = x; y.written += 1
                y.peak = max(y.peak, abs(x)); low = nil
            }
            y.leftover = low
        }
    }

    func read(_ output: UnsafeMutablePointer<Float>, _ count: Int) {
        lock.withLockUnchecked { y in
            var i = 0
            let pending = Double(y.written) - y.readPosition
            if !y.flowing && pending >= 16_000 * 0.15 { y.flowing = true }
            if pending > 16_000 * 0.7 { y.readPosition = Double(y.written) - 16_000 * 0.2 }   // too much delay built up: catch up
            if y.flowing {
                let step = 1 + max(-0.01, min(0.03, (pending / 16_000 - 0.2) * 0.15))
                while i < count {
                    let k = Int(y.readPosition)
                    guard k + 1 < y.written else { y.flowing = false; break }
                    let f = Float(y.readPosition - Double(k)), a = data[k % Self.size], b = data[(k + 1) % Self.size]
                    output[i] = y.muted ? 0 : tanhf((a + (b - a) * f) * 3)
                    y.readPosition += step; i += 1
                }
            }
            while i < count { output[i] = 0; i += 1 }
        }
    }
}

/// Brings the microphone down to 16 kHz mono and evens out the speech level.
final class Microphone: @unchecked Sendable {
    private struct State { var isOn = false, firstSound: Date?, outgoing = [Int16](), peak: Float = 0, gain: Float = 3, sum: Float = 0, count = 0, position = 0.0 }
    private let lock = OSAllocatedUnfairLock(initialState: State())

    var isOn: Bool { lock.withLock { $0.isOn } }
    var firstSound: Date? { lock.withLock { $0.firstSound } }   // nil: iOS gave only silence
    func start() { lock.withLock { $0 = State(isOn: true, gain: $0.gain) } }
    func stop() { lock.withLock { $0.isOn = false } }
    func takePeak() -> Float { lock.withLock { let t = $0.peak; $0.peak *= 0.6; return t } }

    func chunk(atLeast: Int) -> Data? {
        lock.withLock { h in
            guard h.outgoing.count >= max(atLeast, 1) else { return nil }
            defer { h.outgoing.removeAll(keepingCapacity: true) }
            return h.outgoing.withUnsafeBufferPointer { Data(buffer: $0) }
        }
    }

    func take(_ t: AVAudioPCMBuffer) {
        guard let p = t.floatChannelData?[0] else { return }
        take(p, Int(t.frameLength), t.format.sampleRate)
    }

    func take(_ p: UnsafePointer<Float>, _ n: Int, _ rate: Double) {
        guard n > 0 else { return }
        var squares: Float = 0
        for i in 0..<n { squares += p[i] * p[i] }
        let rms = sqrtf(squares / Float(n))
        lock.withLockUnchecked { h in
            guard h.isOn else { return }
            if h.firstSound == nil, rms > 0 { h.firstSound = .now }
            if rms > 0.004 {   // do not raise the gain in silence, it would lift the hiss
                let target = max(1, min(12, 0.11 / rms))
                h.gain += (target - h.gain) * (target < h.gain ? 0.5 : 0.08)
            }
            let step = AudioLine.rate / rate
            for i in 0..<n {
                h.sum += p[i]; h.count += 1; h.position += step
                guard h.position >= 1 else { continue }
                h.position -= 1
                let x = tanhf(h.sum / Float(h.count) * h.gain)
                h.sum = 0; h.count = 0
                h.peak = max(h.peak, abs(x))
                h.outgoing.append(Int16(x * 32_000))
            }
            if h.outgoing.count > 32_000 { h.outgoing.removeFirst(h.outgoing.count - 32_000) }
        }
    }
}
