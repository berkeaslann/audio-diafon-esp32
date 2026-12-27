import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var permission: UNAuthorizationStatus?
    @State private var devices: [String] = []
    @State private var code: String?
    @State private var testNote: String?
    @State private var confirmUnpair = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Label("Bildirimler", systemImage: "bell.badge")
                        Spacer()
                        if permission == .authorized { Text("Açık").foregroundStyle(.secondary) }
                        else { Button("Aç") { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) } } }
                    }
                } footer: { Text("Zil çalınca kilit ekranında düğmeli kart çıkar. Güvenlik arayınca telefon arama gibi çalar.") }

                Section {
                    Button { Task { await test("bell") } } label: { Label("Zili dene", systemImage: "bell") }
                    Button { Task { await test("security") } } label: { Label("Güvenlik aramasını dene", systemImage: "phone") }
                } footer: { Text(testNote ?? "Yalnız bu telefonda çalar, kapı açılmaz. Aramada konuşunca kendi sesini duyarsın.") }

                Section("Eşleşmiş cihazlar") {
                    ForEach(devices, id: \.self) { c in
                        HStack {
                            Label(c, systemImage: c.icon)
                            if c == Identity.name { Spacer(); Text("Bu telefon").foregroundStyle(.secondary) }
                        }
                    }
                    Button { Task { await fetchCode() } } label: { Label("Cihaz ekle", systemImage: "plus") }
                }

                Section {
                    Button("Bu telefonu ayır", role: .destructive) { confirmUnpair = true }
                } footer: { Text("Diafon \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")") }
            }
            .foregroundStyle(.primary)
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat", systemImage: "xmark") { dismiss() } } }
            .task {
                permission = await Notifications.permission()
                #if DEBUG
                if ProcessInfo.processInfo.environment["DIAFON_SCENE"] != nil { devices = ["Ali iPhone", "Ali PC", "Kiosk"]; return }
                #endif
                devices = (try? await Server.send("me", nil))?.devices ?? []
            }
            .sheet(item: $code) { CodeView(code: $0) }
            .confirmationDialog("Bu telefon kapıyı açamaz ve haber almaz. Geri dönmek için yeniden eşleştirmen gerekir.", isPresented: $confirmUnpair, titleVisibility: .visible) {
                Button("Ayır", role: .destructive) { Task { _ = try? await Server.send("unpair"); model.unpair() } }
            }
        }
    }

    private func test(_ type: String) async {
        do {
            model.show(try await Server.send("test", ["type": type]).text ?? "Gönderildi", good: true)
            dismiss()
        } catch { testNote = error.localizedDescription }
    }

    private func fetchCode() async {
        do { code = try await Server.send("code").code } catch { testNote = error.localizedDescription }
    }
}

extension String: @retroactive Identifiable {
    public var id: String { self }
    fileprivate var icon: String { contains("PC") ? "desktopcomputer" : contains("Kiosk") ? "ipad.landscape" : contains("iPad") ? "ipad" : "iphone" }
}

private struct CodeView: View {
    let code: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Text("Yeni cihazda bu kodu yaz").font(.title2.bold())
            Text(code.prefix(3) + " " + code.suffix(3))
                .font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
                .minimumScaleFactor(0.6).lineLimit(1)
                .accessibilityLabel(code.map(String.init).joined(separator: " "))
            Text("10 dakika geçerli, bir kez kullanılır.").foregroundStyle(.secondary)
            SecondaryButton(title: "Tamam", icon: "checkmark") { dismiss() }.padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .presentationDetents([.height(320)])
    }
}
