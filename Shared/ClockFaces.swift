import SwiftUI

/// Mostradores do relógio. Todos cabem na mesma largura, para a troca diária não mexer na barra.
enum ClockFace: String, CaseIterable {
    case matriz, neon, segmentos, flip, analogico, binario, palavras, aneis, linha, fino, roleta

    static let width: CGFloat = 90

    var name: String {
        switch self {
        case .matriz: tr("Matriz de pontos", "Dot matrix")
        case .neon: "Neon"
        case .segmentos: tr("Relógio digital", "Seven-segment")
        case .flip: tr("Placas", "Flip cards")
        case .analogico: tr("Ponteiros", "Analog")
        case .binario: tr("Binário", "Binary")
        case .palavras: tr("Por extenso", "In words")
        case .aneis: tr("Anéis", "Rings")
        case .linha: tr("Linha do dia", "Day line")
        case .fino: tr("Fino", "Thin")
        case .roleta: tr("Roleta", "Drum")
        }
    }

    static func color(_ id: String) -> Color {
        switch id {
        case "coral": Color(red: 1, green: 0.45, blue: 0.42)
        case "verde": Color(red: 0.45, green: 0.92, blue: 0.68)
        case "branco": .white
        default: Color(red: 0.42, green: 0.76, blue: 1)
        }
    }

    /// Um mostrador por dia, em ordem. `skip` adianta a fila quando você pede outro.
    static func ofDay(_ date: Date, skip: Int = 0, calendar: Calendar = .current) -> ClockFace {
        let first = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        let days = calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: date)).day ?? 0
        let n = allCases.count
        return allCases[((days + skip) % n + n) % n]
    }

    @MainActor @ViewBuilder
    func view(_ h: Int, _ m: Int, _ color: Color) -> some View {
        let time = String(format: "%02d:%02d", h, m)
        switch self {
        case .matriz: DotMatrix(time: time, color: color)
        case .neon: NeonTime(time: time, color: color)
        case .segmentos: SegmentTime(time: time, color: color)
        case .flip: FlipTime(time: time, color: color)
        case .analogico: AnalogTime(h: h, m: m, time: time, color: color)
        case .binario: BinaryTime(time: time, color: color)
        case .palavras: WordTime(h: h, m: m, color: color)
        case .aneis: RingTime(h: h, m: m, time: time, color: color)
        case .linha: DayLine(h: h, m: m, time: time, color: color)
        case .fino: Text(time).font(.system(size: 25, weight: .ultraLight, design: .serif)).monospacedDigit().foregroundStyle(color)
        case .roleta: DrumTime(time: time, color: color)
        }
    }
}

private struct SmallTime: View {
    let time: String
    var body: some View {
        Text(time).font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(.white)
    }
}

struct SegmentTime: View {
    let time: String
    let color: Color
    /// Segmentos acesos: a cima, b/c direita, d baixo, e/f esquerda, g meio.
    static let on: [Character: String] = ["0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc",
                                          "5": "afgcd", "6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abcdfg"]

    var body: some View {
        Canvas { context, size in
            let w: CGFloat = 13, h = size.height, t: CGFloat = 3
            var x: CGFloat = 0
            for ch in time {
                if ch == ":" {
                    for y in [h * 0.32, h * 0.68] {
                        context.fill(Path(CGRect(x: x + 1, y: y - 1.5, width: 3, height: 3)), with: .color(color))
                    }
                    x += 9
                    continue
                }
                let lit = Self.on[ch] ?? ""
                let half = (h - t) / 2
                let bars: [(Character, CGRect)] = [
                    ("a", CGRect(x: x + 2, y: 0, width: w - 4, height: t)),
                    ("g", CGRect(x: x + 2, y: half, width: w - 4, height: t)),
                    ("d", CGRect(x: x + 2, y: h - t, width: w - 4, height: t)),
                    ("f", CGRect(x: x, y: 2, width: t, height: half - 1)),
                    ("b", CGRect(x: x + w - t, y: 2, width: t, height: half - 1)),
                    ("e", CGRect(x: x, y: half + 2, width: t, height: half - 1)),
                    ("c", CGRect(x: x + w - t, y: half + 2, width: t, height: half - 1))
                ]
                for (name, box) in bars {
                    context.fill(Path(roundedRect: box, cornerRadius: 1.2),
                                 with: .color(lit.contains(name) ? color : .white.opacity(0.09)))
                }
                x += w + 5
            }
        }
        .frame(width: 78, height: 25)
        .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.08, d: 1, tx: 2, ty: 0))
    }
}

