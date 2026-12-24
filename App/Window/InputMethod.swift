import AppKit
import Carbon
import SwiftUI

/// Chino, japonés, coreano: las teclas componen un texto a medias que no es del campo hasta que se confirma.
@MainActor enum InputMethod {
    /// Se cambia en las pruebas.
    static var isActive: () -> Bool = {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return false }
        return composes(Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String)
    }

    /// Las distribuciones de teclado escriben letra a letra; lo demás son métodos de entrada.
    nonisolated static func composes(_ id: String) -> Bool { !id.isEmpty && !id.hasPrefix("com.apple.keylayout.") }
}

/// Dice si en el campo con el foco hay texto a medias. SwiftUI no lo pasa a la variable, y el rótulo quedaría debajo.
private struct ComposingWatcher: ViewModifier {
    @Binding var isComposing: Bool
    var isFocused: Bool
    var ink: Color

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: NSText.didChangeNotification)) { check($0) }
            .onReceive(NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)) { check($0) }
            .onChange(of: isFocused) { _, isFocused in if !isFocused { isComposing = false } }
    }

    private func check(_ note: Notification) {
        guard isFocused, let editor = note.object as? NSTextView, editor.window?.firstResponder === editor else { return }
        let now = editor.hasMarkedText()
        // De serie va en blanco sobre amarillo cuando el Mac está en oscuro, y los campos claros no lo están: tinta del campo y subrayado.
        let style: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(ink), .underlineStyle: NSUnderlineStyle.single.rawValue]
        editor.markedTextAttributes = style
        if now, let storage = editor.textStorage, NSMaxRange(editor.markedRange()) <= storage.length {
            storage.removeAttribute(.backgroundColor, range: editor.markedRange())
            storage.addAttributes(style, range: editor.markedRange())
        }
        if now != isComposing { isComposing = now }
    }
}

extension View {
    func watchesComposing(_ isComposing: Binding<Bool>, isFocused: Bool, ink: Color) -> some View {
        modifier(ComposingWatcher(isComposing: isComposing, isFocused: isFocused, ink: ink))
    }
}
