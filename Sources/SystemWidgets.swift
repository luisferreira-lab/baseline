import AppKit
import SwiftUI

enum Palette {
    static let blue = Color(red: 0.42, green: 0.76, blue: 1)
    static let coral = Color(red: 1, green: 0.58, blue: 0.42)
    static let green = Color(red: 0.45, green: 0.92, blue: 0.68)
    static let violet = Color(red: 0.72, green: 0.66, blue: 1)
    static let quiet = Color.white.opacity(0.65)
}

/// Linha que ocupa a largura toda, com o valor mais novo à direita.
struct Sparkline: View {
    let values: [Double]
    let top: Double
    let color: Color

    var body: some View {
        Canvas { context, size in
            // Um ponto a cada 2 de largura: gráfico mais largo mostra mais tempo, não só uma linha esticada.
            let slots = max(30, Int(size.width / 2))
            let values = Array(self.values.suffix(slots))
            guard values.count > 1 else { return }
            let step = size.width / CGFloat(slots - 1)
            let start = size.width - CGFloat(values.count - 1) * step
            var path = Path()
            for (i, v) in values.enumerated() {
                let y = size.height - 1.5 - CGFloat(min(max(v / max(top, 1), 0), 1)) * (size.height - 3)
                let p = CGPoint(x: start + CGFloat(i) * step, y: y)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            context.stroke(path, with: .color(color),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }
}

struct Ring<Content: View>: View {
    let fraction: Double
    let color: Color
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: 2.5)
            Circle().trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            content
        }
        .frame(width: 30, height: 30)
    }
}

enum Metric: String {
    case cpu, ram, gpu, temp

    var name: String {
        switch self { case .cpu: "CPU"; case .ram: "RAM"; case .gpu: "GPU"; case .temp: "Temp." }
    }
    var symbol: String {
        switch self { case .cpu: "cpu"; case .ram: "memorychip"; case .gpu: "cube"; case .temp: "thermometer.medium" }
    }
    var color: Color {
        switch self {
        case .cpu: Palette.blue
        case .ram: Palette.coral
        case .gpu: Palette.violet
        case .temp: Palette.green
        }
    }
}

struct MetricWidget: View {
    let item: BarItem
    let metric: Metric
    @ObservedObject private var monitor = SystemMonitor.shared

    static let look = WidgetOption(id: "visual", name: "Visual", choices: [
        .init(id: "linha", name: tr("Linha", "Line")), .init(id: "anel", name: tr("Anel", "Ring"))
    ])

    private var value: Double? {
        switch metric {
        case .cpu: monitor.now.cpu
        case .ram: monitor.now.ram
        case .gpu: monitor.now.gpu
        case .temp: monitor.now.temp
        }
    }

    private var label: String {
        guard let value else { return metric == .temp ? Self.thermalLevel : "–" }
        return "\(Int(value.rounded()))" + (metric == .temp ? "°" : "%")
    }

    /// Reserva oficial quando não há sensor disponível.
    private static var thermalLevel: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "normal"
        case .fair: tr("morno", "warm")
        case .serious: tr("quente", "hot")
        case .critical: tr("crítico", "critical")
        @unknown default: "–"
        }
    }

    var body: some View {
        Group {
            if Self.look.value(in: item) == "anel" {
                Ring(fraction: (value ?? 0) / 100, color: metric.color) {
                    VStack(spacing: 0) {
                        Image(systemName: metric.symbol).font(.system(size: 7.5, weight: .semibold))
                            .foregroundStyle(metric.color)
                        Text(value == nil ? "–" : label.replacingOccurrences(of: "%", with: ""))
                            .font(.system(size: 10, weight: .bold)).monospacedDigit()
                    }
                }
                .padding(.horizontal, -4)
            } else {
                VStack(spacing: 1) {
                    HStack(spacing: 2) {
                        Text(metric.name).foregroundStyle(metric.color)
                        Spacer(minLength: 0)
                        Text(label).monospacedDigit()
                    }
                    .font(.system(size: 10, weight: .semibold)).lineLimit(1)
                    Sparkline(values: monitor.history[metric.rawValue] ?? [], top: 100, color: metric.color)
                }
                .padding(.vertical, 4)
                .frame(width: 60 + item.extra)
            }
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(metric.name), \(label)")
    }
}

struct NetworkWidget: View {
    let item: BarItem
    @ObservedObject private var monitor = SystemMonitor.shared

    static func speed(_ bytes: Double) -> String {
        if bytes >= 1_000_000 {
            return (bytes / 1_000_000).formatted(.number.precision(.fractionLength(1)).locale(Lang.locale)) + " MB/s"
        }
        return "\(Int((bytes / 1000).rounded())) KB/s"
    }

    var body: some View {
        let down = monitor.history["down"] ?? [], up = monitor.history["up"] ?? []
        let top = max(down.max() ?? 0, up.max() ?? 0, 10_000)
        VStack(spacing: 1) {
            HStack(spacing: 2) {
                Image(systemName: "arrow.down").foregroundStyle(Palette.blue)
                Text(Self.speed(monitor.now.down))
                Spacer(minLength: 0)
                Text(Self.speed(monitor.now.up))
                Image(systemName: "arrow.up").foregroundStyle(Palette.violet)
            }
            .font(.system(size: 9.5, weight: .semibold)).monospacedDigit().lineLimit(1)
            ZStack {
                Sparkline(values: down, top: top, color: Palette.blue)
                Sparkline(values: up, top: top, color: Palette.violet)
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 4)
        .frame(width: 118 + item.extra)
        .accessibilityElement(children: .combine)
    }
}

struct TopAppsWidget: View {
    let item: BarItem
    @ObservedObject private var monitor = SystemMonitor.shared

    static let order = WidgetOption(id: "ordem", name: tr("Ordenar por", "Sort by"), choices: [
        .init(id: "cpu", name: "CPU"), .init(id: "memoria", name: tr("Memória", "Memory"))
    ])

    static func memory(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / 1_048_576
        return mb >= 1024 ? (mb / 1024).formatted(.number.precision(.fractionLength(1)).locale(Lang.locale)) + " GB" : "\(Int(mb)) MB"
    }

    var body: some View {
        let byMemory = Self.order.value(in: item) == "memoria"
        let top = monitor.now.procs
            .sorted { byMemory ? $0.memory > $1.memory : ($0.cpu, $0.memory) > ($1.cpu, $1.memory) }
        let columns = 1 + Int(item.extra / 150)
        HStack(alignment: .top, spacing: 12) {
            ForEach(0..<columns, id: \.self) { column(Array(top.dropFirst($0 * 2).prefix(2))) }
        }
        .font(.system(size: 9.5, weight: .medium)).monospacedDigit()
        .foregroundStyle(.white)
        .frame(width: 156 + item.extra)
        .accessibilityElement(children: .combine)
    }

    private func column(_ apps: [ProcUse]) -> some View {
        VStack(spacing: 0) {
            ForEach(apps) { p in
                HStack(spacing: 5) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: p.id))
                        .resizable().frame(width: 11, height: 11)
                    Text(p.name).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 2)
                    Text("\(Int(p.cpu.rounded()))%").lineLimit(1).fixedSize().frame(width: 28, alignment: .trailing)
                    Text(Self.memory(p.memory)).foregroundStyle(Palette.quiet).lineLimit(1).fixedSize().frame(width: 42, alignment: .trailing)
                }
            }
        }
    }
}
