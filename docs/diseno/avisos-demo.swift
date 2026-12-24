// Avisos que salen de la muesca, con los ojos del agente a la izquierda. Demo: datos inventados, no se conecta a nada.
// Uso: avisos [--solo 1..9] [--todos] [--fotos carpeta] [--prueba] [--logica] [--vigila horas]
import SwiftUI
import AppKit

// MARK: Ojos. Los mismos dos puntos de la barra, girados. Un ojo es un trazo de punta redonda: sin largo es un punto; con largo, un párpado.
struct Cara: Equatable {
  var giro = 0.0, sep = 21.0, grueso = 12.0, largo = 0.0, curva = 0.0, mx = 0.0, my = 0.0
  static let dosPuntos = Cara(giro: 90, sep: 13, grueso: 8)
  static let mira = Cara()
  static let contento = Cara(grueso: 3.8, largo: 5.4, curva: 4.6)
  static let pequena = Cara(sep: 14, grueso: 8)
  static let apurado = Cara(sep: 22, grueso: 13)
  static let dormido = Cara(grueso: 3.4, largo: 5)
  static let bajo = Cara(sep: 20, grueso: 10, my: 3)
  func hacia(_ x: Double, _ y: Double = 0) -> Cara { var c = self; c.mx = x; c.my += y; return c }
}
struct Ojo: Shape {
  var grueso: Double, largo: Double, curva: Double
  var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
    get { .init(grueso, .init(largo, curva)) } set { grueso = newValue.first; largo = newValue.second.first; curva = newValue.second.second } }
  func path(in r: CGRect) -> Path {
    var p = Path(); let a = max(largo, 0.01)
    p.move(to: .init(x: r.midX - a, y: r.midY + curva / 2)); p.addCurve(to: .init(x: r.midX + a, y: r.midY + curva / 2), control1: .init(x: r.midX - a * 0.72, y: r.midY - curva * 0.86), control2: .init(x: r.midX + a * 0.72, y: r.midY - curva * 0.86))
    return p.strokedPath(.init(lineWidth: max(grueso, 0.5), lineCap: .round)) }
}
struct Ojos: View {
  let c: Cara, cerrado: Bool
  var body: some View {
    ZStack { ForEach([-1.0, 1.0], id: \.self) { l in
      Ojo(grueso: c.grueso, largo: c.largo, curva: c.curva).fill(.white).frame(width: 18, height: 18).scaleEffect(y: cerrado ? 0.12 : 1).rotationEffect(.degrees(-c.giro)).offset(x: l * c.sep / 2) } }
      .rotationEffect(.degrees(c.giro)).offset(x: c.mx, y: c.my).accessibilityHidden(true) }
}

// MARK: Forma de la muesca, con las esquinas de arriba hacia fuera
struct Muesca: Shape {
  var ancho: Double, alto: Double, radio: Double
  var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
    get { .init(ancho, .init(alto, radio)) } set { ancho = newValue.first; alto = newValue.second.first; radio = newValue.second.second } }
  func path(in r: CGRect) -> Path {
    let a = r.midX - ancho / 2, b = r.midX + ancho / 2, t = 6.0, q = min(radio, alto / 2); var p = Path()
    p.move(to: .init(x: a - t, y: 0)); p.addQuadCurve(to: .init(x: a, y: t), control: .init(x: a, y: 0)); p.addLine(to: .init(x: a, y: alto - q))
    p.addQuadCurve(to: .init(x: a + q, y: alto), control: .init(x: a, y: alto)); p.addLine(to: .init(x: b - q, y: alto)); p.addQuadCurve(to: .init(x: b, y: alto - q), control: .init(x: b, y: alto))
    p.addLine(to: .init(x: b, y: t)); p.addQuadCurve(to: .init(x: b + t, y: 0), control: .init(x: b, y: 0)); p.closeSubpath(); return p }
}

