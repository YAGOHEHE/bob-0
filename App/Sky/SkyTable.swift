// Generado a partir de la tabla de cielo.js: qué foto y qué revelado lleva cada clima a cada hora, y la luz.
import NimbusWeather

extension SkyTable {
    /// Dónde cae la luz en la foto, para encuadrar hacia ella en ventanas estrechas.
    static let sunX: [String: Double] = ["claros-ocaso": 0.76, "claros-alba": 0.06, "claros-dorada": 0.87, "despejado-ocaso": 0.79, "despejado-dorada": 0.83, "despejado-alba": 0.12, "claros-noche": 0.85, "nublado-ocaso": 0.63, "nublado-alba": 0.37, "lluvia-ocaso": 0.93, "tormenta-ocaso": 0.97, "tormenta-alba": 0.03, "niebla-ocaso": 0.8, "niebla-alba": 0.2]
    /// Cuánto se repiten como siluetas los árboles de la propia foto.
    static let trees: [String: Double] = ["niebla-noche": 0.0, "niebla-ocaso": 0.6]
    /// El amanecer de estos climas es su atardecer visto en un espejo.
    static let mirrors: [String: String] = ["nublado-alba": "nublado-ocaso", "tormenta-alba": "tormenta-ocaso", "niebla-alba": "niebla-ocaso", "nieve-alba": "nieve-ocaso"]
    /// Luz detrás del texto a partir de la cual se lee la tinta oscura.
    static let darkInkThreshold = 0.205

    static let light: [SkyHour: SkyLight] = [
        .dia: [.luz: 0.1, .luzR: 0.35, .luzCol: [1.0, 0.97, 0.9], .bruma: [0.33, 0.39, 0.49], .brumaAlto: 0.05, .solI: 9.0, .disco: 0.0, .solR: 0.02, .solCol: [1.0, 0.97, 0.9], .halo: 0.55, .haloCol: [0.96, 0.98, 1.0], .filtro: 0.58, .hz: 0.1, .estrellas: 0.0, .ciudad: 0.0, .vel: 0.016, .lluvia: 0.0, .nieve: 0.0, .cortina: 0.0, .bancos: 0.0, .rayos: 0.0, .luzLuna: 0.0, .texto: 0.1],
        .dorada: [.luz: 0.4, .luzR: 0.4, .luzCol: [1.0, 0.74, 0.42], .bruma: [0.42, 0.33, 0.25], .brumaAlto: 0.05, .solI: 7.0, .disco: 0.0, .solR: 0.021, .solCol: [1.0, 0.86, 0.56], .halo: 0.5, .haloCol: [1.0, 0.74, 0.4], .filtro: 0.52, .hz: 0.12, .estrellas: 0.0, .ciudad: 0.0, .vel: 0.016, .lluvia: 0.0, .nieve: 0.0, .cortina: 0.0, .bancos: 0.0, .rayos: 0.0, .luzLuna: 0.0, .texto: 0.1],
        .ocaso: [.luz: 0.5, .luzR: 0.38, .luzCol: [1.0, 0.5, 0.22], .bruma: [0.22, 0.15, 0.15], .brumaAlto: 0.035, .solI: 5.0, .disco: 0.45, .solR: 0.024, .solCol: [1.0, 0.6, 0.25], .halo: 0.34, .haloCol: [1.0, 0.5, 0.2], .filtro: 0.66, .hz: 0.15, .estrellas: 0.0, .ciudad: 0.0, .vel: 0.016, .lluvia: 0.0, .nieve: 0.0, .cortina: 0.0, .bancos: 0.0, .rayos: 0.0, .luzLuna: 0.0, .texto: 0.1],
        .alba: [.luz: 0.5, .luzR: 0.38, .luzCol: [1.0, 0.58, 0.4], .bruma: [0.24, 0.2, 0.22], .brumaAlto: 0.04, .solI: 5.0, .disco: 0.45, .solR: 0.024, .solCol: [1.0, 0.68, 0.42], .halo: 0.32, .haloCol: [1.0, 0.58, 0.36], .filtro: 0.66, .hz: 0.15, .estrellas: 0.0, .ciudad: 0.0, .vel: 0.016, .lluvia: 0.0, .nieve: 0.0, .cortina: 0.0, .bancos: 0.0, .rayos: 0.0, .luzLuna: 0.0, .texto: 0.1],
        .azul: [.luz: 0.3, .luzR: 0.5, .luzCol: [0.9, 0.5, 0.4], .bruma: [0.055, 0.06, 0.1], .brumaAlto: 0.05, .solI: 0.0, .disco: 1.0, .solR: 0.025, .solCol: [1.0, 0.6, 0.3], .halo: 0.0, .haloCol: [1.0, 0.5, 0.3], .filtro: 0.9, .hz: 0.15, .estrellas: 0.25, .ciudad: 0.5, .vel: 0.016, .lluvia: 0.0, .nieve: 0.0, .cortina: 0.0, .bancos: 0.0, .rayos: 0.0, .luzLuna: 0.5, .texto: 0.1],
        .noche: [.luz: 0.0, .luzR: 0.3, .luzCol: [0.7, 0.8, 1.0], .bruma: [0.012, 0.016, 0.028], .brumaAlto: 0.05, .solI: 0.0, .disco: 1.0, .solR: 0.025, .solCol: [1.0, 0.6, 0.3], .halo: 0.0, .haloCol: [0.4, 0.5, 0.8], .filtro: 1.0, .hz: 0.1, .estrellas: 1.0, .ciudad: 1.0, .vel: 0.016, .lluvia: 0.0, .nieve: 0.0, .cortina: 0.0, .bancos: 0.0, .rayos: 0.0, .luzLuna: 1.6, .texto: 0.1],
    ]

