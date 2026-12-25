import AppKit
import EventKit

/// Confere a lógica e as leituras reais. Não mexe na barra do usuário.
@MainActor
enum SelfTest {
    /// Dependem do modelo do Mac ou da internet: avisam, mas não reprovam.
    private static let optional: Set<String> = ["gpu", "temp", "clima"]

    /// Devolve true quando tudo que é obrigatório passou.
    static func run(reportTo path: String?) async -> Bool {
        var checks: [String: Bool] = [:]
        var values: [String: Any] = [:]

        let store = BarStore(defaults: nil)
        let ids = store.items.map(\.id)
        store.move(ids[0], over: ids[3])
        checks["arrastar"] = store.items.map(\.id).prefix(4).elementsEqual([ids[1], ids[2], ids[3], ids[0]])
        store.nudge(ids[0], by: -1)
        checks["mover"] = store.items[2].id == ids[0]
        store.remove(ids[0])
        checks["remover"] = store.items.count == ids.count - 1

        let suite = "local.luis.baseline.check"
        let box = UserDefaults(suiteName: suite)!
        box.removePersistentDomain(forName: suite)
        let first = BarStore(defaults: box)
        first.nudge(first.items[0].id, by: 1)
        first.set(first.items[0].id, option: "x", to: "y")
        checks["salvarOrdem"] = BarStore(defaults: box).items == first.items
        box.removePersistentDomain(forName: suite)

        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let timer = FocusTimer(defaults: nil)
        timer.toggle(3000, now: t0)
        checks["focoConta"] = timer.left(3000, at: t0.addingTimeInterval(600)) == 2400
        timer.toggle(3000, now: t0.addingTimeInterval(600))
        checks["focoPausa"] = timer.left(3000, at: t0.addingTimeInterval(9000)) == 2400
        timer.toggle(3000, now: t0.addingTimeInterval(9000))
        checks["focoRetoma"] = timer.left(3000, at: t0.addingTimeInterval(9400)) == 2000
        checks["focoFim"] = timer.left(3000, at: t0.addingTimeInterval(99_999)) == 0
        timer.reset()
        checks["focoZera"] = timer.left(3000, at: t0) == 3000

        for kind in SoundWidget.sound.choices.map(\.id) {
            let maker = NoiseMaker()
            maker.kind = kind
            var buffer = [Float](repeating: 0, count: 441_000)
            buffer.withUnsafeMutableBufferPointer { maker.fill($0.baseAddress!, $0.count) }
            let tail = buffer.suffix(396_900)
            let rms = (tail.reduce(0) { $0 + $1 * $1 } / Float(tail.count)).squareRoot()
            let clipped = tail.filter { abs($0) >= 1 }.count
            values["som.\(kind)"] = ["rms": Double(rms), "cortes": clipped]
            checks["som.\(kind)"] = rms > 0.01 && clipped < 50
        }

        let link = "https://meet.google.com/abc-defg-hij"
        checks["linkReuniao"] = AgendaWidget.meeting(["Sala: \(link)"])?.absoluteString == link
        checks["linkEstranho"] = AgendaWidget.meeting(["https://meet.google.com.exemplo.com/x"]) == nil
        checks["faixa"] = Track("playing\nTítulo\nArtista\n200000\n50\nhttps://x.y/z", milliseconds: true)?.length == 200
        let w = ClaudeUsage.Window(used_percentage: 30, resets_at: 100)
        checks["claude"] = ClaudeUsage.percent(w, now: 50) == 30 && ClaudeUsage.percent(w, now: 150) == 0

        do {
            let place = try await WeatherAPI.find("Brasília")
            let now = try await WeatherAPI.now(String(place!.latitude), String(place!.longitude))
            values["clima"] = ["cidade": place!.name, "graus": now.temperature, "codigo": now.code]
            checks["clima"] = true
        } catch { checks["clima"] = false; values["climaErro"] = "\(error)" }

        let m = SystemMonitor.shared, r = m.now
        values["cpu"] = r.cpu
        values["ram"] = r.ram
        values["gpu"] = r.gpu ?? -1
        values["temp"] = r.temp ?? -1
        values["rede"] = [r.down, r.up]
        values["leituras"] = m.history["cpu"]?.count ?? 0
        values["sensores"] = m.sampler.sensorNames
        values["apps"] = r.procs.sorted { $0.memory > $1.memory }.prefix(5)
            .map { "\($0.name) \(Int($0.cpu))% \(TopAppsWidget.memory($0.memory))" }
        checks["cpu"] = r.cpu > 0 && r.cpu <= 100
        checks["ram"] = r.ram > 5 && r.ram <= 100
        checks["gpu"] = r.gpu != nil
        checks["temp"] = r.temp != nil
        checks["proc"] = r.procs.count > 5

        let failed = checks.filter { !$0.value }.map(\.key).sorted()
        for (name, ok) in checks.sorted(by: { $0.key < $1.key }) {
            print(ok ? "ok    " : optional.contains(name) ? "aviso " : "FALHA ", name)
        }
        print("\(checks.count - failed.count) de \(checks.count) passaram")
        if let path { report(to: path, checks: checks, failed: failed, values: values) }
        return failed.allSatisfy(optional.contains)
    }

    /// Estado da barra em uso, para diagnosticar problemas.
    private static func report(to path: String, checks: [String: Bool], failed: [String], values: [String: Any]) {
        var values = values
        values["agendaPermitida"] = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        let music = NowPlaying.shared
        values["musica"] = ["conectada": music.connected, "app": music.app ?? "nenhum", "negada": music.refused,
                            "faixaLida": music.track != nil, "erro": music.lastError]
        values["abrirComOMac"] = LoginItem.isOn
        values["claudeConectado"] = ClaudeUsage.load() != nil
        values["ordem"] = BarStore().items.map(\.kind)
        let b = BarMetrics.shared
        values["barra"] = ["disponivel": Double(b.width), "pedida": Double(b.natural), "escala": Double(b.scale),
                           "escondida": b.hidden, "modo": BarStore().mode.rawValue]
        let full = NSScreen.screens[0].frame
        values["janelaNaFaixa"] = BarPanel.isCovered(NSRect(x: 0, y: 0, width: full.width, height: BarMetrics.height),
                                                     screenHeight: full.height)
        values["tela"] = NSStringFromRect(NSScreen.screens[0].visibleFrame)

        let out: [String: Any] = ["checks": checks, "valores": values, "falhas": failed]
        if let data = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}
