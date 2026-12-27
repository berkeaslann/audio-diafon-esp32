import SwiftUI

/// A button that fills while held. One tap is not enough, so the door is not opened by accident when nothing rings.
struct HoldButton: View {
    let title: String
    let icon: String
    var duration = 0.8
    let action: () -> Void
    @State private var pressed = false
    @State private var completed = 0
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).contentTransition(.symbolEffect(.replace))
            Text(title).contentTransition(.opacity)
        }
        .font(.title3.weight(.semibold))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 72)
        .background {
            GeometryReader { g in
                Color.door
                Color.white.opacity(0.24)
                    .frame(width: pressed ? g.size.width : 0)
                    .animation(pressed ? .linear(duration: duration) : .easeOut(duration: 0.25), value: pressed)
            }
        }
        .clipShape(.capsule)
        .scaleEffect(pressed ? 0.98 : 1)
        .animation(.snappy, value: pressed)
        .opacity(enabled ? 1 : 0.45)
        .contentShape(.capsule)
        .onLongPressGesture(minimumDuration: duration, maximumDistance: 80) { completed += 1; pressed = false; action() } onPressingChanged: { pressed = $0 }
        .sensoryFeedback(.impact(weight: .light), trigger: pressed) { _, y in y }
        .sensoryFeedback(.impact(weight: .heavy), trigger: completed)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Kapıyı açar")
        .accessibilityAction { action() }
    }
}

/// The big single-tap button of the ringing screens.
struct PrimaryButton: View {
    let title: String
    let icon: String
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if busy { ProgressView().tint(.night) } else { Image(systemName: icon) }
                Text(title)
            }
            .font(.title2.weight(.semibold))
            .foregroundStyle(Color.night)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(.white, in: .capsule)
        }
        .buttonStyle(PressStyle())
        .disabled(busy)
    }
}

struct SecondaryButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.headline)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(.capsule)   // inside the label: outside it only the text and the icon react to a tap
        }
        .buttonStyle(.plain)
        .modifier(CapsuleGlass())
    }
}

/// Glass on iOS 26 and newer, a plain tint before.
struct CapsuleGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.glassEffect(.regular.interactive(), in: .capsule) }
        else { content.background(Color.primary.opacity(0.08), in: .capsule) }
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.97 : 1).opacity(c.isPressed ? 0.9 : 1).animation(.snappy(duration: 0.2), value: c.isPressed)
    }
}

/// One line of feedback right above the buttons. Its space is always reserved so the screen does not jump.
struct MessageRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Text(" ").font(.subheadline)
            if let m = model.message {
                Label(m.text, systemImage: m.good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(m.good ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.live))
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.smooth, value: model.message)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Touches straight from UIKit: iOS 27 holds back SwiftUI gestures for about 0.75 s on a real phone (measured 772-779 ms), raw touches come at once.
/// `changed` gets the moment the finger went down, and nil when it is lifted or iOS takes the touch away.
struct TouchArea: UIViewRepresentable {
    let changed: (Date?) -> Void

    func makeUIView(context: Context) -> Area { Area() }
    func updateUIView(_ v: Area, context: Context) { v.changed = changed }

    final class Area: UIView {
        var changed: (Date?) -> Void = { _ in }
        private var finger: UITouch?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard finger == nil, let t = touches.first else { return }
            finger = t
            changed(Date(timeIntervalSinceNow: t.timestamp - ProcessInfo.processInfo.systemUptime))
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { lifted(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { lifted(touches) }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {}   // the finger may slide off the button while talking

        private func lifted(_ touches: Set<UITouch>) {
            guard let f = finger, touches.contains(f) else { return }
            finger = nil; changed(nil)
        }

        override func willMove(toWindow w: UIWindow?) {
            super.willMove(toWindow: w)
            guard w == nil, finger != nil else { return }
            finger = nil
            DispatchQueue.main.async { [changed] in changed(nil) }   // the screen went away while the finger was down
        }

        override func point(inside p: CGPoint, with event: UIEvent?) -> Bool {   // a circle
            hypot(p.x - bounds.midX, p.y - bounds.midY) <= min(bounds.width, bounds.height) / 2
        }
    }
}