// MARK: Qué dice cada aviso
struct Aviso { var cara: Cara, mirada: (Double, Double), titulo: String, detalle: String, lado: String, boton: String?, alPulsar: (Cara, String, String)? = nil, envia = false, saluda = false, lee = 0, luego = "" }
let AVISOS: [Aviso] = [
  .init(cara: .mira, mirada: (5, 1), titulo: "García propone el jueves a las 16:00", detalle: "Tienes ese hueco libre.", lado: "Correo", boton: "Ver", alPulsar: (.contento, "Abierto", "La respuesta está preparada.")),
  .init(cara: .mira, mirada: (0, 0), titulo: "Respuesta a García", detalle: "Se envía enseguida.", lado: "5 s", boton: "Deshacer", alPulsar: (.mira, "No se ha enviado", "Sigue en Borradores."), envia: true),
  .init(cara: .apurado, mirada: (5, -4), titulo: "Sal en 10 minutos", detalle: "Física empieza a las 15:30.", lado: "15:10", boton: nil),
  .init(cara: .mira, mirada: (5, 1), titulo: "Cálculo se entrega a las 23:59", detalle: "Te quedan unas 2 h de trabajo.", lado: "Hoy", boton: "Reservar", alPulsar: (.contento, "Reservado", "De 18:00 a 20:00.")),
  .init(cara: .mira, mirada: (5, 1), titulo: "Te cabe la lección 14", detalle: "Son unos 35 min y estás libre.", lado: "Coursera", boton: "Empezar", alPulsar: (.contento, "Empezamos", "Hasta las 17:35.")),
  .init(cara: .bajo, mirada: (2, 1), titulo: "La respuesta no ha salido", detalle: "Sin conexión. Está guardada.", lado: "Parado", boton: "Reintentar", alPulsar: (.mira, "Vuelvo a probar", "Te aviso cuando salga.")),
  .init(cara: .mira, mirada: (0, 0), titulo: "Cuánto tiempo", detalle: "Me pongo al día.", lado: "", boton: nil, alPulsar: (.contento, "Abierto", "Te lo he ordenado por urgencia."), saluda: true, lee: 38, luego: "2 correos te esperan y Cálculo es mañana."),
  .init(cara: .mira, mirada: (0, 0), titulo: "Buenos días", detalle: "Hoy tienes 3 cosas. La primera, a las 10:00.", lado: "", boton: nil, saluda: true),
  .init(cara: .mira, mirada: (0, 0), titulo: "Hola de nuevo", detalle: "Solo un correo te necesita, el de García.", lado: "", boton: nil, saluda: true),
]

// MARK: Cuándo saludar. Una sola pregunta: cuánto hace que no estabas. Función pura, para poder probarla.
enum Saludo: Equatable { case cuantoTiempo, buenos(String), holaDeNuevo }
func saludo(ultimaVez a: Date, ahora b: Date, minimo: TimeInterval = 4 * 3600, cal: Calendar = .current) -> Saludo? {
  let fuera = b.timeIntervalSince(a); guard fuera >= minimo else { return nil }
  if fuera >= 3 * 86400 { return .cuantoTiempo }
  // El día empieza a las 5:00: quien se acuesta a la 1:00 y vuelve a las 9:00 estrena día.
  if cal.isDate(a.addingTimeInterval(-5 * 3600), inSameDayAs: b.addingTimeInterval(-5 * 3600)) { return .holaDeNuevo }
  let h = cal.component(.hour, from: b); return .buenos(h >= 5 && h < 14 ? "Buenos días" : h >= 14 && h < 21 ? "Buenas tardes" : "Buenas noches")
}
// Guarda la última vez que tocaste el Mac y avisa cuando vuelves. No mira qué haces: solo los segundos desde la última tecla o movimiento.
@MainActor final class Regreso {
  var ultima: Date, minimo: TimeInterval, inactivo: () -> TimeInterval, bloqueado: () -> Bool, guarda: (Date) -> Void, saluda: (Saludo) -> Void
  init(ultima: Date, minimo: TimeInterval, inactivo: @escaping () -> TimeInterval, bloqueado: @escaping () -> Bool, guarda: @escaping (Date) -> Void, saluda: @escaping (Saludo) -> Void) { self.ultima = ultima; self.minimo = minimo; self.inactivo = inactivo; self.bloqueado = bloqueado; self.guarda = guarda; self.saluda = saluda }
  // Se llama cada pocos segundos y al despertar o desbloquear. Con la pantalla bloqueada no cuenta: escribir la contraseña no es haber entrado.
  func mira(_ ahora: Date = Date()) {
    guard !bloqueado() else { return }
    // Solo cuenta un toque de los últimos 30 s, y se mide de toque a toque. Así no engañan ni los milisegundos de la medida ni un despertar sin nadie delante.
    let q = inactivo(), toque = ahora.addingTimeInterval(-q); guard q < 30, toque > ultima else { return }
    let s = saludo(ultimaVez: ultima, ahora: toque, minimo: minimo); ultima = toque; guarda(toque); if let s { saluda(s) } }
}