struct FlipTime: View {
    let time: String
    let color: Color

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(time.enumerated()), id: \.offset) { _, ch in
                if ch == ":" {
                    VStack(spacing: 5) { Circle().frame(width: 2.5, height: 2.5); Circle().frame(width: 2.5, height: 2.5) }
                        .foregroundStyle(color).frame(width: 5)
                } else {
                    Text(String(ch)).font(.system(size: 19, weight: .bold)).foregroundStyle(color)
                        .frame(width: 18, height: 27)
                        .background(LinearGradient(stops: [.init(color: .white.opacity(0.22), location: 0.5),
                                                           .init(color: .white.opacity(0.13), location: 0.5)],
                                                   startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 4))
                        .overlay(Rectangle().fill(.black.opacity(0.55)).frame(height: 1))
                }
            }
        }
    }
}

struct AnalogTime: View {
    let h: Int, m: Int
    let time: String
    let color: Color

    var body: some View {
        HStack(spacing: 7) {
            Canvas { context, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2), r = size.width / 2 - 1
                func point(_ turn: Double, _ length: CGFloat) -> CGPoint {
                    CGPoint(x: c.x + sin(turn * 2 * .pi) * length, y: c.y - cos(turn * 2 * .pi) * length)
                }
                func line(_ from: CGPoint, _ to: CGPoint, _ width: CGFloat, _ color: Color) {
                    var p = Path(); p.move(to: from); p.addLine(to: to)
                    context.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
                }
                context.fill(Path(ellipseIn: CGRect(x: 1, y: 1, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.1)))
                for i in 0..<12 {
                    line(point(Double(i) / 12, r - (i % 3 == 0 ? 3.5 : 2)), point(Double(i) / 12, r - 0.8), 1,
                         .white.opacity(i % 3 == 0 ? 0.9 : 0.4))
                }
                line(c, point((Double(h % 12) + Double(m) / 60) / 12, r * 0.5), 2.4, .white)
                line(c, point(Double(m) / 60, r * 0.76), 1.6, color)
            }
            .frame(width: 31, height: 31)
            SmallTime(time: time)
        }
    }
}

struct BinaryTime: View {
    let time: String
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                ForEach(Array(time.filter(\.isNumber).enumerated()), id: \.offset) { i, ch in
                    let value = ch.wholeNumberValue ?? 0
                    VStack(spacing: 2) {
                        ForEach([8, 4, 2, 1], id: \.self) { bit in
                            Circle().fill(value & bit != 0 ? color : .white.opacity(0.16)).frame(width: 5.5, height: 5.5)
                        }
                    }
                    .padding(.trailing, i == 1 ? 3 : 0)
                }
            }
            SmallTime(time: time)
        }
    }
}

struct WordTime: View {
    let h: Int, m: Int
    let color: Color

