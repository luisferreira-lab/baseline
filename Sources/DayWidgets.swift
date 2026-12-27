import Combine
import AppKit
import EventKit
import SwiftUI
import UserNotifications

// MARK: Faixa de dias

struct DaysWidget: View {
    let item: BarItem

    /// Cinco dias, e mais um a cada 27 pontos de largura.
    static func count(_ extra: CGFloat) -> Int { 5 + Int(extra / 27) }

    static func days(from date: Date, count: Int) -> [Date] {
        (0..<count).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: date) }
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
                HStack(spacing: 2) {
                    ForEach(Array(Self.days(from: context.date, count: Self.count(item.extra)).enumerated()), id: \.offset) { i, day in
                        Button { Self.open(day) } label: {
                            VStack(spacing: -1) {
                                Text(day.formatted(.dateTime.weekday(.abbreviated).locale(Lang.locale)).replacingOccurrences(of: ".", with: ""))
                                    .font(.system(size: 8, weight: .medium))
                                Text(day.formatted(.dateTime.day().locale(Lang.locale))).font(.system(size: 12, weight: .bold))
                            }
                            .frame(width: 25, height: 27)
                            .foregroundStyle(i == 0 ? Color.black.opacity(0.85) : .white)
                            .background(i == 0 ? Palette.blue : .white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                    }
                }
            .help(context.date.formatted(.dateTime.month(.wide).year().locale(Lang.locale)))
            .foregroundStyle(.white)
        }
    }

    /// Abre o dia no Calendário. Se o controle for negado, abre só o app.
    static func open(_ day: Date) {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        let source = """
        set d to current date
        set day of d to 1
        set year of d to \(c.year!)
        set month of d to \(c.month!)
        set day of d to \(c.day!)
        tell application "Calendar"
        activate
        view calendar at d
        end tell
        """
        Task { @MainActor in
            if await Script.run(source) == nil { AgendaWidget.openCalendar() }
        }
    }
}

// MARK: Agenda

struct Meeting {
    let title: String
    let start: Date
    let color: Color
    let link: URL?
}

@MainActor
final class Agenda: ObservableObject {
    static let shared = Agenda()
    @Published private(set) var events: [Meeting] = []
    @Published private(set) var allowed = false
    private let store = EKEventStore()

    private init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated { Agenda.shared.reload() }
        }
        reload()
    }

    func reload() {
        if Demo.on { allowed = true; events = Demo.events; return }
        allowed = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        guard allowed else { return }
        let now = Date()
        let end = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400)
        events = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
            .filter { !$0.isAllDay && $0.endDate > now && $0.status != .canceled }
            .sorted { $0.startDate < $1.startDate }
            .map { Meeting(title: $0.title ?? tr("Sem título", "Untitled"), start: $0.startDate,
                           color: Color(cgColor: $0.calendar.cgColor),
                           link: AgendaWidget.meeting([$0.url?.absoluteString, $0.location, $0.notes])) }
    }

    func ask() {
        if EKEventStore.authorizationStatus(for: .event) == .denied {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
            return
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        Task { @MainActor in
            _ = try? await store.requestFullAccessToEvents()
            store.reset()
            reload()
        }
    }
}

struct AgendaWidget: View {
    let item: BarItem
    @ObservedObject private var agenda = Agenda.shared
    private let minute = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    static func openCalendar() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    /// Link de reunião conhecido dentro do evento, se houver.
    static func meeting(_ texts: [String?]) -> URL? {
        let hosts = ["meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "webex.com"]
        guard let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts.compactMap({ $0 }) {
            for m in finder.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let url = m.url, url.scheme == "https", let host = url.host else { continue }
                if hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
            }
        }
        return nil
    }