// MARK: Estado y tiempos
@MainActor final class Modelo: ObservableObject {
  @Published var fuera = false
  @Published var texto = false
  @Published var a = AVISOS[0]
  @Published var cara = Cara.dosPuntos
  @Published var cerrado = false
  @Published var p = 0.0
  @Published var hilo = false
  @Published var pulsado = false
  @Published var chico = false
  var encima: () -> Bool = { false }, margen = 12.0, reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  var foto: (String) -> Void = { _ in }, ventana: (Bool) -> Void = { _ in }, cuando: (Int) -> Void = { _ in }
  func espera(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
  func anima(_ x: Animation, _ f: () -> Void) { reduce ? withAnimation(.easeOut(duration: 0.15), f) : withAnimation(x, f) }
  let muelle = Animation.spring(response: 0.42, dampingFraction: 0.76), ojos = Animation.spring(response: 0.34, dampingFraction: 0.68)
  func pestanea() async { guard !reduce else { return }; withAnimation(.easeIn(duration: 0.07)) { cerrado = true }; await espera(0.1); withAnimation(.easeOut(duration: 0.12)) { cerrado = false } }
  func di(_ s: String) { NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.medium.rawValue]) }
  // Con el puntero encima, el aviso no se va, pero como mucho 12 s más: puede que el puntero se quedara ahí sin nadie.
  func aguanta(_ s: Double) async { var q = s; while q > 0 && !pulsado { await espera(0.05); if encima() && margen > 0 { margen -= 0.05 } else { q -= 0.05 } } }

  func muestra(_ x: Aviso, _ n: Int) async {
    a = x; margen = 12; cara = .dosPuntos; p = 0; hilo = x.envia; pulsado = false; cerrado = false
    chico = false; ventana(true); await espera(0.03); anima(muelle) { fuera = true }; await espera(0.16)
    // El saludo empieza dormido: abre los ojos, parpadea dos veces y entonces habla.
    if x.saluda { anima(ojos) { cara = .dormido }; await espera(0.75); anima(ojos) { cara = .mira }; await espera(0.3); await pestanea(); await espera(0.14) }
    anima(ojos) { cara = x.cara }; withAnimation(.easeOut(duration: 0.2)) { texto = true }
    di("\(x.titulo). \(x.detalle)")
    await espera(0.55); await pestanea()
    if x.envia { await envia(n) } else if x.saluda {
      if x.lee > 0 { hilo = false; anima(muelle) { hilo = true }; let t0 = Date()
        while true { let q = min(1, Date().timeIntervalSince(t0) / 2.2); p = q; a.lado = "\(Int(q * Double(x.lee))) de \(x.lee)"; if !cerrado { cara = Cara.mira.hacia(-4 + 9 * q, 4) }; if q >= 1 { break }; await espera(1.0 / 30) }
        foto("\(n)-leyendo"); await espera(0.25); anima(muelle) { hilo = false }
        withAnimation(.easeOut(duration: 0.2)) { a.detalle = x.luego; a.lado = ""; a.boton = "Ver" }; di(x.luego) }
      anima(ojos) { cara = .contento }; await espera(0.6); foto("\(n)-saludo"); cuando(n); await aguanta(1.1)
      if !pulsado { anima(ojos) { cara = x.lee > 0 ? Cara.mira.hacia(5, 1) : .mira }; await espera(0.35); await pestanea(); await aguanta(2.2) }
    } else {
      anima(ojos) { cara = x.cara.hacia(x.mirada.0, x.mirada.1) }; await espera(0.45); foto("\(n)-aviso"); cuando(n); if x.lado == "Coursera" { await aguanta(1.4); pulsado = x.boton != nil }; await aguanta(1.3)
      if !pulsado { anima(ojos) { cara = x.cara }; await espera(0.3); await pestanea(); await aguanta(1.4) }
    }
    if pulsado, let r = x.alPulsar { hilo = false; anima(ojos) { cara = r.0 }; withAnimation(.easeOut(duration: 0.15)) { a = Aviso(cara: r.0, mirada: (0, 0), titulo: r.1, detalle: r.2, lado: "", boton: nil) }; di("\(r.1). \(r.2)"); await espera(1.5)
      if x.lado == "Coursera" { await enMarcha(n); return } }
    withAnimation(.easeOut(duration: 0.12)) { texto = false }; anima(ojos) { cara = .dosPuntos }; await espera(0.1)
    anima(.spring(response: 0.36, dampingFraction: 0.9)) { fuera = false }; await espera(0.45); ventana(false); await espera(0.15)
  }
  // Forma pequeña: lo que sigue en marcha. Ojos a la izquierda, tiempo e hilo a la derecha. La sesión va acelerada en la demo.
  func enMarcha(_ n: Int) async {
    p = 0; a.lado = "35 min"; withAnimation(.easeOut(duration: 0.1)) { texto = false }
    anima(muelle) { chico = true; cara = .pequena }; await espera(0.2); withAnimation(.easeOut(duration: 0.2)) { texto = true }
    for i in 0..<5 { await espera(0.8); a.lado = "\(34 - i) min"; withAnimation(.linear(duration: 0.3)) { p = Double(i + 1) / 35 }; if i == 1 { await pestanea() }; if i == 2 { foto("\(n)-marcha") } }
    withAnimation(.easeOut(duration: 0.12)) { texto = false }; anima(.spring(response: 0.36, dampingFraction: 0.9)) { fuera = false; cara = .dosPuntos }; await espera(0.45); ventana(false); chico = false
  }
  // Los ojos siguen la punta del hilo. Cinco segundos se cuentan de verdad; lo que tarda el envío, no.
  func envia(_ n: Int) async {
    let t0 = Date(); var hechas = 0; cuando(n)
    while !pulsado { let s = Date().timeIntervalSince(t0); if s >= 6.4 { break }
      p = s < 5 ? s / 5 * 0.7 : 0.7 + (s - 5) / 1.4 * 0.25; a.lado = s < 5 ? "\(Int((5 - s).rounded(.up))) s" : "Enviando"
      if s >= 5, a.boton != nil { withAnimation(.easeOut(duration: 0.15)) { a.boton = nil; a.detalle = "Ya no se puede deshacer." } }
      if !cerrado { cara = Cara.mira.hacia(-4 + 9 * p, 4) }
      if (s > 2 && hechas == 0) || (s > 5.6 && hechas == 1) { hechas += 1; foto("\(n)-envio\(hechas)") }
      await espera(1.0 / 30) }
    guard !pulsado else { return }
    withAnimation(.easeOut(duration: 0.2)) { p = 1; a.lado = "Hecho"; a.titulo = "Respuesta enviada"; a.detalle = "Está en Enviados." }
    anima(ojos) { cara = .contento }; di("Respuesta enviada"); await espera(0.7); foto("\(n)-envio3"); await espera(1.2)
  }
}

