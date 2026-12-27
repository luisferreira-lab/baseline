import Foundation

struct Weather: Codable, Equatable {
    var temperature: Double
    var code: Int
    var isDay: Bool
    /// Próximas horas, uma por item. Opcional porque leituras salvas antes da 1.2 não têm.
    var hours: [Hour]?

    struct Hour: Codable, Equatable { let hour: Int; let temperature: Double; let code: Int; let isDay: Bool }

    var symbol: String { Self.symbol(code, isDay) }

    static func symbol(_ code: Int, _ isDay: Bool) -> String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67, 80...82: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    static func degrees(_ celsius: Double, _ unit: String) -> String {
        "\(Int((unit == "f" ? celsius * 9 / 5 + 32 : celsius).rounded()))°"
    }
}