    var body: some View {
        Group {
            if !agenda.allowed {
                SetupTile(symbol: "calendar", title: tr("Agenda de hoje", "Today's agenda"), detail: tr("Clique para permitir", "Click to allow")) { agenda.ask() }
            } else {
                // Dois compromissos por coluna; a segunda coluna aparece quando há largura.
                let columns = item.extra >= 130 && agenda.events.count > 2 ? 2 : 1
                HStack(alignment: .top, spacing: 12) {
                    ForEach(0..<columns, id: \.self) { column($0) }
                }
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.white)
                .frame(width: 140 + item.extra, alignment: .leading)
            }
        }
        .onReceive(minute) { _ in agenda.reload() }
    }

    private func column(_ n: Int) -> some View {
                VStack(alignment: .leading, spacing: 0) {
                    if agenda.events.isEmpty {
                        Button(tr("Nada mais hoje", "Nothing else today")) { Self.openCalendar() }.buttonStyle(.plain)
                    }
                    ForEach(Array(agenda.events.dropFirst(n * 2).prefix(2).enumerated()), id: \.offset) { _, e in
                        Button {
                            if let url = e.link {
                                NSWorkspace.shared.open(url)
                            } else { Self.openCalendar() }
                        } label: {
                            HStack(spacing: 5) {
                                Circle().fill(e.color).frame(width: 6, height: 6)
                                Text(e.title).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(e.start, format: .dateTime.hour().minute().locale(Lang.locale)).monospacedDigit()
                                    .foregroundStyle(Palette.quiet)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Timer de foco

@MainActor
final class FocusTimer: ObservableObject {
    static let shared = FocusTimer(defaults: Demo.on ? nil : .standard)
    /// Hora de término: continua certa depois de o Mac dormir ou o app reabrir.
    @Published private(set) var end: Date? { didSet { save() } }
    @Published private(set) var paused: Double? { didSet { save() } }

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        end = defaults?.object(forKey: "foco.fim") as? Date
        paused = defaults?.object(forKey: "foco.pausa") as? Double
    }

    private var total = 3000.0
    private var mirroring = false
    private var adopting = false

    private func save() {
        defaults?.set(end, forKey: "foco.fim")
        defaults?.set(paused, forKey: "foco.pausa")
        guard defaults != nil, !mirroring, !adopting else { return }
        // Uma ação muda os dois campos; espera a volta seguinte para avisar o widget uma vez só.
        mirroring = true
        DispatchQueue.main.async { [self] in
            mirroring = false
            Shared.write(FocusState(end: end, paused: paused, total: total), .focus)
        }
    }

    /// Adota o que foi pedido pelo widget do macOS, pelos Atalhos ou pela Siri.
    func adopt() {
        guard defaults != nil, let s = Shared.read(FocusState.self, .focus) else { return }
        adopting = true
        total = s.total
        if end != s.end { end = s.end }
        if paused != s.paused { paused = s.paused }
        adopting = false
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["foco"])
        if let end, end > Date() { notify(in: end.timeIntervalSinceNow) }
    }

    func left(_ total: Double, at now: Date) -> Double {
        if let end { return max(0, end.timeIntervalSince(now)) }
        return paused ?? total
    }

    func toggle(_ total: Double, now: Date = Date()) {
        self.total = total
        if let end, end > now {
            paused = end.timeIntervalSince(now)
            self.end = nil
            if defaults != nil { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["foco"]) }
        } else {
            let seconds = end == nil ? (paused ?? total) : total
            end = now.addingTimeInterval(seconds)
            paused = nil
            if defaults != nil { notify(in: seconds) }
        }
    }

    func reset() {
        end = nil
        paused = nil
        if defaults != nil { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["foco"]) }
    }

    private func notify(in seconds: Double) {
        let content = UNMutableNotificationContent()
        content.title = tr("Foco concluído", "Focus session done")
        content.body = tr("Hora de uma pausa.", "Time for a break.")
        content.sound = .default
        let request = UNNotificationRequest(identifier: "foco", content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false))
        Task {
            let center = UNUserNotificationCenter.current()
            if (try? await center.requestAuthorization(options: [.alert, .sound])) == true { try? await center.add(request) }
        }
    }
}

struct FocusWidget: View {
    let item: BarItem
    @ObservedObject private var timer = FocusTimer.shared

