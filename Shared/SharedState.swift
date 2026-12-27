import Foundation
import WidgetKit

/// Dados que a barra divide com os widgets do macOS e os Atalhos, por um grupo do seu time de desenvolvimento.
/// Na versão compilada só com `make` não há grupo, e tudo aqui vira uma operação vazia.
enum Shared {
    enum Key: String { case focus = "foco", clock = "relogio", weather = "clima" }

    static let group: String? = {
        guard let g = Bundle.main.object(forInfoDictionaryKey: "BaselineGroup") as? String,
              !g.contains("$("), !g.hasPrefix(".") else { return nil }
        return g
    }()
    private static let defaults = group.flatMap { UserDefaults(suiteName: $0) }

    static func read<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        defaults?.data(forKey: key.rawValue).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    static func write<T: Encodable>(_ value: T, _ key: Key) {
        guard let defaults, let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key.rawValue)
        WidgetCenter.shared.reloadTimelines(ofKind: key.rawValue)
    }

    // MARK: Pedidos de foco

    private static let request = "local.luis.baseline.foco" as CFString

    /// Muda o foco de fora da barra e avisa a barra, se ela estiver aberta.
    static func changeFocus(_ change: (inout FocusState) -> Void) {
        var s = read(FocusState.self, .focus) ?? FocusState()
        change(&s)
        write(s, .focus)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(request), nil, nil, true)
    }

    nonisolated(unsafe) private static var handler: (@MainActor () -> Void)?

    static func onFocusRequest(_ action: @escaping @MainActor () -> Void) {
        handler = action
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                MainActor.assumeIsolated { Shared.handler?() }
            }
        }, request, nil, .deliverImmediately)
    }
}

struct FocusState: Codable, Equatable {
    var end: Date?
    var paused: Double?
    var total = 3000.0

    func running(at now: Date) -> Bool { end.map { $0 > now } ?? false }

    func left(at now: Date) -> Double {
        if let end { return max(0, end.timeIntervalSince(now)) }
        return paused ?? total
    }

    mutating func toggle(now: Date = Date()) {
        if let end, end > now {
            paused = end.timeIntervalSince(now)
            self.end = nil
        } else {
            end = now.addingTimeInterval(end == nil ? paused ?? total : total)
            paused = nil
        }
    }

    mutating func start(minutes: Int, now: Date = Date()) {
        total = Double(minutes) * 60
        end = now.addingTimeInterval(total)
        paused = nil
    }

    mutating func reset() {
        end = nil
        paused = nil
    }
}

struct ClockChoice: Codable, Equatable {
    var style = "auto"
    var skip = 0
    var tint = "azul"

    func face(on date: Date) -> ClockFace { ClockFace(rawValue: style) ?? .ofDay(date, skip: skip) }
}

struct CityWeather: Codable {
    let city: String
    let unit: String
    let weather: Weather
    let saved: Date
}
