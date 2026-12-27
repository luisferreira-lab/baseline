import AppIntents
import SwiftUI
import WidgetKit

@main
struct BaselineWidgets: WidgetBundle {
    var body: some Widget {
        ClockHomeWidget()
        FocusHomeWidget()
        WeatherHomeWidget()
    }
}

// MARK: Relógio

struct ClockEntry: TimelineEntry { let date: Date; let choice: ClockChoice }

struct ClockProvider: TimelineProvider {
    private var choice: ClockChoice { Shared.read(ClockChoice.self, .clock) ?? ClockChoice() }

    func placeholder(in context: Context) -> ClockEntry { ClockEntry(date: Date(), choice: ClockChoice()) }

    func getSnapshot(in context: Context, completion: @escaping (ClockEntry) -> Void) {
        completion(ClockEntry(date: Date(), choice: choice))
    }

    /// Um desenho por minuto, duas horas por vez; o macOS pede mais quando acabam.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ClockEntry>) -> Void) {
        let choice = self.choice, now = Date()
        let minute = Calendar.current.dateInterval(of: .minute, for: now)?.start ?? now
        completion(Timeline(entries: (0..<120).map { ClockEntry(date: minute.addingTimeInterval(Double($0) * 60), choice: choice) }, policy: .atEnd))
    }
}

struct ClockHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Shared.Key.clock.rawValue, provider: ClockProvider()) { entry in
            ClockCard(date: entry.date, choice: entry.choice).containerBackground(CardStyle.background, for: .widget)
        }
        .configurationDisplayName(tr("Relógio", "Clock"))
        .description(tr("O mesmo mostrador da barra, um diferente por dia.", "The same face as the strip, a different one each day."))
        .supportedFamilies([.systemSmall])
    }
}

// MARK: Foco

struct FocusEntry: TimelineEntry { let date: Date; let state: FocusState }

struct FocusProvider: TimelineProvider {
    private var state: FocusState { Shared.read(FocusState.self, .focus) ?? FocusState() }

    func placeholder(in context: Context) -> FocusEntry { FocusEntry(date: Date(), state: FocusState()) }

    func getSnapshot(in context: Context, completion: @escaping (FocusEntry) -> Void) {
        completion(FocusEntry(date: Date(), state: state))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FocusEntry>) -> Void) {
        let s = state, now = Date()
        var entries = [FocusEntry(date: now, state: s)]
        if let end = s.end, end > now { entries.append(FocusEntry(date: end, state: s)) }
        completion(Timeline(entries: entries, policy: .never))
    }
}

struct FocusHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Shared.Key.focus.rawValue, provider: FocusProvider()) { entry in
            FocusCard(state: entry.state, date: entry.date) {
                Button(intent: ToggleFocusIntent()) {
                    Image(systemName: entry.state.running(at: entry.date) ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.plain)
            }
            .containerBackground(CardStyle.background, for: .widget)
        }
        .configurationDisplayName(tr("Foco", "Focus"))
        .description(tr("Inicie e pause o timer de foco da barra.", "Start and pause the strip's focus timer."))
        .supportedFamilies([.systemSmall])
    }
}

// MARK: Clima

struct WeatherEntry: TimelineEntry { let date: Date; let city: CityWeather? }

struct WeatherProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeatherEntry { WeatherEntry(date: Date(), city: nil) }

    func getSnapshot(in context: Context, completion: @escaping (WeatherEntry) -> Void) {
        completion(WeatherEntry(date: Date(), city: Shared.read(CityWeather.self, .weather)))
    }

    /// Quem busca a previsão é a barra; ela avisa quando há uma nova.
    func getTimeline(in context: Context, completion: @escaping (Timeline<WeatherEntry>) -> Void) {
        let entry = WeatherEntry(date: Date(), city: Shared.read(CityWeather.self, .weather))
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(1800))))
    }
}

struct WeatherHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Shared.Key.weather.rawValue, provider: WeatherProvider()) { entry in
            WeatherCard(city: entry.city).containerBackground(CardStyle.background, for: .widget)
        }
        .configurationDisplayName(tr("Clima", "Weather"))
        .description(tr("A cidade escolhida na barra e as próximas horas.", "The city chosen in the strip and the next hours."))
        .supportedFamilies([.systemSmall])
    }
}
