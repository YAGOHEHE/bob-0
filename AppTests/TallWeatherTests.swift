import CoreGraphics
import Testing

// La colocación de Tiempo en vertical: el borde como día, las dos mitades, la lluvia, los letreros y la frase.

private let day = DayHalves(sunrise: 517, sunset: 1092, night: 1092...1956)

@Test func edgeRunsFromSunriseToSunsetByLength() {
    #expect(DayEdge.point(0) == CGPoint(x: 95, y: 942))
    #expect(abs(DayEdge.point(1).x - 739) < 0.01 && abs(DayEdge.point(1).y - 942) < 0.01)
    #expect(abs(DayEdge.point(0.5).x - 417) < 0.5 && abs(DayEdge.point(0.5).y - 212) < 0.5)
    // El punto de las 15:30 de `30-tiempo`.
    let physics = DayEdge.point(day.fraction(930, in: .day))
    #expect(abs(physics.x - 713) < 3 && abs(physics.y - 436) < 6)
}

@Test func fingerFindsTheClosestPointAlsoOnTheSides() {
    #expect(abs(DayEdge.fraction(near: DayEdge.point(0.1)) - 0.1) < 0.002)
    // En el lado, lo que manda es la altura.
    #expect(DayEdge.fraction(near: CGPoint(x: 30, y: 900)) < DayEdge.fraction(near: CGPoint(x: 30, y: 700)))
    #expect(DayEdge.fraction(near: CGPoint(x: 800, y: 1000)) > 0.999)
}

@Test func eveningBelongsToTheNight() {
    #expect(day.half(at: 1092) == .day && day.half(at: 1093) == .night && day.half(at: 1600) == .night)
    #expect(day.range(now: 785) == 517...1956)
    #expect(day.minute(0, in: .night) == 1093 && day.minute(1, in: .night) == 1955)
}

/// Un dedo que pasa por esos puntos.
private func drag(_ halves: DayHalves, from start: DayHalves.Grip, _ points: [CGPoint]) -> DayHalves.Grip {
    points.reduce(start) { halves.drag(from: $0, to: $1) }
}

@Test func draggingBelowSunsetGoesToTheNightAndComesBack() {
    let sun = DayHalves.Grip(half: .day, fraction: 0.97)
    // Al final del borde aún es de día; más abajo sale la luna por el otro pie.
    #expect(drag(day, from: sun, [CGPoint(x: 745, y: 950)]) == .init(half: .day, fraction: 1))
    let night = drag(day, from: sun, [CGPoint(x: 745, y: 950), CGPoint(x: 745, y: 975)])
    #expect(night.half == .night && night.fraction == 0)
    // Mientras el dedo siga abajo a la derecha, la luna espera; si vuelve a subir por ahí, vuelve el sol.
    #expect(drag(day, from: night, [CGPoint(x: 760, y: 1010), CGPoint(x: 700, y: 960)]) == night)
    let back = drag(day, from: night, [CGPoint(x: 739, y: 900)])
    #expect(back.half == .day && back.fraction > 0.95 && back.crossed == nil)
    // Yendo por debajo hasta el otro lado la coge, sin volver a pasar, y sube con ella.
    let along = drag(day, from: night, [CGPoint(x: 500, y: 1000), CGPoint(x: 300, y: 1000), CGPoint(x: 95, y: 1000)])
    #expect(along.half == .night && along.fraction < 0.01)
    let up = drag(day, from: along, [CGPoint(x: 95, y: 900), CGPoint(x: 95, y: 700)])
    #expect(up.half == .night && up.fraction > 0.1)
    // Y bajando otra vez por ahí se vuelve a la puesta.
    let again = drag(day, from: up, [CGPoint(x: 95, y: 930), CGPoint(x: 95, y: 980)])
    #expect(again.half == .day && again.fraction == 1)
}

