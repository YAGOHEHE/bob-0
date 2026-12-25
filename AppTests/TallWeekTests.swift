import CoreGraphics
import NimbusCore
import Testing

private typealias Cases = TallWeekRenderCases

/// La colocación de Semana en vertical, contra las medidas de las fotos. Sin ventanas.
@MainActor @Suite struct TallWeekTests {
    private func layout(_ week: WeekBoard, proposing: Bool? = nil, button: Bool = true, notice: Bool = false, chosen: Int? = nil,
                        width: CGFloat = 834, extra: CGFloat = 0) -> TallWeekLayout {
        var input = TallWeekLayout.Input()
        input.width = width
        input.extra = extra
        input.days = week.days
        input.nextMonday = week.nextMonday
        input.isProposing = proposing ?? week.isProposing
        input.hasButton = button
        input.hasNotice = notice
        input.chosen = chosen
        return TallWeekLayout(input)
    }

    private var normal: WeekBoard { Cases.model(Cases.snapshot()).week }

    private func caps(_ layout: TallWeekLayout, _ day: Int) -> [TallWeekLayout.Cap] { layout.caps.filter { $0.day == day } }

    @Test func laDeLaFoto10() {
        let l = layout(normal)
        #expect(l.cima == 204)
        #expect(caps(l, 2).map(\.rect) == [CGRect(x: 136, y: 446, width: 331, height: 132), CGRect(x: 483, y: 446, width: 331, height: 132)])
        #expect(caps(l, 3).first?.rect.minY == 602)
        #expect(caps(l, 4).map(\.rect.minY) == [810, 810])
        #expect(caps(l, 5).first?.rect == CGRect(x: 136, y: 940, width: 678, height: 66))
        #expect(l.resolves.map(\.rect) == [CGRect(x: 550, y: 728, width: 264, height: 60)])
        // Lo pasado, 456 de ancho cuando son dos.
        #expect(caps(l, 0).first?.rect == CGRect(x: 136, y: 44, width: 456, height: 68))
        #expect(caps(l, 1).first?.rect.width == 456)
        #expect(l.scrollTop == nil && l.bottom <= 1084.5)
    }

    @Test func lunesYPropuesta() {
        let monday = Cases.monday().week
        #expect(layout(monday).cima == 112)
        #expect(layout(monday, proposing: true).cima == 204)
        // Con la tarjeta, lo pasado baja a 222.
        #expect(caps(layout(normal, proposing: true), 0).first?.rect.width == 222)
    }

    @Test func conMuchoCedenYSeJuntanSabadoYDomingo() {
        let loaded = layout(Cases.model(Cases.loaded()).week)
        #expect(loaded.resolves.count == 2 && loaded.scrollTop == nil)
        #expect(caps(loaded, 2).first?.rect.height == 116)
        #expect(loaded.labels.first { $0.day == 6 }?.isOnBody == true)

        let full = layout(Cases.model(Cases.fullToday()).week)
        #expect(full.resolves.filter { $0.day == 2 }.map(\.rect.width) == [210, 210])
        #expect(caps(full, 2).first?.rect.height == 98)
        // La que queda sola, a lo ancho y en una línea.
        #expect(caps(full, 2).last?.rect.width == 678 && caps(full, 2).last?.rect.height == 60)
        #expect(full.scrollTop == nil)
    }

    @Test func nadaSePisaSinChoqueYTodoSePuedeTocar() {
        let boards = [normal, Cases.monday().week, Cases.model(Cases.loaded()).week, Cases.model(Cases.fullToday()).week,
                      Cases.model(Cases.crowded()).week, Cases.sundayBoard()]
        for week in boards {
            for chosen in [nil, 3, 5] as [Int?] {
                for width in [834, 870] as [CGFloat] {
                    let l = layout(week, chosen: chosen, width: width)
                    let free = l.caps.filter { $0.item?.clashes != true }
                    for (i, a) in free.enumerated() {
                        #expect(a.rect.height >= 56 && a.rect.width >= 70, "\(a.id) \(a.rect)")
                        #expect(a.rect.maxX <= width - 19.5 && a.rect.minX >= 14)
                        for b in free.dropFirst(i + 1) { #expect(a.rect.intersection(b.rect).isEmpty, "\(a.id) pisa \(b.id)") }
                        for r in l.resolves { #expect(a.rect.intersection(r.rect).isEmpty, "\(a.id) pisa Resolver") }
                    }
                    #expect(l.resolves.allSatisfy { $0.rect.height >= 44 })
                }
            }
        }
    }

    @Test func masDeOchoYNoCabe() {
        let l = layout(Cases.model(Cases.crowded()).week)
        #expect(l.mores.first { $0.day == 2 }?.ids.isEmpty == false)
        #expect(caps(l, 2).filter { $0.item?.isAllDay == false }.count == 7 - caps(l, 2).filter { $0.item?.isAllDay == true }.count)
        // La cabeza no se mueve: se desliza lo de debajo.
        #expect(l.scrollTop != nil && l.cima == 204)
    }

    @Test func elDiaElegidoCreceYLosDemasCeden() {
        let l = layout(normal, chosen: 3)
        #expect(caps(l, 3).filter { $0.item?.clashes == false }.allSatisfy { $0.rect.height == 132 })
        #expect(caps(l, 2).allSatisfy { $0.rect.height == 60 })
    }

    @Test func domingo() {
        let l = layout(Cases.sundayBoard(), button: true)
        #expect(l.cima == 516)
        #expect(caps(l, 6).first?.rect.height == 156)
        #expect(caps(l, 7).map(\.rect) == [CGRect(x: 136, y: 960, width: 331, height: 118)])
        #expect(caps(l, 1).first?.rect.width == 678)
    }

    @Test func conSitioDeSobraBaja() {
        let l = layout(normal, extra: 60)
        #expect(l.cima == 264 && caps(l, 0).first?.rect.minY == 44)
    }

    @Test func cabeEnLosDemasIPad() {
        // El mini y el 13, en las medidas del dibujo.
        for (width, extra) in [(CGFloat(834), CGFloat(76)), (895, 0)] {
            for week in [normal, Cases.monday().week, Cases.model(Cases.loaded()).week, Cases.model(Cases.fullToday()).week, Cases.sundayBoard()] {
                let l = layout(week, width: width, extra: extra)
                #expect(l.scrollTop == nil && l.bottom <= 1084.5 + extra)
                #expect(l.caps.allSatisfy { $0.rect.maxX <= width - 19.5 && $0.rect.minX >= 14 })
            }
        }
    }
}
