import SwiftUI

/// `--demo`: dados inventados no lugar dos reais, para imagens de divulgação.
/// Não lê agenda, música nem ajustes, e não grava nada.
enum Demo {
    static let on = CommandLine.arguments.contains("--demo")

    @MainActor static var items: [BarItem] {
        var items = BarStore.full
        for i in items.indices {
            switch items[i].kind {
            case "clima": items[i].options = ["cidade": tr("Lisboa", "Lisbon"), "lat": "0", "lon": "0", "unidade": "c"]
            case "apps": items[i].options = ["apps": "com.apple.finder\ncom.apple.Safari\ncom.apple.Notes"]
            default: break
            }
        }
        return items
    }

    static let weather = Weather(temperature: 21, code: 2, isDay: true)

    static var events: [Meeting] {
        let day = Calendar.current.startOfDay(for: Date())
        return [
            Meeting(title: tr("Revisão do projeto", "Design review"), start: day.addingTimeInterval(10 * 3600), color: Palette.coral, link: nil),
            Meeting(title: tr("Almoço com a equipe", "Team lunch"), start: day.addingTimeInterval(12.5 * 3600), color: Palette.green, link: nil)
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
        ProcUse(id: "/System/Applications/Notes.app", name: tr("Notas", "Notes"), cpu: 3, memory: 214_000_000)
    ])

    /// Curva suave que termina no valor da leitura.
    static func curve(_ end: Double, swing: Double, phase: Double) -> [Double] {
        (0..<30).map { i in
            let t = Double(i - 29)
            return max(0, end + swing * (sin(t * 0.42 + phase) - sin(phase)) + swing * 0.4 * sin(t * 1.1))
        }
    }
}
