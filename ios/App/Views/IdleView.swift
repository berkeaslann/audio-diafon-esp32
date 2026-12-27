import SwiftUI

/// While nothing rings: status, open the door, listen outside.
struct IdleView: View {
    @Environment(AppModel.self) private var model
    @State private var showSettings = false
    @State private var showHistory = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                DoorDrawing(open: model.door == .opened)
                    .frame(maxHeight: 360)
                    .padding(.horizontal, 40)
                    .frame(maxHeight: .infinity)
                VStack(spacing: 6) {
                    Text(title).font(.largeTitle.bold()).contentTransition(.opacity)
                    if let until = model.autoOpenUntil, model.door == .idle {
                        Text(timerInterval: .now...max(.now, until), countsDown: true)
                            .font(.title2.weight(.semibold)).monospacedDigit().foregroundStyle(Color.door)
                            .frame(minHeight: 44)
                            .accessibilityLabel("Kalan süre")
                    } else if let o = model.status?.history.first {
                        Button { showHistory = true } label: {
                            HStack(spacing: 5) {
                                Text(subtitle(o))
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .font(.body).foregroundStyle(.secondary)
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Son olayları gösterir")
                    }
                }
                .multilineTextAlignment(.center)
                .animation(.smooth, value: title)
                .animation(.smooth, value: model.autoOpenUntil)
                MessageRow().padding(.vertical, 10)
                VStack(spacing: 12) {
                    HoldButton(title: model.door == .opening ? "Açılıyor" : model.door == .opened ? "Kapı açıldı" : "Basılı tut, kapıyı aç",
                               icon: model.door == .opened ? "lock.open.fill" : "lock.fill") { Task { await model.openDoor() } }
                        .disabled(!model.lineReady)
                        .allowsHitTesting(model.door == .idle)
                    Group {
                        if model.autoOpenUntil != nil {
                            HStack(spacing: 12) {
                                SecondaryButton(title: "+10 dk", icon: "timer") { Task { await model.openOnBell(minutes: 10) } }
                                SecondaryButton(title: "İptal", icon: "xmark") { Task { await model.openOnBell(minutes: 0) } }
                            }
                        } else {
                            SecondaryButton(title: "Zil çalınca aç", icon: "bell.badge") { Task { await model.openOnBell(minutes: 10) } }
                        }
                        SecondaryButton(title: "Dışarıyı dinle", icon: "ear") { Task { await model.answer() } }
                    }
                    .disabled(!model.lineReady)
                    .opacity(model.lineReady ? 1 : 0.45)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .background(Color.canvas.ignoresSafeArea())
            .toolbar {
                if #available(iOS 26.0, *) { ToolbarItem(placement: .topBarLeading) { StatusBadge() }.sharedBackgroundVisibility(.hidden) }
                else { ToolbarItem(placement: .topBarLeading) { StatusBadge() } }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Son olaylar", systemImage: "clock") { showHistory = true }
                    Button("Ayarlar", systemImage: "gearshape") { showSettings = true }
                }
            }
            .sheet(isPresented: $showHistory) { HistoryView() }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    private var title: String {
        if model.door == .opened { return "Kapı açıldı" }
        if let c = model.call?.answer {
            switch c.kind {
            case .door: return "Kapı açıldı"
            case .handling: return c.who == Identity.name ? "Sen bakıyorsun" : "\(c.who) bakıyor"
            case .answer: return "\(c.who) görüşüyor"
            case .intercom: return "Evden görüşülüyor"
            }
        }
        switch model.connection {
        case .waiting: return "Bağlanıyor"
        case .lost: return "Eve ulaşamıyorum"
        case .connected: return !model.lineReady ? "Diafon kapalı" : model.autoOpenUntil != nil ? "Zil çalınca açılacak" : "Kapı sakin"
        }
    }

    /// Who opened the door if it was just opened, otherwise the last event.
    private func subtitle(_ o: Status.Event) -> String {
        if let c = model.call?.answer, c.kind == .door { return c.auto == true ? "Zil çalınca açıldı" : "\(c.who) açtı" }
        return "\(o.title), \(o.date.relative)"
    }
}

struct StatusBadge: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(model.lineReady ? Color.door : model.connection == .waiting ? .secondary : Color.live).frame(width: 9, height: 9)
            Text(model.statusText).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