    static func climate(_ sky: Sky) -> SkyClimate {
        switch sky {
        case .clear: despejado
        case .partlyCloudy: claros
        case .cloudy: nublado
        case .rain: lluvia
        case .storm: tormenta
        case .fog: niebla
        case .snow: nieve
        }
    }

    private static let despejado = SkyClimate(
        hours: [
            .dia: SkyGrade("despejado-dia", [0.44, 0.68, 0.9], [0.8, 1.1, 1.36], [1.06, 1.12, -3.0, 3.0]),
            .dorada: SkyGrade("despejado-dorada", [0.18, 0.26, 0.38], [0.6, 0.44, 0.28], [1.25, 1.15, -3.0, 3.0]),
            .ocaso: SkyGrade("despejado-ocaso", [0.15, 0.2, 0.34], [0.56, 0.33, 0.23], [1.25, 1.15, -3.0, 3.0]),
            .alba: SkyGrade("despejado-alba", [0.22, 0.32, 0.45], [0.64, 0.47, 0.37], [1.15, 0.9, -3.0, 3.0]),
            .azul: SkyGrade("despejado-ocaso", [0.03, 0.06, 0.16], [0.2, 0.14, 0.18], [1.1, 1.1, -3.0, 3.0]),
            .noche: SkyGrade("despejado-dia", [0.022, 0.036, 0.054], [0.055, 0.07, 0.09], [1.0, 0.7, -3.0, 3.0]),
        ],
        common: [:],
        perHour: [
            .dia: [.bruma: [0.42, 0.53, 0.68], .halo: 0.9, .hz: 0.06, .brumaAlto: 0.1, .filtro: 0.72],
            .dorada: [.bruma: [0.42, 0.29, 0.18], .filtro: 0.44, .luz: 0.25],
            .ocaso: [.filtro: 0.57],
            .alba: [.filtro: 0.57],
        ],
        moon: nil, moonThroughCloud: nil)