    static let length = WidgetOption(id: "minutos", name: tr("Duração", "Length"), choices: [
        .init(id: "50", name: tr("50 minutos", "50 minutes")), .init(id: "25", name: tr("25 minutos", "25 minutes")), .init(id: "90", name: tr("90 minutos", "90 minutes"))
    ])

    var body: some View {
        let total = (Double(Self.length.value(in: item)) ?? 50) * 60
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = timer.left(total, at: context.date)
            let running = timer.end != nil && left > 0
            let s = Int(left.rounded(.up))
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(timer.end != nil && left == 0 ? tr("Concluído", "Done") : tr("Foco", "Focus"))
                        .font(.system(size: 8, weight: .semibold)).foregroundStyle(Palette.quiet)
                    Text(String(format: "%02d:%02d", s / 60, s % 60))
                        .font(.system(size: 14, weight: .bold)).monospacedDigit()
                }
                RoundButton(symbol: running ? "pause.fill" : "play.fill",
                            label: running ? tr("Pausar foco", "Pause focus") : tr("Iniciar foco", "Start focus"), color: Palette.blue) { timer.toggle(total) }
                if timer.end != nil || timer.paused != nil {
                    RoundButton(symbol: "arrow.counterclockwise", label: tr("Zerar foco", "Reset focus"),
                                color: .white.opacity(0.7), size: 16) { timer.reset() }
                }
            }
            .foregroundStyle(.white)
        }
    }
}

// MARK: Clima

struct Place: Codable { let name: String; let latitude: Double; let longitude: Double; let admin1: String? }

enum WeatherAPI {
    static func find(_ city: String) async throws -> Place? {
        struct Answer: Codable { let results: [Place]? }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1"), .init(name: "language", value: tr("pt", "en"))]
        let (data, _) = try await URLSession.shared.data(from: c.url!)
        return try JSONDecoder().decode(Answer.self, from: data).results?.first
    }

    static func now(_ lat: String, _ lon: String) async throws -> Weather {
        struct Current: Codable { let temperature_2m: Double; let weather_code: Int; let is_day: Int }
        struct Hourly: Codable { let time: [String]; let temperature_2m: [Double]; let weather_code: [Int]; let is_day: [Int] }
        struct Answer: Codable { let current: Current; let hourly: Hourly }
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [.init(name: "latitude", value: lat), .init(name: "longitude", value: lon),
                        .init(name: "current", value: "temperature_2m,weather_code,is_day"),
                        .init(name: "hourly", value: "temperature_2m,weather_code,is_day"),
                        .init(name: "forecast_hours", value: "13"), .init(name: "timezone", value: "auto")]
        let (data, _) = try await URLSession.shared.data(from: c.url!)
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        let a = answer.current, h = answer.hourly
        // Horário local da cidade, como "2026-12-27T15:00".
        let hours = zip(h.time.indices, h.time).compactMap { i, time -> Weather.Hour? in
            guard let hour = Int(time.dropFirst(11).prefix(2)), h.temperature_2m.indices.contains(i),
                  h.weather_code.indices.contains(i), h.is_day.indices.contains(i) else { return nil }
            return .init(hour: hour, temperature: h.temperature_2m[i], code: h.weather_code[i], isDay: h.is_day[i] == 1)
        }
        return Weather(temperature: a.temperature_2m, code: a.weather_code, isDay: a.is_day == 1, hours: hours)
    }
}

struct WeatherWidget: View {
    let item: BarItem
    let store: BarStore
    @State private var weather: Weather?

    /// A primeira opção é o padrão, então ela depende da região do Mac.
    static let unit = WidgetOption(id: "unidade", name: tr("Unidade", "Unit"),
        choices: Locale.current.measurementSystem == .us
            ? [.init(id: "f", name: "Fahrenheit"), .init(id: "c", name: "Celsius")]
            : [.init(id: "c", name: "Celsius"), .init(id: "f", name: "Fahrenheit")])

