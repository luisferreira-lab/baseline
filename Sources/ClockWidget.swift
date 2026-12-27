import SwiftUI

struct ClockWidget: View {
    let item: BarItem

    static let style = WidgetOption(id: "estilo", name: tr("Mostrador", "Face"),
        choices: [.init(id: "auto", name: tr("Um diferente por dia", "A different one each day"))]
            + ClockFace.allCases.map { .init(id: $0.rawValue, name: $0.name) })
    static let tint = WidgetOption(id: "cor", name: tr("Cor", "Color"), choices: [
        .init(id: "azul", name: tr("Azul", "Blue")),
        .init(id: "coral", name: "Coral"),
        .init(id: "verde", name: tr("Verde", "Green")),
        .init(id: "branco", name: tr("Branco", "White"))
    ])

    private var color: Color { ClockFace.color(Self.tint.value(in: item)) }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let c = Calendar.current.dateComponents([.hour, .minute], from: context.date)
            let h = Demo.on ? 9 : c.hour ?? 0, m = Demo.on ? 41 : c.minute ?? 0
            HStack(spacing: 8) {
                Self.face(item, on: context.date).view(h, m, color)
                    .frame(width: ClockFace.width, height: BarMetrics.tile)
                if item.extra >= 50 {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(context.date.formatted(.dateTime.weekday(.wide).locale(Lang.locale)))
                            .font(.system(size: 11, weight: .bold))
                        Text(context.date.formatted(.dateTime.day().month(item.extra >= 100 ? .wide : .abbreviated).locale(Lang.locale)))
                            .font(.system(size: 10)).foregroundStyle(Palette.quiet)
                    }
                    .foregroundStyle(.white).lineLimit(1)
                    .frame(width: item.extra - 8, alignment: .leading)
                }
            }
            .frame(width: ClockFace.width + item.extra, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Relógio", "Clock") + String(format: ", %02d:%02d", h, m))
        }
    }

    static func face(_ item: BarItem, on date: Date) -> ClockFace {
        ClockFace(rawValue: style.value(in: item)) ?? .ofDay(date, skip: Int(item.options["pular"] ?? "") ?? 0)
    }

    /// Adianta a fila: hoje mostra o próximo, e amanhã continua dali.
    static func next(_ item: BarItem, _ store: BarStore) {
        store.set(item.id, options: ["estilo": "auto", "pular": String((Int(item.options["pular"] ?? "") ?? 0) + 1)])
    }
}
