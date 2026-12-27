import SwiftUI

/// Desenhos dos widgets do macOS. Ficam fora da extensão para o app também conseguir mostrá-los nos testes.
enum CardStyle {
    static let background = LinearGradient(colors: [Color(red: 0.10, green: 0.17, blue: 0.21), Color(red: 0.05, green: 0.09, blue: 0.12)],
                                           startPoint: .top, endPoint: .bottom)
    static let quiet = Color.white.opacity(0.65)
    static let blue = Color(red: 0.42, green: 0.76, blue: 1)
}

struct ClockCard: View {
    let date: Date
    let choice: ClockChoice

    var body: some View {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            choice.face(on: date).view(c.hour ?? 0, c.minute ?? 0, ClockFace.color(choice.tint))
                .frame(width: ClockFace.width, height: 34)
                .scaleEffect(1.4)
                .frame(width: ClockFace.width * 1.4, height: 48)
            VStack(spacing: 1) {
                Text(date.formatted(.dateTime.weekday(.wide).locale(Lang.locale))).font(.system(size: 14, weight: .bold))
                Text(date.formatted(.dateTime.day().month(.wide).locale(Lang.locale))).font(.system(size: 12)).foregroundStyle(CardStyle.quiet)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FocusCard<Action: View>: View {
    let state: FocusState
    let date: Date
    @ViewBuilder let action: Action

    var body: some View {
        let left = state.left(at: date), running = state.running(at: date)
        VStack(alignment: .leading, spacing: 4) {
            Text(state.end != nil && !running ? tr("Foco concluído", "Focus done") : tr("Foco", "Focus"))
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(CardStyle.quiet)
            Group {
                if running, let end = state.end {
                    Text(timerInterval: date...end, countsDown: true)
                } else {
                    Text(String(format: "%02d:%02d", Int(left.rounded(.up)) / 60, Int(left.rounded(.up)) % 60))
                }
            }
            .font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            action.font(.system(size: 16, weight: .bold)).foregroundStyle(.black.opacity(0.8))
                .frame(width: 42, height: 42).background(CardStyle.blue, in: Circle())
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct WeatherCard: View {
    let city: CityWeather?

    var body: some View {
        if let city {
            let hours = city.weather.hours ?? []
            VStack(alignment: .leading, spacing: 2) {
                Text(city.city).font(.system(size: 13, weight: .semibold)).foregroundStyle(CardStyle.quiet).lineLimit(1)
                HStack(spacing: 8) {
                    Text(Weather.degrees(city.weather.temperature, city.unit)).font(.system(size: 36, weight: .bold, design: .rounded))
                    Image(systemName: city.weather.symbol).symbolRenderingMode(.multicolor).font(.system(size: 24))
                }
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    ForEach(Array(stride(from: 3, to: min(hours.count, 13), by: 3)), id: \.self) { i in
                        VStack(spacing: 2) {
                            Text(String(format: "%02dh", hours[i].hour)).font(.system(size: 9)).foregroundStyle(CardStyle.quiet)
                            Image(systemName: Weather.symbol(hours[i].code, hours[i].isDay)).symbolRenderingMode(.multicolor)
                                .font(.system(size: 12)).frame(height: 15)
                            Text(Weather.degrees(hours[i].temperature, city.unit)).font(.system(size: 11, weight: .bold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            Text(tr("Escolha a cidade no clima da barra.", "Choose a city in the strip's weather widget."))
                .font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
