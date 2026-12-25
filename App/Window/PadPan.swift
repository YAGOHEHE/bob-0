import SwiftUI

#if os(iOS)
/// El dedo que se desliza por el escenario del iPad. De UIKit, porque el de SwiftUI no sabe ceder: o deja que se pulse el botón
/// en el que empezó el dedo, o no deja deslizar las listas. Este mira hacia dónde va el dedo antes de empezar; si es suyo, lo que hubiera debajo se suelta.
struct PadPan: UIGestureRecognizerRepresentable {
    /// Dónde empezó y lo que se ha movido al arrancar.
    var begins: (CGPoint, CGSize) -> Bool
    var moved: (CGSize) -> Void
    /// Nil: el sistema se ha quedado con el gesto.
    var ended: ((start: CGPoint, translation: CGSize)?) -> Void

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var pan: PadPan?
        var start = CGPoint.zero

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let recognizer = recognizer as? UIPanGestureRecognizer, let view = recognizer.view, let pan else { return false }
            let t = recognizer.translation(in: view), here = recognizer.location(in: view)
            start = CGPoint(x: here.x - t.x, y: here.y - t.y)
            return pan.begins(start, CGSize(width: t.x, height: t.y))
        }

        /// Hoy en pantalla partida se desliza y, tirando desde arriba, vuelve a leer: las dos cosas.
        func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other.view is UIScrollView
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        context.coordinator.pan = self
        return recognizer
    }

    func updateUIGestureRecognizer(_: UIPanGestureRecognizer, context: Context) { context.coordinator.pan = self }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let t = recognizer.translation(in: recognizer.view), translation = CGSize(width: t.x, height: t.y)
        switch recognizer.state {
        case .began, .changed: moved(translation)
        case .ended: ended((context.coordinator.start, translation))
        case .cancelled, .failed: ended(nil)
        default: break
        }
    }
}
#endif