// MARK: El hilo entre dos puntos
struct Hilo: View { let p: Double, punta: Double, grueso: Double
  var body: some View { GeometryReader { g in let w = g.size.width - punta
    ZStack(alignment: .leading) {
      Capsule().fill(.white.opacity(0.28)).frame(width: w, height: grueso).offset(x: punta / 2)
      Capsule().fill(.white).frame(width: max(grueso, w * p), height: grueso).offset(x: punta / 2)
      Circle().fill(.white).frame(width: punta, height: punta); Circle().fill(.white).frame(width: punta, height: punta).offset(x: w)
    }.frame(height: punta) }.frame(height: punta) } }

// MARK: Vista
struct Vista: View {
  @ObservedObject var m: Modelo; let muesca: CGSize
  static let ancho = 420.0, cuerpo = 54.0, ala = 68.0
  var ancho: Double { m.chico ? muesca.width + 2 * Self.ala : Self.ancho }
  var alto: Double { m.chico ? muesca.height : muesca.height + Self.cuerpo + (m.hilo ? 12 : 0) }
  var body: some View {
    ZStack(alignment: .top) {
      Muesca(ancho: m.fuera ? ancho : muesca.width, alto: m.fuera ? alto : muesca.height, radio: m.fuera && !m.chico ? 22 : 12).fill(.black)
        .overlay { Muesca(ancho: ancho, alto: alto, radio: m.chico ? 12 : 22).stroke(.white.opacity(0.16), lineWidth: 1).mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.3), .init(color: .black, location: 0.75)], startPoint: .top, endPoint: .bottom).frame(height: alto).frame(maxHeight: .infinity, alignment: .top)).opacity(m.fuera && m.texto ? 1 : 0) }
      ZStack(alignment: .topLeading) {
        Ojos(c: m.cara, cerrado: m.cerrado).frame(width: m.chico ? Self.ala : 92, height: m.chico ? alto : alto + 10)
        Text(m.a.lado).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.72))
          .frame(width: ancho - 20, height: muesca.height, alignment: .trailing).opacity(m.texto && !m.chico ? 1 : 0)
        if m.chico { VStack(alignment: .trailing, spacing: 3) {
          Text(m.a.lado).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white).fixedSize()
          Hilo(p: m.p, punta: 5, grueso: 2).frame(width: 48)
        }.frame(width: ancho - 12, height: muesca.height, alignment: .trailing).opacity(m.texto ? 1 : 0).accessibilityElement().accessibilityLabel("Lección 14").accessibilityValue("Quedan \(m.a.lado)") }
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
              Text(m.a.titulo).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
              Text(m.a.detalle).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
            }.lineLimit(1).accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let b = m.a.boton { Button { m.pulsado = true } label: { Text(b).font(.system(size: 12, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 12).frame(height: 26).background(.white, in: Capsule()).contentShape(Capsule()) }.buttonStyle(.plain).fixedSize() }
          }.frame(height: 36)
          if m.hilo { Hilo(p: m.p, punta: 7, grueso: 3).accessibilityElement().accessibilityLabel("Envío").accessibilityValue(m.a.lado) }
        }.padding(.leading, 92).padding(.trailing, 18).padding(.top, muesca.height + 4).frame(width: Self.ancho).opacity(m.texto && !m.chico ? 1 : 0).allowsHitTesting(!m.chico && m.fuera)
      }.frame(width: ancho, height: alto, alignment: .topLeading).clipped().opacity(m.fuera ? 1 : 0)
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }
}
final class Anfitrion: NSHostingView<Vista> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }

