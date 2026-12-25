#if os(macOS)
import AppKit
import Carbon
#else
import UIKit
#endif
import SwiftUI

#if os(macOS)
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
#else

/// Lo mismo en el iPad, con `UITextInput.markedTextRange`.
@MainActor enum InputMethod {
    /// Se cambia en las pruebas. El idioma del teclado del campo con el foco o, sin campo, el del último que hubo.
    static var isActive: () -> Bool = {
        if let language = focused?.textInputMode?.primaryLanguage { lastLanguage = language }
        return composes(language: lastLanguage)
    }
    private static var lastLanguage = ""

    /// Hay texto a medias en el campo con el foco: enviar ahora lo mandaría sin confirmar.
    static var isComposing: Bool { (focused as? UITextInput)?.markedTextRange != nil }

    /// Da por bueno lo que está a medias.
    static func confirm() {
        let field = focused
        (field as? UITextInput)?.unmarkText()
        // El subrayado se quedaba puesto, como si no se hubiera confirmado: se vuelve a dibujar.
        if let paper = field as? UITextView {
            paper.textStorage.edited(.editedAttributes, range: NSRange(location: 0, length: paper.textStorage.length), changeInLength: 0)
        } else if let line = field as? UITextField {
            let cursor = line.selectedTextRange
            line.text = line.text
            line.selectedTextRange = cursor
        }
    }

    static var focused: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(UIResponder.noteFirstResponder), to: nil, from: nil, for: nil)
        return found
    }
    fileprivate static weak var found: UIResponder?
}

private extension UIResponder {
    /// Sin destino, la acción llega a quien tiene el foco.
    @objc func noteFirstResponder() { InputMethod.found = self }
}

private struct ComposingWatcher: ViewModifier {
    @Binding var isComposing: Bool
    var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidChangeNotification)) { _ in check() }
            .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidChangeNotification)) { _ in check() }
            .onChange(of: isFocused) { _, isFocused in if !isFocused { isComposing = false } }
            // Confirmar sin cambiar las letras no avisa: mientras haya algo a medias, se vuelve a mirar.
            .task(id: isComposing) {
                while isComposing, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(120))
                    check()
                }
            }
    }

    private func check() {
        guard isFocused else { return }
        let now = InputMethod.isComposing
        if now != isComposing { isComposing = now }
    }
}

extension View {
    /// `ink` solo hace falta en el Mac: en el iPad el subrayado de lo que está a medias ya toma el tinte del campo.
    func watchesComposing(_ isComposing: Binding<Bool>, isFocused: Bool, ink: Color) -> some View {
        modifier(ComposingWatcher(isComposing: isComposing, isFocused: isFocused))
    }
}
#endif

extension InputMethod {
    /// Chino, japonés y coreano, por el idioma del teclado («ja-JP», «zh-Hans»…).
    nonisolated static func composes(language: String) -> Bool {
        ["zh", "yue", "ja", "ko"].contains(String(language.prefix { $0 != "-" && $0 != "_" }))
    }
}
