import NimbusCore
import Observation
import SwiftUI

/// Lo que se ve en cada instante. Los tiempos los marca NotchPresenter; la vista solo pinta.
@MainActor @Observable final class NoticeViewState {
    var notice: Notice
    var isOut = false
    var showsText = false
    var eyes = EyePose.dots
    var eyesClosed = false
    var isHovering = false
    @ObservationIgnored var onActivate: () -> Void = {}
    @ObservationIgnored var onDismiss: () -> Void = {}

    init(notice: Notice) { self.notice = notice }
}

struct NoticeView: View {
    let state: NoticeViewState
    let notch: CGSize

    private var height: Double { notch.height + NotchGeometry.bodyHeight }

    var body: some View {
        let width = NotchGeometry.width
        ZStack(alignment: .top) {
            NotchShape(width: state.isOut ? width : notch.width, height: state.isOut ? height : notch.height, radius: state.isOut ? 22 : 12)
                .fill(.black)
                .overlay { edge }
            ZStack(alignment: .topLeading) {
                Eyes(pose: state.eyes, closed: state.eyesClosed)
                    .frame(width: 92, height: height + 10)
                Text(state.notice.side)
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.72))
                    .frame(width: width - 20, height: notch.height, alignment: .trailing)
                    .opacity(state.showsText ? 1 : 0)
                message
                closeButton
            }
            .frame(width: width, height: height, alignment: .topLeading)
            // Con el negro, que crece y encoge: los ojos no se ven nunca fuera de él.
            .clipShape(NotchShape(width: state.isOut ? width : notch.width, height: state.isOut ? height : notch.height, radius: state.isOut ? 22 : 12))
            .opacity(state.isOut ? 1 : 0)
        }
        .contentShape(NotchShape(width: state.isOut ? width : notch.width, height: state.isOut ? height : notch.height, radius: 22))
        .gesture(DragGesture(minimumDistance: 8).onEnded { if $0.translation.height < -18 { state.onDismiss() } })
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    private var edge: some View {
        NotchShape(width: NotchGeometry.width, height: height, radius: 22)
            .stroke(.white.opacity(0.16), lineWidth: 1)
            .mask(
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.3), .init(color: .black, location: 0.75)], startPoint: .top, endPoint: .bottom)
                    .frame(height: height)
                    .frame(maxHeight: .infinity, alignment: .top)
            )
            .opacity(state.isOut && state.showsText ? 1 : 0)
    }

    private var message: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                // Cortar por el medio conserva la hora del final ("... se entrega a las 23:59").
                Text(state.notice.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).truncationMode(.middle)
                Text(state.notice.detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Cerrar") { state.onDismiss() }
            Spacer(minLength: 0)
            if let title = state.notice.actionTitle {
                Button { state.onActivate() } label: {
                    Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.black)
                        .padding(.horizontal, 12).frame(height: 26)
                        .background(.white, in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
        .frame(height: 36)
        .padding(.leading, 92).padding(.trailing, 18).padding(.top, notch.height + 4)
        .frame(width: NotchGeometry.width)
        .opacity(state.showsText ? 1 : 0)
        .allowsHitTesting(state.isOut)
    }

    /// Arriba a la izquierda, en la franja de la muesca: no tapa los ojos ni el texto.
    private var closeButton: some View {
        Button { state.onDismiss() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(.white.opacity(0.22), in: Circle())
                .contentShape(Circle().inset(by: -5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cerrar aviso")
        .padding(.leading, 14)
        .frame(height: notch.height)
        .opacity(state.isHovering && state.isOut ? 1 : 0)
        .allowsHitTesting(state.isHovering && state.isOut)
    }
}