    var body: some View {
        let (a, b) = Lang.isPortuguese ? Self.portuguese(h, m) : Self.english(h, m)
        VStack(alignment: .leading, spacing: -1) {
            Text(a).foregroundStyle(color)
            Text(b).foregroundStyle(.white)
        }
        .font(.system(size: 11.5, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
        .frame(width: ClockFace.width, alignment: .leading)
    }

    /// Hora falada, arredondada para 5 minutos.
    static func portuguese(_ h: Int, _ m: Int) -> (String, String) {
        let hours = ["meia-noite", "uma", "duas", "três", "quatro", "cinco", "seis", "sete", "oito", "nove", "dez", "onze", "meio-dia"]
        func name(_ h: Int) -> String { h % 24 == 12 ? hours[12] : hours[h % 12] }
        let (hour, step) = round(h, m)
        let small = [1: "cinco", 2: "dez", 3: "quinze", 4: "vinte", 5: "vinte e cinco"]
        if step == 0 { return hour % 12 == 0 ? ("é", name(hour)) : (name(hour), hour % 12 == 1 ? "hora em ponto" : "horas em ponto") }
        if step == 6 { return (name(hour), "e meia") }
        if step < 6 { return (name(hour), "e " + small[step]!) }
        let next = (hour + 1) % 24
        let to = next == 12 ? "para o " : next % 12 <= 1 ? "para a " : "para as "
        return (small[12 - step]!, to + name(next))
    }

    static func english(_ h: Int, _ m: Int) -> (String, String) {
        let hours = ["midnight", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "noon"]
        func name(_ h: Int) -> String { h % 24 == 12 ? hours[12] : hours[h % 12] }
        let (hour, step) = round(h, m)
        let small = [1: "five", 2: "ten", 3: "quarter", 4: "twenty", 5: "twenty-five", 6: "half"]
        if step == 0 { return hour % 12 == 0 ? ("it's", name(hour)) : (name(hour), "o'clock") }
        if step <= 6 { return (small[step]!, "past " + name(hour)) }
        return (small[12 - step]!, "to " + name((hour + 1) % 24))
    }

    private static func round(_ h: Int, _ m: Int) -> (hour: Int, step: Int) {
        let step = (m + 2) / 5
        return step == 12 ? ((h + 1) % 24, 0) : (h, step)
    }
}

struct RingTime: View {
    let h: Int, m: Int
    let time: String
    let color: Color

    var body: some View {
        HStack(spacing: 7) {
            ZStack {
                ring(Double(m) / 60, color, 27)
                ring((Double(h % 12) + Double(m) / 60) / 12, .white, 17)
            }
            .frame(width: 31, height: 31)
            SmallTime(time: time)
        }
    }

    private func ring(_ part: Double, _ color: Color, _ size: CGFloat) -> some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: 3.5)
            Circle().trim(from: 0, to: part).stroke(color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

/// As 24 horas do dia em uma linha, com a parte que já passou preenchida.
struct DayLine: View {
    let h: Int, m: Int
    let time: String
    let color: Color

    var body: some View {
        let part = CGFloat(h * 60 + m) / 1440, w = ClockFace.width - 4
        VStack(alignment: .leading, spacing: 4) {
            SmallTime(time: time)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18)).frame(width: w, height: 4)
                Capsule().fill(color).frame(width: max(4, w * part), height: 4)
                ForEach([6, 12, 18], id: \.self) { hour in
                    Rectangle().fill(.black.opacity(0.6)).frame(width: 1, height: 4).offset(x: w * CGFloat(hour) / 24)
                }
                Circle().fill(.white).frame(width: 7, height: 7).offset(x: min(w - 7, max(0, w * part - 3.5)))
            }
        }
    }
}

struct DrumTime: View {
    let time: String
    let color: Color

    var body: some View {
        let digits = Array(time)
        HStack(spacing: 2) {
            ForEach(digits.indices, id: \.self) { i in
                if let d = digits[i].wholeNumberValue {
                    let top = i == 0 ? 3 : i == 3 ? 6 : 10 // quantos algarismos cabem nesta casa
                    VStack(spacing: -3) {
                        Text("\((d + top - 1) % top)").font(.system(size: 9, weight: .bold)).opacity(0.3)
                        Text("\(d)").font(.system(size: 17, weight: .heavy)).foregroundStyle(color)
                        Text("\((d + 1) % top)").font(.system(size: 9, weight: .bold)).opacity(0.3)
                    }
                    .foregroundStyle(.white)
                    .frame(width: 17, height: 31)
                    .background(LinearGradient(colors: [.black.opacity(0.35), .white.opacity(0.14), .black.opacity(0.35)],
                                               startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 4))
                    .clipped()
                } else {
                    Text(":").font(.system(size: 15, weight: .bold)).foregroundStyle(color)
                }
            }
        }
    }
}