    private static let claros = SkyClimate(
        hours: [
            .dia: SkyGrade("claros-dia", [0.84, 0.97, 1.08], [0.92, 1.0, 1.07], [1.15, 1.08, 0.2, 8.0]),
            .dorada: SkyGrade("claros-dorada", [0.33, 0.37, 0.45], [0.66, 0.5, 0.34], [1.3, 1.15, -0.32, 5.0]),
            .ocaso: SkyGrade("claros-ocaso", [0.42, 0.37, 0.47], [0.84, 0.54, 0.36], [1.35, 1.35, 0.3, 5.0]),
            .alba: SkyGrade("claros-alba", [0.36, 0.36, 0.45], [0.76, 0.52, 0.46], [1.3, 1.25, 0.1, 5.0]),
            .azul: SkyGrade("claros-ocaso", [0.075, 0.1, 0.2], [0.24, 0.17, 0.2], [1.15, 0.9, 0.3, 5.0]),
            .noche: SkyGrade("claros-noche", [0.055, 0.072, 0.112], [0.03, 0.038, 0.058], [1.5, 0.7, 0.05, 5.0]),
        ],
        common: [:],
        perHour: [
            .dia: [.bruma: [0.4, 0.5, 0.63], .brumaAlto: 0.045, .filtro: 0.53],
            .dorada: [.filtro: 0.32, .solI: 12.0, .halo: 0.55],
            .alba: [.filtro: 0.57],
        ],
        moon: nil, moonThroughCloud: nil)

    private static let nublado = SkyClimate(
        hours: [
            .dia: SkyGrade("nublado-dia", [0.284, 0.296, 0.316], [0.287, 0.296, 0.31], [1.45, 0.7, 3.0, 4.0]),
            .dorada: SkyGrade("nublado-dia", [0.206, 0.211, 0.228], [0.238, 0.216, 0.191], [1.4, 0.7, 3.0, 4.0]),
            .ocaso: SkyGrade("nublado-ocaso", [0.178, 0.19, 0.24], [0.262, 0.207, 0.182], [1.45, 1.05, 3.0, 4.0]),
            .alba: SkyGrade("nublado-alba", [0.184, 0.2, 0.248], [0.25, 0.206, 0.198], [1.45, 0.95, 3.0, 4.0]),
            .azul: SkyGrade("nublado-noche", [0.15, 0.185, 0.278], [0.166, 0.183, 0.25], [1.3, 0.7, 3.0, 4.0]),
            .noche: SkyGrade("nublado-noche", [0.081, 0.102, 0.147], [0.102, 0.102, 0.122], [1.5, 0.7, 3.0, 4.0]),
        ],
        common: [.solI: 0.0, .halo: 0.05, .estrellas: 0.0, .filtro: 0.72],
        perHour: [
            .dia: [.bruma: [0.3, 0.325, 0.36], .filtro: 0.68],
            .dorada: [.luz: 0.75, .luzR: 0.3, .filtro: 0.6],
            .ocaso: [.luz: 0.6, .luzR: 0.26, .bruma: [0.17, 0.12, 0.115]],
            .alba: [.luz: 0.5, .luzR: 0.26, .bruma: [0.17, 0.135, 0.14]],
        ],
        moon: 0.5, moonThroughCloud: 0.7)