@Test func draggingAcrossTheFaceAlsoChangesHalf() {
    let over = drag(day, from: .init(half: .day, fraction: 0.97), [CGPoint(x: 600, y: 900), CGPoint(x: 300, y: 900)])
    #expect(over.half == .night && over.fraction < 0.1)
    // Antes de amanecer no hay otra noche: se queda en el extremo.
    let stuck = drag(day, from: .init(half: .day, fraction: 0.02), [CGPoint(x: 95, y: 980), CGPoint(x: 95, y: 1000)])
    #expect(stuck.half == .day && stuck.fraction == 0)
    // Por arriba no se salta de mitad.
    #expect(day.drag(from: .init(half: .day, fraction: 0.8), to: CGPoint(x: 100, y: 600)).half == .day)
}

@Test func earlyMorningHasYesterdaysNightFirst() {
    let early = DayHalves(sunrise: 517, sunset: 1092, night: -348...517)
    #expect(early.half(at: 20) == .night && early.range(now: 20) == -348...1092)
    #expect(drag(early, from: .init(half: .night, fraction: 0.95), [CGPoint(x: 739, y: 980)]).half == .day)
}

@Test func rainIsCutAtTheEndOfTheEdge() {
    let spells: [ClosedRange<Double>] = [1020...1200]
    #expect(day.rain(spells, in: .day, from: 785) == [day.fraction(1020, in: .day)...1])
    #expect(day.rainStart(spells, in: .day, after: 785) == 1020)
    // Si ya llueve no se anuncia, y lo azul empieza donde está el sol.
    #expect(day.rainStart(spells, in: .day, after: 1040) == nil)
    #expect(day.rain(spells, in: .day, from: 1040).first?.lowerBound == day.fraction(1040, in: .day))
}

private func labels(taken: [CGRect] = []) -> DayLabels { DayLabels(margins: 20...814, heights: 118...944, taken: taken) }

@Test func labelsGoOutWhenThereIsRoom() throws {
    var spots = labels()
    // Física: sube por la cúpula hasta que quedan 140 hasta el margen (a 20 de la derecha, y 310).
    let physicsSpot = spots.place(dot: CGPoint(x: 713, y: 436), width: 135)
    let physics = try #require(physicsSpot)
    #expect(physics.isOutside && physics.rect.maxX == 814 && abs(physics.rect.minY - 310) < 2)
    // En el lado recto no cabe fuera: dentro, a 20 del punto.
    let trainingSpot = spots.place(dot: CGPoint(x: 739, y: 906), width: 270)
    let training = try #require(trainingSpot)
    #expect(!training.isOutside && training.rect.maxX == 719 && training.rect.midY == 906)
}

@Test func labelShortensOrGivesUpBesideTheHeadline() throws {
    var spots = labels(taken: [CGRect(x: 134, y: 880, width: 420, height: 50)])
    let shortSpot = spots.place(dot: CGPoint(x: 739, y: 906), width: 270)
    let short = try #require(shortSpot)
    #expect(short.rect.width < 270 && short.rect.minX >= 560)
    var full = labels(taken: [CGRect(x: 134, y: 880, width: 500, height: 50)])
    let none = full.place(dot: CGPoint(x: 739, y: 906), width: 270)
    #expect(none == nil)
}

@Test func headlineSplitsInTwoEvenLines() {
    let measure: (String) -> CGFloat = { CGFloat($0.count) * 28 }
    #expect(TallHeadline.split("Llueve al salir de Física", width: 560, measure: measure) == ["Llueve al salir", "de Física"])
    #expect(TallHeadline.split("Mañana no llueve", width: 560, measure: measure) == ["Mañana", "no llueve"])
    #expect(TallHeadline.split("Llueve hasta las\u{a0}20:00", width: 560, measure: measure) == ["Llueve hasta", "las\u{a0}20:00"])
    #expect(TallHeadline.split("Sol", width: 560, measure: measure) == ["Sol"])
}
