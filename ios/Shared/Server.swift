import Foundation
import Security

/// Values from Config/Local.xcconfig, passed through Info.plist.
enum Config {
    static let host = value("DiafonHost"), bundleId = value("DiafonBundleId")
    private static func value(_ name: String) -> String { Bundle.main.object(forInfoDictionaryKey: name) as? String ?? "" }
}

/// The intercom server at home. Must only be reachable from the home network or a VPN such as Tailscale.
enum Server {
    static let baseURL: URL = {
        #if DEBUG
        if let a = ProcessInfo.processInfo.environment["DIAFON_URL"], let u = URL(string: a) { return u }
        #endif
        return URL(string: "https://\(Config.host)")!
    }()

    struct Failure: LocalizedError, CustomLocalizedStringResourceConvertible {
        let code: Int
        let text: String
        var errorDescription: String? { text }
        var localizedStringResource: LocalizedStringResource { "\(text)" }   // spoken by Siri
        static let unreachable = Failure(code: 0, text: "Eve ulaşamadım. Ev Wi-Fi'sinde ya da Tailscale'de misin?")
    }

    struct Reply: Decodable {
        var ok: Bool
        var text: String?
        var name: String?
        var key: String?
        var code: String?
        var devices: [String]?
        var ended: Bool?
    }

    private static let session: URLSession = {
        let a = URLSessionConfiguration.ephemeral
        a.timeoutIntervalForRequest = 15
        a.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: a)
    }()

    static func request(_ path: String, _ method: String = "GET", query: [URLQueryItem] = []) -> URLRequest {
        var r = URLRequest(url: baseURL.appending(path: "api/diafon/\(path)").appending(queryItems: query))
        r.httpMethod = method
        if let a = Identity.key { r.setValue(a, forHTTPHeaderField: "X-Diafon-Device") }
        return r
    }

    @discardableResult
    static func send(_ path: String, _ body: [String: String]? = [:]) async throws -> Reply {
        var r = request(path, body == nil ? "GET" : "POST")
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONEncoder().encode(body)
        }
        return try await decode(r)
    }

    /// A piece of audio: 16 kHz, mono, 16 bit. `delays`: seconds from the finger to the app and to the first sound of the microphone, for the server log.
    static func sendAudio(_ chunk: Data, last: Bool, delays: (button: Double, sound: Double?)? = nil) async throws {
        var q = last ? [URLQueryItem(name: "last", value: "1")] : []
        if let d = delays { q += [URLQueryItem(name: "button", value: "\(Int(d.button * 1000))"), URLQueryItem(name: "sound", value: "\(d.sound.map { Int($0 * 1000) } ?? -1)")] }
        var r = request("talk", "POST", query: q)
        r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        r.httpBody = chunk
        _ = try await decode(r)
    }

    private static func decode(_ r: URLRequest) async throws -> Reply {
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: r) } catch let e as URLError where e.code == .cancelled { throw CancellationError() } catch { throw Failure.unreachable }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let s = try? JSONDecoder().decode(Reply.self, from: data)
        guard (200..<300).contains(code), let s, s.ok else {
            throw Failure(code: code, text: s?.text ?? (code == 403 ? Failure.unreachable.text : "Olmadı, tekrar dene"))
        }
        return s
    }

    /// Live state stream. The server sends a heartbeat every 15 s; 40 s of silence counts as lost.
    static func stream() -> AsyncThrowingStream<Status, Error> {
        AsyncThrowingStream { output in
            let task = Task {
                do {
                    var r = request("stream")
                    r.timeoutInterval = 40
                    let (bytes, response) = try await session.bytes(for: r)
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard code == 200 else { throw Failure(code: code, text: "") }
                    for try await line in bytes.lines where line.hasPrefix("data: ") {
                        if let d = try? JSONDecoder().decode(Status.self, from: Data(line.dropFirst(6).utf8)) { output.yield(d) }
                    }
                    output.finish()
                } catch { output.finish(throwing: error) }
            }
            output.onTermination = { _ in task.cancel() }
        }
    }
}

struct Status: Decodable, Equatable {
    enum CallType: String, Codable, Hashable { case bell, security, door }
    enum AnswerKind: String, Codable, Hashable { case handling, answer, intercom, door }
    struct Answer: Decodable, Equatable { var who: String; var kind: AnswerKind; var ts: Double; var auto: Bool? }   // auto: opened by itself when the bell rang
    struct AutoOpen: Decodable, Equatable { var who: String; var until: Double }
    struct Call: Decodable, Equatable { var id: String; var type: CallType; var startedAt: Double; var count: Int; var answer: Answer? }
    struct Event: Decodable, Equatable, Identifiable {
        var ts: Double; var type: CallType; var count: Int?; var answer: Answer?
        var id: Double { ts }
        var date: Date { Date(timeIntervalSince1970: ts / 1000) }
    }
    var call: Call?
    var connected: Bool
    var powered: Bool
    var hangupAt: Double
    var talker: String?
    var autoOpen: AutoOpen?
    var history: [Event]
    var now: Double
}

/// The pairing key lives in the Keychain and does not move to another phone with a backup.
enum Identity {
    private static let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecAttrService: Config.bundleId, kSecAttrAccount: "device",
    ]

    static var key: String? {
        get {
            var s = query, c: CFTypeRef?
            s[kSecReturnData] = true
            guard SecItemCopyMatching(s as CFDictionary, &c) == errSecSuccess, let d = c as? Data else { return nil }
            return String(data: d, encoding: .utf8)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let newValue else { return }
            var s = query
            s[kSecValueData] = Data(newValue.utf8)
            s[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly   // readable when a call comes in while the phone is locked
            SecItemAdd(s as CFDictionary, nil)
        }
    }

    static var name: String {
        get { UserDefaults.standard.string(forKey: "name") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "name") }
    }
}
