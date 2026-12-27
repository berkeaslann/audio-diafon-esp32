import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let events = model.status?.history ?? []
        let days = Dictionary(grouping: events) { Calendar.current.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }
        NavigationStack {
            List {
                ForEach(days, id: \.key) { day, list in
                    Section(day.dayName) { ForEach(list) { EventRow(event: $0) } }
                }
            }
            .overlay {
                if events.isEmpty { ContentUnavailableView("Henüz bir şey yok", systemImage: "bell.slash", description: Text("Zil çalınca ve kapı açılınca burada görünür.")) }
            }
            .navigationTitle("Son olaylar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct EventRow: View {
    let event: Status.Event

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: event.icon)
                .font(.body.weight(.medium))
                .foregroundStyle(event.missed ? Color.live : event.type == .security ? .sky : .door)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                Text(event.result).font(.subheadline).foregroundStyle(event.missed ? AnyShapeStyle(Color.live) : AnyShapeStyle(.secondary))
            }
            Spacer()
            Text(event.date.clockTime).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

extension Status.Event {
    var missed: Bool { answer == nil }

    var title: String {
        switch type {
        case .bell: "Kapı çaldı" + ((count ?? 1) > 1 ? ", \(count!) kez" : "")
        case .security: "Güvenlik aradı"
        case .door: "Kapı açıldı"
        }
    }

    var result: String {
        guard let c = answer else { return "Cevaplanmadı" }
        return switch c.kind {
        case .door: c.auto == true ? "Zil çalınca kendiliğinden açıldı" : "\(c.who) açtı"
        case .answer: "\(c.who) cevapladı"
        case .handling: "\(c.who) baktı"
        case .intercom: "Evdeki diafondan cevaplandı"
        }
    }

    var icon: String {
        switch (type, answer?.kind) {
        case (_, .door): "lock.open.fill"
        case (.security, nil): "phone.down.fill"
        case (.security, _): "phone.fill"
        case (_, nil): "bell.slash.fill"
        case (_, .handling): "hand.raised.fill"
        default: "bell.fill"
        }
    }
}

extension Date {
    var dayName: String {
        if Calendar.current.isDateInToday(self) { return "Bugün" }
        if Calendar.current.isDateInYesterday(self) { return "Dün" }
        return formatted(.dateTime.day().month(.wide).weekday(.wide).locale(Self.turkish))
    }

    var relative: String {
        if Calendar.current.isDateInToday(self) { return clockTime }
        if Calendar.current.isDateInYesterday(self) { return "dün \(clockTime)" }
        return formatted(.dateTime.day().month(.wide).locale(Self.turkish))
    }
}
