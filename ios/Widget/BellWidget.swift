import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct DiafonWidgets: WidgetBundle {
    var body: some Widget { BellWidget(); DoorControl() }
}

/// One tap opens the door: for Control Center, the lock screen and the Action button.
struct DoorControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "door") {
            ControlWidgetButton(action: OpenDoorControlIntent()) { Label("Kapıyı aç", systemImage: "lock.open.fill") }
                .tint(.door)
        }
        .displayName("Kapıyı aç")
        .description("Sokak kapısını açar. Telefon kilitliyse önce Face ID ister.")
    }
}

/// The card shown on the lock screen and in the Dynamic Island when the bell rings. Its buttons work without opening the app.
struct BellWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BellAttributes.self) { k in
            LockScreenCard(id: k.attributes.id, date: k.attributes.date, state: k.state)
                .activityBackgroundTint(.night)
                .activitySystemActionForegroundColor(.white)
                .environment(\.colorScheme, .dark)
        } dynamicIsland: { k in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    SmallDoor(open: k.state.phase == .opened).frame(width: 32, height: 42).padding(.leading, 12).padding(.top, 8)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(k.state.title).font(.headline)
                        Text(k.state.subtitle(k.attributes.date)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .lineLimit(1).minimumScaleFactor(0.8)
                }
                DynamicIslandExpandedRegion(.bottom) { CardButtons(id: k.attributes.id, state: k.state).padding(.top, 6) }
            } compactLeading: {
                SmallDoor(open: k.state.phase == .opened).frame(width: 17, height: 22).padding(.leading, 3)
            } compactTrailing: {
                Image(systemName: k.state.icon).foregroundStyle(Color.glow)
            } minimal: {
                Image(systemName: k.state.icon).foregroundStyle(Color.glow)
            }
            .keylineTint(.door)
        }
    }
}

struct LockScreenCard: View {
    let id: String
    let date: Date
    let state: BellAttributes.ContentState

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                SmallDoor(open: state.phase == .opened).frame(width: 38, height: 50)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title).font(.title3.weight(.semibold)).foregroundStyle(.white)
                    Text(state.subtitle(date)).font(.subheadline).foregroundStyle(.white.opacity(0.7))
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            CardButtons(id: id, state: state)
        }
        .padding(16)
    }
}

struct CardButtons: View {
    let id: String
    let state: BellAttributes.ContentState

    var body: some View {
        if state.canOpen {
            HStack(spacing: 10) {
                Button(intent: OpenDoorIntent(id: id)) {
                    Label(state.phase == .opening ? "Açılıyor" : state.phase == .failed ? "Tekrar dene" : "Kapıyı aç", systemImage: "lock.open.fill")
                        .font(.headline).foregroundStyle(Color.night)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(.white, in: .capsule)
                }
                .disabled(state.phase == .opening)
                if state.phase == .ringing {
                    Button(intent: HandlingIntent(id: id)) {
                        Label("Bakıyorum", systemImage: "hand.raised.fill")
                            .font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(.white.opacity(0.18), in: .capsule)
                    }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .buttonStyle(.plain)
        }
    }
}

extension BellAttributes.ContentState {
    var canOpen: Bool { [.ringing, .opening, .failed, .handling, .answered].contains(phase) }

    var title: String {
        switch phase {
        case .ringing: "Kapı çalıyor"
        case .opening: "Kapı açılıyor"
        case .opened: "Kapı açıldı"
        case .answered: "\(who ?? "Biri") cevapladı"
        case .handling: "\(who ?? "Biri") bakıyor"
        case .failed: "Kapı açılmadı"
        case .ended: "Cevaplanmadı"
        }
    }

    func subtitle(_ date: Date) -> String {
        switch phase {
        case .failed: "Ev ağına ulaşamadım"
        case .opened: (who.map { "\($0), " } ?? "") + date.clockTime
        default: "Sokak kapısı, \(date.clockTime)" + (count > 1 ? ", \(count) kez" : "")
        }
    }

    var icon: String {
        switch phase {
        case .ringing: "bell.fill"
        case .opening: "lock.fill"
        case .opened: "lock.open.fill"
        case .answered: "phone.fill"
        case .handling: "hand.raised.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .ended: "bell.slash.fill"
        }
    }
}

/// Small version of the door in the app.
struct SmallDoor: View {
    var open = false

    var body: some View {
        GeometryReader { g in
            let b = g.size, r = b.width * 0.46
            let arch = UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: 1, bottomTrailingRadius: 1, topTrailingRadius: r, style: .continuous)
            ZStack(alignment: .leading) {
                arch.fill(Color.glow)
                if open {
                    DoorLeaf().fill(Color(hex: 0x2C8470)).frame(width: b.width * 0.42)
                } else {
                    arch.fill(Color(hex: 0x2C8470)).padding(b.width * 0.09).background(arch.fill(Color(hex: 0xCFD7D3)))
                    Circle().fill(Color.brass).frame(width: b.width * 0.13).offset(x: b.width * 0.68, y: b.height * 0.08)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The door leaf ajar: a trapezoid narrowed by perspective.
struct DoorLeaf: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: r.height * 0.24))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.height * 0.06), control: CGPoint(x: r.width * 0.25, y: r.height * 0.04))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: 0, y: r.height * 0.96)); p.closeSubpath()
        }
    }
}
