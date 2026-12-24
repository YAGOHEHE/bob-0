import NimbusWeather

/// Cuánto se oscurece detrás de las letras. Medido sobre las imágenes de `--render` en siete climas y doce horas.
enum WeatherContrast {
    static func filter(_ sky: Sky?, dusk: Double, night: Double) -> Double {
        let base: Double = switch sky {
        case .rain, .fog, .storm: 0.17
        case .cloudy, .partlyCloudy: 0.24
        default: 0.2
        }
        return (base + 0.2 * dusk) * (1 - 0.7 * night)
    }
}
