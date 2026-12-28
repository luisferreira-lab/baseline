import AppKit
import EventKit

/// Confere a lógica e as leituras reais. Não mexe na barra do usuário.
@MainActor
enum SelfTest {
    /// Dependem do modelo do Mac ou da internet: avisam, mas não reprovam.
    private static let optional: Set<String> = ["gpu", "temp", "weather"]

    /// Devolve true quando tudo que é obrigatório passou.
    static func run(reportTo path: String?, extra: [String: Any] = [:]) async -> Bool {
        var checks: [String: Bool] = [:]
        var values = extra

        let store = BarStore(defaults: nil)
        let ids = store.items.map(\.id)
        store.move(ids[0], over: ids[3])
        checks["drag"] = store.items.map(\.id).prefix(4).elementsEqual([ids[1], ids[2], ids[3], ids[0]])
        store.nudge(ids[0], by: -1)
        checks["nudge"] = store.items[2].id == ids[0]
        store.remove(ids[0])
        checks["remove"] = store.items.count == ids.count - 1

        let suite = "local.luis.baseline.check"
        let box = UserDefaults(suiteName: suite)!
        box.removePersistentDomain(forName: suite)
        let first = BarStore(defaults: box)
        first.nudge(first.items[0].id, by: 1)
        first.set(first.items[0].id, option: "x", to: "y")
        checks["savesOrder"] = BarStore(defaults: box).items == first.items
        box.removePersistentDomain(forName: suite)

        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let timer = FocusTimer(defaults: nil)
        timer.toggle(3000, now: t0)
        checks["focusCounts"] = timer.left(3000, at: t0.addingTimeInterval(600)) == 2400
        timer.toggle(3000, now: t0.addingTimeInterval(600))
        checks["focusPauses"] = timer.left(3000, at: t0.addingTimeInterval(9000)) == 2400
        timer.toggle(3000, now: t0.addingTimeInterval(9000))
        checks["focusResumes"] = timer.left(3000, at: t0.addingTimeInterval(9400)) == 2000
        checks["focusEnds"] = timer.left(3000, at: t0.addingTimeInterval(99_999)) == 0
        timer.reset()
        checks["focusResets"] = timer.left(3000, at: t0) == 3000

        for kind in SoundWidget.sound.choices.map(\.id) {
            let maker = NoiseMaker()
            maker.kind = kind
            var buffer = [Float](repeating: 0, count: 441_000)
            buffer.withUnsafeMutableBufferPointer { maker.fill($0.baseAddress!, $0.count) }
            let tail = buffer.suffix(396_900)
            let rms = (tail.reduce(0) { $0 + $1 * $1 } / Float(tail.count)).squareRoot()
            let clipped = tail.filter { abs($0) >= 1 }.count
            values["som.\(kind)"] = ["rms": Double(rms), "cortes": clipped]
            checks["sound.\(kind)"] = rms > 0.01 && clipped < 50
        }

        let day = Calendar.current.startOfDay(for: Date())
        let week = (0..<ClockFace.allCases.count).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: day) }
        checks["faceEachDay"] = Set(week.map { ClockFace.ofDay($0) }).count == ClockFace.allCases.count && week.count >= 8
        checks["faceSameDay"] = ClockFace.ofDay(day) == ClockFace.ofDay(day.addingTimeInterval(86_000))
        checks["faceSkip"] = ClockFace.ofDay(day, skip: 1) == ClockFace.ofDay(week[1])
        let clock = BarItem(kind: "relogio", options: ["estilo": "flip"])
        checks["faceFixed"] = ClockWidget.face(clock, on: day) == .flip && ClockWidget.face(clock, on: week[1]) == .flip
        checks["words"] = WordTime.portuguese(10, 30) == ("dez", "e meia") && WordTime.portuguese(12, 41) == ("vinte", "para a uma")
            && WordTime.portuguese(23, 58) == ("é", "meia-noite") && WordTime.portuguese(11, 50) == ("dez", "para o meio-dia")
            && WordTime.portuguese(1, 0) == ("uma", "hora em ponto") && WordTime.english(9, 44) == ("quarter", "to ten")
        var focus = FocusState(end: nil, paused: nil, total: 1500)
        focus.toggle(now: t0)
        checks["sharedFocus"] = focus.left(at: t0.addingTimeInterval(500)) == 1000
        focus.toggle(now: t0.addingTimeInterval(500))
        checks["sharedFocusPause"] = focus.end == nil && focus.paused == 1000 && focus.left(at: t0.addingTimeInterval(9999)) == 1000
        focus.reset()
        checks["sharedFocusReset"] = focus.left(at: t0) == 1500
        checks["resizeLimit"] = ResizeGrip.limit(from: 40, most: 200, room: 60) == 100
            && ResizeGrip.limit(from: 40, most: 80, room: 60) == 80 && ResizeGrip.limit(from: 40, most: 200, room: -30) == 40
        checks["resizeShowsMore"] = DaysWidget.count(0) == 5 && DaysWidget.count(54) == 7

        func app(_ id: String) -> RunningApps.App { .init(id: id, url: URL(fileURLWithPath: "/\(id).app")) }
        let opened = RunningApps.unique(["a", "b", "a", "c", "d", "e"].map(app))
        let few = RunningApps.extras(opened, pinned: ["b"], limit: 3), many = RunningApps.extras(opened, pinned: ["b"], limit: 2)
        checks["openApps"] = few.shown.map(\.id) == ["a", "c", "d", "e"] && few.more.isEmpty
        checks["openAppsMore"] = many.shown.map(\.id) == ["a", "c"] && many.more.map(\.id) == ["d", "e"]

        let link = "https://meet.google.com/abc-defg-hij"
        checks["meetingLink"] = AgendaWidget.meeting(["Sala: \(link)"])?.absoluteString == link
        checks["lookalikeLink"] = AgendaWidget.meeting(["https://meet.google.com.exemplo.com/x"]) == nil
        checks["fahrenheit"] = WeatherWidget.degrees(20, "f") == "68°" && WeatherWidget.degrees(20, "c") == "20°"
        checks["track"] = Track("playing\nTítulo\nArtista\n200000\n50\nhttps://x.y/z", milliseconds: true)?.length == 200
        let w = ClaudeUsage.Window(used_percentage: 30, resets_at: 100)
        checks["claude"] = ClaudeUsage.percent(w, now: 50) == 30 && ClaudeUsage.percent(w, now: 150) == 0

        do {
            let place = try await WeatherAPI.find("Brasília")
            let now = try await WeatherAPI.now(String(place!.latitude), String(place!.longitude))
            values["clima"] = ["cidade": place!.name, "graus": now.temperature, "codigo": now.code,
                               "horas": now.hours?.map(\.hour) ?? []]
            checks["weather"] = WeatherWidget.ahead(now, extra: 204).count == 6
        } catch { checks["weather"] = false; values["climaErro"] = "\(error)" }

        let m = SystemMonitor.shared, r = m.now
        values["cpu"] = r.cpu
        values["ram"] = r.ram
        values["gpu"] = r.gpu ?? -1
        values["temp"] = r.temp ?? -1
        values["rede"] = [r.down, r.up]
        values["leituras"] = m.history["cpu"]?.count ?? 0
        values["appsAbertos"] = RunningApps.shared.open.map(\.id)
        values["sensores"] = m.sampler.sensorNames
        values["apps"] = r.procs.sorted { $0.memory > $1.memory }.prefix(5)
            .map { "\($0.name) \(Int($0.cpu))% \(TopAppsWidget.memory($0.memory))" }
        checks["cpu"] = r.cpu > 0 && r.cpu <= 100
        checks["ram"] = r.ram > 5 && r.ram <= 100
        checks["gpu"] = r.gpu != nil
        checks["temp"] = r.temp != nil
        checks["processes"] = r.procs.count > 5

        let failed = checks.filter { !$0.value }.map(\.key).sorted()
        for (name, ok) in checks.sorted(by: { $0.key < $1.key }) {
            print(ok ? "ok    " : optional.contains(name) ? "warn  " : "FAIL  ", name)
        }
        print("\(checks.count - failed.count) of \(checks.count) passed")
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
        values["gravacaoDeTela"] = CGPreflightScreenCaptureAccess()
        values["acessibilidade"] = AXIsProcessTrusted()
        values["mostradorDeHoje"] = ClockFace.ofDay(Date()).rawValue
        values["larguras"] = BarStore().items.filter { $0.extra > 0 }.map { "\($0.kind) +\(Int($0.extra))" }
        values["espacoLivre"] = Double(BarMetrics.main?.room ?? 0)
        values["grupo"] = Shared.group ?? "nenhum"
        values["compartilhado"] = ["relogio": Shared.read(ClockChoice.self, .clock) != nil,
                                   "clima": Shared.read(CityWeather.self, .weather) != nil]
        values["abrirComOMac"] = LoginItem.isOn
        values["claudeConectado"] = ClaudeUsage.load() != nil
        values["ordem"] = BarStore().items.map(\.kind)
        let b = BarMetrics.main ?? BarMetrics()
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
