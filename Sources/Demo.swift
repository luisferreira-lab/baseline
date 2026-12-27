import AppKit
import SwiftUI

/// `--demo`: dados inventados no lugar dos reais, para imagens de divulgação.
/// Não lê agenda, música nem ajustes, e não grava nada.
enum Demo {
    static let on = CommandLine.arguments.contains("--demo")

    /// Palavra depois de `--demo`: `mostradores`, `largos`, `miniaturas`, `widgets` ou `arrasto`.
    static let variant: String = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--demo"), i + 1 < args.count, !args[i + 1].hasPrefix("-") else { return "" }
        return args[i + 1]
    }()

    @MainActor static var items: [BarItem] {
        if variant == "mostradores" {
            return ClockFace.allCases.map { BarItem(kind: "relogio", options: ["estilo": $0.rawValue]) }
        }
        var items = BarStore.full
        // Só há o que alargar quando sobra espaço na barra.
        if variant == "arrasto" { items.removeAll { ["foco", "gpu", "rede", "claude"].contains($0.kind) } }
        if variant == "largos" {
            let extra = ["relogio": 100, "clima": 136, "dias": 54, "agenda": 160, "cpu": 100, "proc": 160, "claude": 120]
            items = items.filter { extra[$0.kind] != nil }
            for i in items.indices { items[i].options["extra"] = String(extra[items[i].kind]!) }
        }
        for i in items.indices {
            switch items[i].kind {
            case "relogio": items[i].options["estilo"] = "matriz"
            case "clima": items[i].options.merge(["cidade": tr("Lisboa", "Lisbon"), "lat": "0", "lon": "0", "unidade": "c"]) { _, new in new }
            case "apps": items[i].options = ["apps": "com.apple.finder\ncom.apple.Safari\ncom.apple.Notes"]
            default: break
            }
        }
        return items
    }

    static let weather = Weather(temperature: 21, code: 2, isDay: true, hours: (0..<13).map {
        .init(hour: 9 + $0, temperature: 21 + 4 * sin(Double($0) / 3.5), code: [2, 1, 0, 3, 61][$0 / 3], isDay: $0 < 10)
    })

    static var events: [Meeting] {
        let day = Calendar.current.startOfDay(for: Date())
        return [
            Meeting(title: tr("Revisão do projeto", "Design review"), start: day.addingTimeInterval(10 * 3600), color: Palette.coral, link: nil),
            Meeting(title: tr("Almoço com a equipe", "Team lunch"), start: day.addingTimeInterval(12.5 * 3600), color: Palette.green, link: nil),
            Meeting(title: tr("Ligar para o fornecedor", "Call the supplier"), start: day.addingTimeInterval(15 * 3600), color: Palette.blue, link: nil),
            Meeting(title: tr("Treino", "Workout"), start: day.addingTimeInterval(18.5 * 3600), color: Palette.violet, link: nil)
        ]
    }

    static let track = Track("playing\nNight Drive\nSample Artist\n214\n131", milliseconds: false)

    static var usage: ClaudeUsage {
        let now = Date().timeIntervalSince1970
        return ClaudeUsage(saved: now, rate_limits: .init(
            five_hour: .init(used_percentage: 24, resets_at: now + 9000),
            seven_day: .init(used_percentage: 41, resets_at: now + 300_000)))
    }

    static let reading = Reading(cpu: 18, ram: 62, down: 2_400_000, up: 180_000, gpu: 27, temp: 46, procs: [
        ProcUse(id: "/Applications/Safari.app", name: "Safari", cpu: 12, memory: 1_460_000_000),
        ProcUse(id: "/System/Applications/Notes.app", name: tr("Notas", "Notes"), cpu: 3, memory: 214_000_000),
        ProcUse(id: "/System/Applications/Mail.app", name: "Mail", cpu: 2, memory: 388_000_000),
        ProcUse(id: "/System/Applications/Calendar.app", name: tr("Calendário", "Calendar"), cpu: 1, memory: 176_000_000)
    ])

    /// Curva suave que termina no valor da leitura.
    static func curve(_ end: Double, swing: Double, phase: Double) -> [Double] {
        (0..<150).map { i in
            let t = Double(i - 149)
            return max(0, end + swing * (sin(t * 0.42 + phase) - sin(phase)) + swing * 0.4 * sin(t * 1.1))
        }
    }
}

extension Demo {
    /// `--demo arrasto`: manda à barra os mesmos eventos de um mouse puxando a alça da faixa de dias.
    @MainActor static func dragGrip(_ panel: BarPanel, _ store: BarStore) async {
        func grips(_ v: NSView) -> [HoverView] {
            ((v as? HoverView).map { $0.cursor == nil ? [] : [$0] } ?? []) + v.subviews.flatMap(grips)
        }
        func extra() -> Int { Int(store.items.first { $0.kind == "dias" }?.extra ?? -1) }
        guard let root = panel.contentView, let days = store.items.firstIndex(where: { $0.kind == "dias" }) else { return }
        let spots = grips(root).map { $0.convert(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY), to: nil) }.sorted { $0.x < $1.x }
        guard spots.indices.contains(days) else { print("arrasto: alça não encontrada em", spots.count); return }
        var point = spots[days]
        func send(_ type: NSEvent.EventType, clicks: Int = 1) async {
            if let e = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1) {
                panel.sendEvent(e)
            }
            try? await Task.sleep(for: .milliseconds(40))
        }
        let order = store.items.map(\.id)
        await send(.leftMouseDown)
        for _ in 0..<10 { point.x += 6; await send(.leftMouseDragged) }
        await send(.leftMouseUp)
        try? await Task.sleep(for: .milliseconds(300))
        let row = panel.metrics
        print("arrasto: espaço", Int(row.room), "escala", row.scale)
        print("arrasto: +\(extra()) pontos, \(DaysWidget.count(CGFloat(extra()))) dias, ordem mantida: \(order == store.items.map(\.id))")
        await send(.leftMouseDown, clicks: 2)
        await send(.leftMouseUp, clicks: 2)
        try? await Task.sleep(for: .milliseconds(300))
        print("arrasto: depois de dois cliques, +\(extra())")
    }
}

extension Demo {
    /// Os três widgets do macOS, lado a lado, com os mesmos desenhos que a extensão usa.
    @MainActor static func saveWidgets(to path: String) {
        let now = Date()
        let city = CityWeather(city: tr("Lisboa", "Lisbon"), unit: "c", weather: weather, saved: now)
        let row = HStack(spacing: 16) {
            Group {
                ClockCard(date: Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: now)!, choice: ClockChoice())
                ClockCard(date: Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: now)!, choice: ClockChoice(style: "analogico", skip: 0, tint: "coral"))
                FocusCard(state: FocusState(end: nil, paused: 1500, total: 3000), date: now) { Image(systemName: "play.fill") }
                WeatherCard(city: city)
            }
            .padding(16).frame(width: 164, height: 164)
            .background(CardStyle.background, in: RoundedRectangle(cornerRadius: 24))
        }
        .padding(16)
        let host = NSHostingView(rootView: row)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