// MARK: Arranque
@main struct Demo { @MainActor static func main() {
  let args = CommandLine.arguments; func valor(_ k: String) -> String? { args.firstIndex(of: k).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
  let app = NSApplication.shared; app.setActivationPolicy(.accessory)
  let s = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main!
  let izq = s.auxiliaryTopLeftArea?.width ?? s.frame.width / 2 - 92, der = s.auxiliaryTopRightArea?.width ?? s.frame.width / 2 - 92
  let muesca = CGSize(width: s.frame.width - izq - der, height: max(s.safeAreaInsets.top, 32)), W = Vista.ancho + 24, H = 116.0
  let m = Modelo(), v = NSPanel(contentRect: .init(x: s.frame.minX + izq + muesca.width / 2 - W / 2, y: s.frame.maxY - H, width: W, height: H), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  v.isOpaque = false; v.backgroundColor = .clear; v.hasShadow = false; v.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
  v.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]; v.contentView = Anfitrion(rootView: Vista(m: m, muesca: muesca))
  // Se mira dónde está el puntero de verdad. Los avisos de entrar y salir se pierden si la ventana cambia de forma debajo de él.
  m.encima = { let r = NSEvent.mouseLocation, f = v.frame; return v.isVisible && abs(r.x - f.midX) < Vista.ancho / 2 && r.y > f.maxY - muesca.height - Vista.cuerpo }
  m.ventana = { $0 ? v.orderFrontRegardless() : v.orderOut(nil) }
  if let d = valor("--fotos") { m.foto = { n in let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-o", "-l", "\(v.windowNumber)", "\(d)/\(n).png"]; try? p.run()
    let q = Process(), f = v.frame; q.executableURL = p.executableURL; q.arguments = ["-x", "-R\(Int(f.minX)),0,\(Int(f.width)),\(Int(f.height))", "\(d)/real-\(n).png"]; try? q.run() } }
  let solo = valor("--solo").flatMap(Int.init), todos = args.contains("--todos")
  // Prueba de la lógica: sin ventanas ni esperas, con relojes inventados.
  if args.contains("--logica") { var mal = 0, cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Madrid")!
    func f(_ s: String) -> Date { let d = DateFormatter(); d.calendar = cal; d.timeZone = cal.timeZone; d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = "yyyy-MM-dd HH:mm"; return d.date(from: s)! }
    func dice(_ q: String, _ ok: Bool) { print(ok ? "bien" : "MAL ", q); if !ok { mal += 1 } }
    let casos: [(String, String, String, Saludo?)] = [
      ("10 min fuera", "2026-12-23 13:00", "2026-12-23 13:10", nil), ("3 h 59 min", "2026-12-23 09:00", "2026-12-23 12:59", nil), ("4 h justas", "2026-12-23 09:00", "2026-12-23 13:00", .holaDeNuevo),
      ("una noche", "2026-12-22 23:40", "2026-12-23 08:10", .buenos("Buenos días")), ("se acostó a la 1:00", "2026-12-23 01:00", "2026-12-23 09:00", .buenos("Buenos días")), ("cena fuera y vuelve a las 2:30", "2026-12-22 21:30", "2026-12-23 02:30", .holaDeNuevo), ("pasa la medianoche trabajando", "2026-12-22 23:50", "2026-12-23 00:20", nil),
      ("de ayer a esta tarde", "2026-12-22 20:00", "2026-12-23 16:00", .buenos("Buenas tardes")), ("de ayer a esta noche", "2026-12-22 20:00", "2026-12-23 22:00", .buenos("Buenas noches")), ("casi 3 días", "2026-12-20 10:00", "2026-12-23 09:59", .buenos("Buenos días")),
      ("3 días", "2026-12-20 10:00", "2026-12-23 10:00", .cuantoTiempo), ("seis semanas", "2026-11-10 10:00", "2026-12-23 23:00", .cuantoTiempo), ("cambio de hora, 24 h reales", "2026-10-24 10:00", "2026-10-25 09:00", .buenos("Buenos días")), ("reloj hacia atrás", "2026-12-23 12:00", "2026-12-23 09:00", nil)]
    for (q, a, b, r) in casos { let x = saludo(ultimaVez: f(a), ahora: f(b), cal: cal); dice("\(q): \(x.map { "\($0)" } ?? "no saluda")", x == r) }
    var quieto = 0.0, cerrado = false, salu: [Saludo] = [], disco: Date? = nil; let t0 = f("2026-12-17 10:00")
    let r = Regreso(ultima: t0, minimo: 4 * 3600, inactivo: { quieto }, bloqueado: { cerrado }, guarda: { disco = $0 }, saluda: { salu.append($0) })
    func tras(_ dias: Double, _ seg: Double) -> Date { t0.addingTimeInterval(dias * 86400 + seg) }
    r.mira(tras(0, 60)); dice("trabajando no saluda", salu.isEmpty)
    cerrado = true; r.mira(tras(6, 0)); dice("con la pantalla bloqueada no saluda, aunque escribas la contraseña", salu.isEmpty)
    cerrado = false; r.mira(tras(6, 4)); dice("al desbloquear saluda una vez", salu == [.cuantoTiempo])
    r.mira(tras(6, 9)); r.mira(tras(6, 60)); dice("y no lo repite", salu.count == 1)
    dice("la última vez queda guardada, para que valga tras apagar", disco == tras(6, 60))
    quieto = 5 * 3600; r.mira(tras(6, 60 + 18000)); dice("Mac encendido y nadie delante: no saluda a una silla vacía", salu.count == 1)
    for k in 0..<4000 { quieto = Double(k) * 5 - Double(k) * 0.000001; r.mira(tras(6, 60 + Double(k) * 5)) }; dice("5 h y media sin tocarlo, midiendo cada 5 s con error de milisegundos: nada", salu.count == 1)
    quieto = 300; r.mira(tras(7, 0)); dice("se despierta solo de noche, sin nadie: nada", salu.count == 1)
    quieto = 1; r.mira(tras(7, 5)); dice("al volver a tocarlo, sí", salu.count == 2)
    print(mal == 0 ? "todo bien" : "\(mal) mal"); exit(mal == 0 ? 0 : 1) }
  // Detección de verdad: espera a que vuelvas tras las horas indicadas (admite decimales) y saluda. No se queda instalado.
  if let h = valor("--vigila").flatMap(Double.init) { let K = "ultimaVez", d = UserDefaults(suiteName: "local.avisos.prueba")!
    let r = Regreso(ultima: d.object(forKey: K) as? Date ?? Date(), minimo: h * 3600, inactivo: { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) },
      bloqueado: { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }, guarda: { d.set($0, forKey: K) }) { s in
      let i: Int; switch s { case .cuantoTiempo: i = 6; case .buenos: i = 7; case .holaDeNuevo: i = 8 }
      var x = AVISOS[i]; if case .buenos(let t) = s { x.titulo = t }; print("saludo:", x.titulo); Task { @MainActor in await m.espera(1.2); await m.muestra(x, i + 1) } }
    Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in MainActor.assumeIsolated { r.mira() } }.tolerance = 1
    for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] { NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { r.mira() } } }
    print("inactivo ahora: \(Int(r.inactivo())) s, bloqueado: \(r.bloqueado())"); fflush(stdout); app.run() }
  // Autoprueba: pulsa los botones con clics sintéticos dentro de nuestra ventana y mira qué cambia.
  if args.contains("--prueba") { var mal = 0
    func clic(_ x: Double) { for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { v.sendEvent(NSEvent.mouseEvent(with: t, location: .init(x: x, y: H - muesca.height - 22), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: v.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!) } }
    func dice(_ q: String, _ ok: Bool) { print(ok ? "bien" : "MAL ", q); if !ok { mal += 1 } }
    Task { @MainActor in
      dice("antes de empezar no hay ventana", !v.isVisible)
      m.cuando = { n in Task { @MainActor in await m.espera(0.25); clic(60); await m.espera(0.1); dice("\(n): pulsar en los ojos no hace nada", !m.pulsado); clic(Vista.ancho - 40); await m.espera(0.15); dice("\(n): el botón responde", m.pulsado) } }
      await m.muestra(AVISOS[0], 1); dice("1: acaba en «\(m.a.titulo)»", m.a.titulo == "Abierto"); dice("la ventana se va al acabar", !v.isVisible)
      m.encima = { false }; let t = Date(); await m.muestra(AVISOS[1], 2); dice("2: acaba en «\(m.a.titulo)»", m.a.titulo == "No se ha enviado"); dice("2: deshacer corta la cuenta (\(String(format: "%.1f", Date().timeIntervalSince(t))) s)", Date().timeIntervalSince(t) < 5)
      m.cuando = { _ in }; m.encima = { true }; let u = Date(); Task { @MainActor in await m.espera(5.5); m.encima = { false } }
      await m.muestra(AVISOS[2], 3); dice("3: con el puntero encima no se va (\(String(format: "%.1f", Date().timeIntervalSince(u))) s)", Date().timeIntervalSince(u) > 7)
      m.encima = { true }; let w = Date(); await m.muestra(AVISOS[8], 9); dice("9: con el puntero olvidado encima acaba yéndose (\(String(format: "%.1f", Date().timeIntervalSince(w))) s)", Date().timeIntervalSince(w) < 22)
      dice("no roba el foco", !NSApp.isActive); print(mal == 0 ? "todo bien" : "\(mal) mal"); exit(mal == 0 ? 0 : 1) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 60) { print("tope"); exit(2) }; app.run() }
  Task { @MainActor in
    let orden: [Int] = solo.map { [$0 - 1] } ?? (todos ? [6, 7, 8, 0, 1, 2, 3, 4, 5] : [6, 0, 1])
    for i in orden where AVISOS.indices.contains(i) { let x = AVISOS[i]; await m.muestra(x, i + 1) }
    print("terminado"); exit(0) }
  DispatchQueue.main.asyncAfter(deadline: .now() + 90) { exit(2) }
  app.run()
} }