    private static let lluvia = SkyClimate(
        hours: [
            .dia: SkyGrade("lluvia", [0.72, 0.734, 0.77], [0.72, 0.734, 0.763], [1.18, 0.6, 3.0, 4.0]),
            .dorada: SkyGrade("lluvia", [0.576, 0.576, 0.605], [0.648, 0.605, 0.569], [1.18, 0.6, 3.0, 4.0]),
            .ocaso: SkyGrade("lluvia-ocaso", [0.142, 0.155, 0.19], [0.196, 0.176, 0.172], [1.42, 0.52, 3.0, 4.0]),
            .alba: SkyGrade("lluvia-alba", [0.144, 0.153, 0.175], [0.169, 0.153, 0.153], [1.7, 0.75, 3.0, 4.0]),
            .azul: SkyGrade("lluvia-noche", [0.37, 0.46, 0.67], [0.42, 0.46, 0.62], [1.4, 0.3, 3.0, 4.0]),
            .noche: SkyGrade("lluvia-noche", [0.3, 0.355, 0.47], [0.375, 0.352, 0.41], [1.55, 0.3, 3.0, 4.0]),
        ],
        common: [.solI: 0.0, .halo: 0.02, .estrellas: 0.0, .lluvia: 1.0, .cortina: 1.0, .brumaAlto: 0.08, .filtro: 1.0, .ciudad: 0.0],
        perHour: [
            .dia: [.bruma: [0.17, 0.19, 0.215], .filtro: 0.95],
            .dorada: [.bruma: [0.2, 0.18, 0.17], .luz: 0.85, .luzR: 0.27, .filtro: 0.7],
            .ocaso: [.bruma: [0.13, 0.11, 0.115], .luz: 0.5, .luzR: 0.28, .cortina: 0.65],
            .alba: [.bruma: [0.12, 0.11, 0.13], .luz: 0.45, .luzR: 0.25, .cortina: 0.7],
            .noche: [.ciudad: 0.45],
        ],
        moon: 0.18, moonThroughCloud: 0.0)

    private static let tormenta = SkyClimate(
        hours: [
            .dia: SkyGrade("tormenta", [0.38, 0.388, 0.407], [0.38, 0.388, 0.403], [1.4, 0.7, 3.0, 4.0]),
            .dorada: SkyGrade("tormenta", [0.304, 0.304, 0.319], [0.342, 0.319, 0.3], [1.4, 0.7, 3.0, 4.0]),
            .ocaso: SkyGrade("tormenta-ocaso", [0.171, 0.183, 0.224], [0.232, 0.19, 0.174], [1.6, 0.66, 3.0, 4.0]),
            .alba: SkyGrade("tormenta-alba", [0.18, 0.197, 0.239], [0.232, 0.198, 0.194], [1.55, 0.64, 3.0, 4.0]),
            .azul: SkyGrade("tormenta-noche", [0.7, 0.89, 1.3], [0.85, 0.89, 1.15], [1.5, 0.5, 3.0, 4.0]),
            .noche: SkyGrade("tormenta-noche", [0.8, 0.95, 1.26], [1.06, 0.94, 1.0], [1.7, 0.7, 3.0, 4.0]),
        ],
        common: [.solI: 0.0, .halo: 0.0, .estrellas: 0.0, .lluvia: 0.8, .cortina: 0.7, .brumaAlto: 0.07, .filtro: 1.0, .rayos: 1.0, .vel: 0.021],
        perHour: [
            .dia: [.bruma: [0.085, 0.1, 0.12]],
            .dorada: [.bruma: [0.13, 0.1, 0.08], .luz: 1.0, .luzR: 0.26],
            .ocaso: [.bruma: [0.08, 0.055, 0.06], .luz: 0.4, .luzR: 0.24, .cortina: 0.5],
            .alba: [.bruma: [0.08, 0.07, 0.085], .luz: 0.4, .luzR: 0.24, .cortina: 0.5],
            .noche: [.ciudad: 0.5],
        ],
        moon: 0.14, moonThroughCloud: 0.0)

