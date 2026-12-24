import NimbusWeather
import SwiftUI

extension Sky {
    /// De noche solo cambian el despejado y los claros.
    func symbol(isDay: Bool?) -> String {
        switch self {
        case .clear: isDay == false ? "moon.stars.fill" : "sun.max.fill"
        case .partlyCloudy: isDay == false ? "cloud.moon.fill" : "cloud.sun.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .storm: "cloud.bolt.rain.fill"
        }
    }
}

/// «12°». Pasar por Int quita el «-0°».
func degrees(_ t: Double) -> String { "\(Int(t.rounded()))°" }

/// El tiempo de ahora con su cita. La licencia pide el enlace junto a los datos: esta pieza no se parte.
struct WeatherLine: View {
    let weather: WeatherState
    var now: Date
    var calendar: Calendar

    var body: some View {
        if let place = weather.place {
            VStack(alignment: .leading, spacing: 3) {
                if let f = weather.forecast, f.isFresh(now: now), let c = f.conditions(at: now) {
                    HStack(spacing: 6) {
                        if let sky = c.sky { Image(systemName: sky.symbol(isDay: c.isDay)).accessibilityHidden(true) }
                        Text(headline(place, c)).fontWeight(.semibold)
                        if let range = range(f) { Text(range).foregroundStyle(Palette.secondary) }
                    }
                    .accessibilityElement(children: .combine)
                    // Con la última lectura fallida se dice de cuándo es lo que se ve.
                    if weather.problem != nil { Text("\(f.readAt(now: now, calendar: calendar)).").font(.caption).foregroundStyle(Palette.secondary) }
                    credit
                } else {
                    Text(missing(place)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.system(.callout, design: .rounded))
        }
    }

    private func missing(_ place: WeatherPlace) -> String {
        guard let old = weather.forecast else { return weather.problem?.errorDescription ?? "Aún no he leído el tiempo de \(place.name)." }
        return "\(weather.problem?.errorDescription ?? "El tiempo de \(place.name) está sin actualizar.") \(old.readAt(now: now, calendar: calendar))."
    }
    private func headline(_ place: WeatherPlace, _ c: Conditions) -> String {
        [place.name, c.temperature.map(degrees), c.sky?.label.lowercased()].compactMap { $0 }.joined(separator: ", ")
    }
    private func range(_ f: Forecast) -> String? {
        guard let day = f.today(now: now), let high = day.high, let low = day.low else { return nil }
        return "Máx. \(degrees(high)), mín. \(degrees(low))"
    }
    private var credit: some View {
        HStack(spacing: 4) {
            Link(WeatherCredit.text, destination: WeatherCredit.url)
            Text("·").accessibilityHidden(true)
            Link(WeatherCredit.licence, destination: WeatherCredit.licenceURL)
        }
        // El color del texto taparía el de los enlaces.
        .font(.caption).foregroundStyle(Palette.link)
        .help(WeatherCredit.changes)
    }
}
