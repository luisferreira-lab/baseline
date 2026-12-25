import SwiftUI

struct ClockWidget: View {
    let item: BarItem

    static let style = WidgetOption(id: "estilo", name: tr("Estilo", "Style"), choices: [
        .init(id: "matriz", name: tr("Matriz de pontos", "Dot matrix")),
        .init(id: "neon", name: "Neon")
    ])
    static let tint = WidgetOption(id: "cor", name: tr("Cor", "Color"), choices: [
        .init(id: "azul", name: tr("Azul", "Blue")),
        .init(id: "coral", name: "Coral"),
        .init(id: "verde", name: tr("Verde", "Green")),
        .init(id: "branco", name: tr("Branco", "White"))
    ])

    private var color: Color {
        switch Self.tint.value(in: item) {
        case "coral": return Color(red: 1, green: 0.45, blue: 0.42)
        case "verde": return Color(red: 0.45, green: 0.92, blue: 0.68)
        case "branco": return .white
        default: return Color(red: 0.42, green: 0.76, blue: 1)
        }
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let time = Demo.on ? "09:41" : Self.text(context.date)
            Group {
                if Self.style.value(in: item) == "neon" {
                    NeonTime(time: time, color: color)
                } else {
                    DotMatrix(time: time, color: color)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tr("Relógio", "Clock") + ", " + time)
        }
    }

    static func text(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

struct NeonTime: View {
    let time: String
    let color: Color

    var body: some View {
        Text(time)
            .font(.system(size: 20, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(color)
            .shadow(color: color.opacity(0.9), radius: 3)
            .shadow(color: color.opacity(0.5), radius: 9)
            .padding(.horizontal, 2)
    }
}

/// Dígitos 5x7 sobre uma grade de 27x9 pontos.
struct DotMatrix: View {
    let time: String
    let color: Color

    static let columns = 27
    static let rows = 9
    private let cell: CGFloat = 3.2

    private static let font: [Character: [String]] = [
        "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
        "3": ["11111", "00010", "00100", "00010", "00001", "10001", "01110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
        ":": ["0", "0", "1", "0", "1", "0", "0"]
    ]

    /// Pontos acesos, numerados por linha.
    static func lit(_ time: String) -> Set<Int> {
        var on = Set<Int>()
        var x = 1
        for ch in time {
            guard let glyph = font[ch] else { continue }
            for (y, line) in glyph.enumerated() {
                for (dx, bit) in line.enumerated() where bit == "1" {
                    on.insert((y + 1) * columns + x + dx)
                }
            }
            x += glyph[0].count + 1
        }
        return on
    }

    var body: some View {
        let on = Self.lit(time)
        Canvas { context, _ in
            for i in 0..<(Self.columns * Self.rows) {
                let lit = on.contains(i)
                let side = lit ? cell - 0.5 : cell * 0.35
                let inset = (cell - side) / 2
                let rect = CGRect(x: CGFloat(i % Self.columns) * cell + inset,
                                  y: CGFloat(i / Self.columns) * cell + inset,
                                  width: side, height: side)
                context.fill(Path(roundedRect: rect, cornerRadius: side * 0.3),
                             with: .color(lit ? color : .white.opacity(0.22)))
            }
        }
        .frame(width: CGFloat(Self.columns) * cell, height: CGFloat(Self.rows) * cell)
    }
}