    static func degrees(_ celsius: Double, _ unit: String) -> String { Weather.degrees(celsius, unit) }

    static func ahead(_ w: Weather?, extra: CGFloat) -> [Weather.Hour] {
        let hours = w?.hours ?? []
        return stride(from: 2, to: hours.count, by: 2).prefix(Int(extra / 34)).map { hours[$0] }
    }

    private var key: String? {
        guard let lat = item.options["lat"], let lon = item.options["lon"] else { return nil }
        return lat + "," + lon
    }

    var body: some View {
        Group {
            if let city = item.options["cidade"] {
                HStack(spacing: 4) {
                    Image(systemName: weather?.symbol ?? "cloud.fill").symbolRenderingMode(.multicolor)
                        .font(.system(size: 14))
                    VStack(alignment: .leading, spacing: -1) {
                        Text(weather.map { Self.degrees($0.temperature, Self.unit.value(in: item)) } ?? "–").font(.system(size: 13, weight: .bold))
                        Text(city).font(.system(size: 8, weight: .medium)).foregroundStyle(Palette.quiet)
                            .lineLimit(1).frame(maxWidth: 60, alignment: .leading).fixedSize()
                    }
                    // De duas em duas horas, uma coluna a cada 34 pontos.
                    ForEach(Array(Self.ahead(weather, extra: item.extra).enumerated()), id: \.offset) { _, h in
                        VStack(spacing: 0) {
                            Text(String(format: "%02dh", h.hour)).font(.system(size: 7.5, weight: .medium)).foregroundStyle(Palette.quiet)
                            Image(systemName: Weather.symbol(h.code, h.isDay)).symbolRenderingMode(.multicolor)
                                .font(.system(size: 9)).frame(height: 11)
                            Text(Self.degrees(h.temperature, Self.unit.value(in: item))).font(.system(size: 9, weight: .bold))
                        }
                        .frame(width: 30)
                    }
                }
                .foregroundStyle(.white)
                .accessibilityElement(children: .combine)
            } else {
                SetupTile(symbol: "cloud.sun.fill", title: tr("Clima", "Weather"), detail: tr("Escolher cidade", "Choose city")) {
                    Self.choose(item, store)
                }
            }
        }
        .task(id: key) {
            guard let lat = item.options["lat"], let lon = item.options["lon"], let key else { return }
            if Demo.on { weather = Demo.weather; return }
            let saved = "clima." + key
            weather = UserDefaults.standard.data(forKey: saved).flatMap { try? JSONDecoder().decode(Weather.self, from: $0) }
            while !Task.isCancelled {
                if let w = try? await WeatherAPI.now(lat, lon) {
                    weather = w
                    UserDefaults.standard.set(try? JSONEncoder().encode(w), forKey: saved)
                    if let city = item.options["cidade"] {
                        Shared.write(CityWeather(city: city, unit: Self.unit.value(in: item), weather: w, saved: Date()), .weather)
                    }
                    try? await Task.sleep(for: .seconds(900))
                } else {
                    try? await Task.sleep(for: .seconds(60))
                }
            }
        }
    }

    @MainActor static func choose(_ item: BarItem, _ store: BarStore) {
        guard let name = Ask.text(tr("Cidade do clima", "Weather city"), info: tr("A previsão vem do Open-Meteo. A barra não usa a sua localização.", "The forecast comes from Open-Meteo. Baseline does not use your location."),
                                  placeholder: tr("Nome da cidade", "City name")) else { return }
        Task { @MainActor in
            do {
                guard let p = try await WeatherAPI.find(name) else {
                    Ask.warn(tr("Cidade não encontrada", "City not found"), tr("Confira o nome e tente de novo.", "Check the name and try again."))
                    return
                }
                store.set(item.id, options: ["cidade": p.name, "lat": String(p.latitude), "lon": String(p.longitude)])
            } catch {
                Ask.warn(tr("Não foi possível buscar a cidade", "Could not look up the city"), error.localizedDescription)
            }
        }
    }
}
