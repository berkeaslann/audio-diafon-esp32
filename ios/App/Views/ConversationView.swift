import SwiftUI

/// While the line is open: you hear the other side and talk while holding the big button.
struct ConversationView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let g = model.conversation {
            let other = model.status?.talker.flatMap { $0 == Identity.name ? nil : $0 }
            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    Text(g.type == .security ? "Güvenlik" : "Sokak kapısı").font(.largeTitle.bold())
                    Group {
                        if g.ready { Text(g.startedAt, style: .timer).monospacedDigit() } else { Text("Hat açılıyor") }
                    }
                    .font(.title3).foregroundStyle(.secondary)
                }
                .padding(.top, 28)
                LiveWave(color: g.talking ? .live : .glow)
                    .frame(height: 96)
                    .frame(maxHeight: .infinity)
                    .opacity(g.ready ? 1 : 0.35)
                TalkButton(talking: g.talking, enabled: g.ready && other == nil)
                Text(g.talking ? "Bitince bırak" : other.map { "\($0) konuşuyor" } ?? "Basılı tut, konuş")
                    .font(.headline)
                    .contentTransition(.opacity)
                    .padding(.top, 16)
                MessageRow().padding(.vertical, 14)
                HStack(spacing: 12) {
                    if g.type != .security {
                        SecondaryButton(title: model.door == .opening ? "Açılıyor" : model.door == .opened ? "Açıldı" : "Kapıyı aç",
                                 icon: model.door == .opened ? "lock.open.fill" : "lock.fill") { Task { await model.openDoor() } }
                            .disabled(model.door != .idle)
                    } else if !g.isTest {   // the guard is asking about a visitor: let the next bell open the door
                        SecondaryButton(title: model.autoOpenUntil == nil ? "Zil çalınca aç" : "Zilde açılacak",
                                 icon: model.autoOpenUntil == nil ? "bell.badge" : "checkmark") { Task { await model.openOnBell(minutes: 10) } }
                            .allowsHitTesting(model.autoOpenUntil == nil)
                    }
                    SecondaryButton(title: "Kapat", icon: "phone.down.fill") { model.hangUp() }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .background((g.type == .security ? Color.navy : .night).ignoresSafeArea())
            .environment(\.colorScheme, .dark)
            .preferredColorScheme(.dark)
        }
    }
}

/// Hold to talk. The level changes 16 times a second: only the small views below follow it, so the button itself stays quick to react.
/// No haptic feedback: iOS plays none while the microphone is open.
private struct TalkButton: View {
    let talking: Bool
    let enabled: Bool
    @Environment(AppModel.self) private var model
    @State private var pressed = false

    var body: some View {
        Image(systemName: "mic.fill")
            .font(.system(size: 52, weight: .medium))
            .foregroundStyle(talking ? .white : .night)
            .frame(width: 148, height: 148)
            .background(talking ? Color.live : .white, in: .circle)
            .background { Halo(talking: talking) }
            .scaleEffect(pressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.18), value: pressed)
            .overlay {
                TouchArea { touchedAt in
                    pressed = touchedAt != nil
                    if let touchedAt { model.startTalking(touchedAt: touchedAt) } else { model.stopTalking() }
                }
                .clipShape(.circle)
            }
            .allowsHitTesting(enabled)
            .opacity(enabled ? 1 : 0.4)
            .accessibilityElement()
            .accessibilityLabel(talking ? "Konuşmayı bitir" : "Konuş")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { talking ? model.stopTalking() : model.startTalking() }
    }
}

/// Grows with the voice.
private struct Halo: View {
    let talking: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        Circle().fill(Color.live.opacity(0.28))
            .scaleEffect(talking ? 1.08 + CGFloat(model.wave.last ?? 0) * 0.28 : 0.9)
            .animation(.linear(duration: 0.08), value: model.wave.last)
    }
}

private struct LiveWave: View {
    let color: Color
    @Environment(AppModel.self) private var model

    var body: some View { WaveView(levels: model.wave, color: color) }
}

/// Audio level of the last two seconds, flowing from right to left.
struct WaveView: View {
    let levels: [Float]
    let color: Color

    var body: some View {
        Canvas { c, b in
            let step = b.width / CGFloat(levels.count), barWidth = min(5, step * 0.55)
            for (i, s) in levels.enumerated() {
                let h = max(barWidth, CGFloat(s) * b.height), x = step * (CGFloat(i) + 0.5)
                let fade = 0.25 + 0.75 * Double(i) / Double(levels.count)
                c.fill(Path(roundedRect: CGRect(x: x - barWidth / 2, y: (b.height - h) / 2, width: barWidth, height: h), cornerRadius: barWidth / 2), with: .color(color.opacity(fade)))
            }
        }
        .accessibilityHidden(true)
    }
}
