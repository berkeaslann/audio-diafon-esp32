import AVFoundation
import SwiftUI

/// First launch: introduce the phone to the home.
struct PairingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var name = Identity.name.isEmpty ? UIDevice.current.name : Identity.name
    @State private var code = ""
    @State private var busy = false
    @State private var failure: String?
    @FocusState private var codeFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DoorDrawing().frame(height: 230).padding(.top, 24)
                Text("Diafon").font(.largeTitle.bold()).padding(.top, 20)
                Text("Kapıyı ve güvenliği telefonundan yanıtla.").foregroundStyle(.secondary).padding(.top, 4)
                VStack(spacing: 12) {
                    TextField("Bu telefonun adı", text: $name)
                        .textContentType(.name).submitLabel(.next)
                        .fieldStyle()
                    TextField("6 haneli kod", text: $code)
                        .keyboardType(.numberPad).textContentType(.oneTimeCode).monospacedDigit()
                        .focused($codeFocused)
                        .fieldStyle()
                        .onChange(of: code) { _, y in code = String(y.filter(\.isNumber).prefix(6)) }
                    if let failure { Text(failure).font(.subheadline).foregroundStyle(Color.live).multilineTextAlignment(.center) }
                    Button { Task { await pair() } } label: {
                        Group { if busy { ProgressView().tint(.white) } else { Text("Eşleştir") } }
                            .font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 58)
                            .background(Color.door, in: .capsule)
                    }
                    .buttonStyle(PressStyle())
                    .disabled(code.count != 6 || name.count < 2 || busy)
                    .opacity(code.count == 6 && name.count >= 2 ? 1 : 0.45)
                    Button("Kodu Safari'den al") { openURL(URL(string: Server.baseURL.absoluteString + "/diafon/#app")!) }
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .padding(.top, 28)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.canvas.ignoresSafeArea())
        .onChange(of: model.setupCode, initial: true) { _, k in
            guard let k, k.count == 6 else { return }
            code = k; if !Identity.name.isEmpty { name = Identity.name }
            Task { await pair() }
        }
    }

    private func pair() async {
        guard !busy else { return }
        busy = true; failure = nil; codeFocused = false
        do { try await model.pair(name: name.trimmingCharacters(in: .whitespaces), code: code) } catch { failure = error.localizedDescription }
        busy = false
    }
}

private extension View {
    func fieldStyle() -> some View {
        font(.title3).padding(.horizontal, 20).frame(minHeight: 58).background(Color.surface, in: .rect(cornerRadius: 18, style: .continuous))
    }
}

/// Once after pairing: two permissions, with the reasons.
struct PermissionsView: View {
    @Environment(AppModel.self) private var model
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DoorDrawing(ringing: true).frame(maxHeight: 300).frame(maxWidth: .infinity, maxHeight: .infinity)
            Text("İki izin gerekiyor").font(.largeTitle.bold())
            VStack(alignment: .leading, spacing: 20) {
                row("bell.badge.fill", "Bildirimler", "Zil çalınca telefonun haber versin.")
                row("mic.fill", "Mikrofon", "Yalnız sen düğmeyi basılı tutarken sesin gider.")
            }
            .padding(.vertical, 24)
            Button {
                busy = true
                Task {
                    _ = await Notifications.shared.requestPermission()
                    _ = await AVAudioApplication.requestRecordPermission()
                    model.setupDone = true
                }
            } label: {
                Text("Devam").font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 62).background(Color.door, in: .capsule)
            }
            .buttonStyle(PressStyle())
            .disabled(busy)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(Color.canvas.ignoresSafeArea())
    }

    private func row(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon).font(.title2).foregroundStyle(Color.door).frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