    private static let niebla = SkyClimate(
        hours: [
            .dia: SkyGrade("niebla", [0.98, 1.0, 1.02], [1.04, 1.06, 1.09], [1.12, 0.28, -3.0, 4.0]),
            .dorada: SkyGrade("niebla", [0.92, 0.88, 0.84], [1.1, 0.93, 0.74], [1.12, 0.28, -3.0, 4.0]),
            .ocaso: SkyGrade("niebla-ocaso", [0.367, 0.384, 0.457], [0.498, 0.396, 0.351], [1.15, 1.1, -3.0, 4.0]),
            .alba: SkyGrade("niebla-alba", [0.376, 0.396, 0.465], [0.482, 0.4, 0.392], [1.15, 1.0, -3.0, 4.0]),
            .azul: SkyGrade("niebla-ocaso", [0.15, 0.186, 0.275], [0.172, 0.18, 0.245], [1.15, 0.55, -3.0, 4.0]),
            .noche: SkyGrade("niebla-noche", [0.131, 0.155, 0.21], [0.155, 0.155, 0.185], [1.15, 0.25, -3.0, 4.0]),
        ],
        common: [.estrellas: 0.0, .bancos: 1.0, .brumaAlto: 0.03, .solI: 1.0, .disco: 1.0, .solR: 0.029, .halo: 0.16, .vel: 0.006, .filtro: 0.95, .luz: 0.5, .luzR: 0.3, .hz: 0.15, .texto: 0.195],
        perHour: [
            .dia: [.bruma: [0.68, 0.705, 0.735], .solCol: [1.0, 0.96, 0.87], .solI: 2.2, .filtro: 1.0, .luz: 0.42, .luzR: 0.34, .luzCol: [1.0, 0.93, 0.78], .texto: 0.6],
            .dorada: [.bruma: [0.7, 0.6, 0.48], .solI: 1.7, .filtro: 1.0, .luz: 0.45, .texto: 0.52],
            .ocaso: [.luz: 0.3, .luzR: 0.26, .bruma: [0.24, 0.18, 0.16]],
            .alba: [.luz: 0.3, .luzR: 0.2, .bruma: [0.24, 0.19, 0.19], .halo: 0.3],
            .azul: [.bruma: [0.085, 0.092, 0.128], .brumaAlto: 0.05],
            .noche: [.ciudad: 0.4, .bruma: [0.058, 0.066, 0.088], .brumaAlto: 0.055, .luz: 0.0],
        ],
        moon: 0.16, moonThroughCloud: 0.0)

    private static let nieve = SkyClimate(
        hours: [
            .dia: SkyGrade("nieve-dia", [1.32, 1.38, 1.46], [1.31, 1.38, 1.49], [0.9, 0.55, 3.0, 4.0]),
            .dorada: SkyGrade("nieve-dia", [0.786, 0.803, 0.868], [0.901, 0.819, 0.753], [1.0, 0.6, 3.0, 4.0]),
            .ocaso: SkyGrade("nieve-ocaso", [0.258, 0.266, 0.335], [0.318, 0.28, 0.272], [1.25, 0.9, 3.0, 4.0]),
            .alba: SkyGrade("nieve-alba", [0.258, 0.271, 0.335], [0.314, 0.282, 0.281], [1.25, 0.85, 3.0, 4.0]),
            .azul: SkyGrade("nieve-noche", [0.42, 0.53, 0.77], [0.46, 0.53, 0.74], [1.1, 0.35, 3.0, 4.0]),
            .noche: SkyGrade("nieve-noche", [0.36, 0.45, 0.63], [0.42, 0.445, 0.555], [1.4, 0.3, 3.0, 4.0]),
        ],
        common: [.solI: 0.0, .halo: 0.05, .estrellas: 0.0, .nieve: 1.0, .brumaAlto: 0.1, .filtro: 1.0, .luz: 0.35, .texto: 0.17],
        perHour: [
            .dia: [.bruma: [0.7, 0.775, 0.87], .filtro: 1.0, .luz: 0.28, .luzCol: [1.0, 0.95, 0.84], .texto: 0.6],
            .dorada: [.bruma: [0.66, 0.58, 0.52], .filtro: 1.0, .luz: 0.4, .texto: 0.52],
            .ocaso: [.bruma: [0.26, 0.175, 0.17], .luz: 0.5, .luzR: 0.36],
            .alba: [.bruma: [0.26, 0.185, 0.195], .luz: 0.5, .luzR: 0.36, .texto: 0.182],
            .noche: [.luz: 0.0],
        ],
        moon: 0.13, moonThroughCloud: 0.0)
}
