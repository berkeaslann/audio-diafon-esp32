import SwiftUI

/// The whole screen is given to a ringing bell or security call.
struct RingingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let security = model.call?.type == .security
        VStack(spacing: 0) {
            Group {
                if security { SecurityDrawing() } else { DoorDrawing(open: model.door == .opened, ringing: true) }
            }
            .frame(maxHeight: 340)
            .padding(.horizontal, 40)
            .frame(maxHeight: .infinity)
            VStack(spacing: 6) {
                Text(security ? "Güvenlik arıyor" : "Kapı çalıyor").font(.largeTitle.bold())
                Text(subtitle).font(.title3).foregroundStyle(.secondary)
            }
            MessageRow().padding(.vertical, 14)
            VStack(spacing: 12) {
                if security {
                    PrimaryButton(title: "Cevapla", icon: "phone.fill") { Task { await model.answer() } }
                    SecondaryButton(title: "Ben bakıyorum", icon: "hand.raised.fill") { Task { await model.markHandling() } }
                } else {
                    PrimaryButton(title: model.door == .opening ? "Açılıyor" : "Kapıyı aç", icon: "lock.open.fill", busy: model.door == .opening) { Task { await model.openDoor() } }
                    HStack(spacing: 12) {
                        SecondaryButton(title: "Cevapla", icon: "phone.fill") { Task { await model.answer() } }
                        SecondaryButton(title: "Bakıyorum", icon: "hand.raised.fill") { Task { await model.markHandling() } }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background((security ? Color.navy : .night).ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }

    private var subtitle: String {
        guard let c = model.call else { return " " }
        return (c.type == .bell ? "Sokak kapısı" : "Site girişi") + (c.count > 1 ? ", \(c.count) kez" : "")
    }
}

/// Guard post: shows at first glance that this call does not come from the door.
struct SecurityDrawing: View {
    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                Circle().strokeBorder(.white.opacity(0.16 - Double(i) * 0.045), lineWidth: 1.5).padding(CGFloat(2 - i) * 34)
            }
            Image(systemName: "person.badge.shield.checkmark.fill")
                .font(.system(size: 84))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.glow, .white)
            Image(systemName: "phone.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color.navy)
                .frame(width: 58, height: 58)
                .background(Color.glow, in: .circle)
                .symbolEffect(.wiggle, options: .repeat(.continuous))
                .offset(x: 78, y: -74)
        }
        .frame(maxWidth: 270)
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
