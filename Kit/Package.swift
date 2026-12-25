// swift-tools-version: 6.0
import PackageDescription

// NimbusCore: datos y reglas, sin red ni interfaz. NimbusGoogle: permisos y lectura de Google.
// NimbusAI: preguntas a la IA que la persona conecte (Claude o MiniMax).
// NimbusWeather: el tiempo de Open-Meteo para la ciudad elegida o la ubicación del Mac.
let package = Package(
    name: "NimbusKit",
    defaultLocalization: "es",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "NimbusCore", targets: ["NimbusCore"]),
        .library(name: "NimbusGoogle", targets: ["NimbusGoogle"]),
        .library(name: "NimbusAI", targets: ["NimbusAI"]),
        .library(name: "NimbusWeather", targets: ["NimbusWeather"]),
    ],
    targets: [
        .target(name: "NimbusCore"),
        .target(name: "NimbusGoogle", dependencies: ["NimbusCore"]),
        .target(name: "NimbusAI", dependencies: ["NimbusCore"]),
        .target(name: "NimbusWeather", dependencies: ["NimbusCore"]),
        .testTarget(name: "NimbusCoreTests", dependencies: ["NimbusCore"]),
        .testTarget(name: "NimbusGoogleTests", dependencies: ["NimbusGoogle"], resources: [.copy("Fixtures")]),
        .testTarget(name: "NimbusAITests", dependencies: ["NimbusAI"]),
        .testTarget(name: "NimbusWeatherTests", dependencies: ["NimbusWeather"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageModes: [.v5]
)
