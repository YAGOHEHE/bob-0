import AVFoundation
import SwiftUI

/// La cámara de atrás buscando un QR.
struct CodeScanner: UIViewRepresentable {
    var onCode: (String) -> Void

    func makeCoordinator() -> Reader { Reader() }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        context.coordinator.onCode = onCode
        view.layer.videoGravity = .resizeAspectFill
        view.layer.session = context.coordinator.session
        context.coordinator.start(view)
        return view
    }

    func updateUIView(_ view: Preview, context: Context) { context.coordinator.onCode = onCode }

    static func dismantleUIView(_ view: Preview, coordinator: Reader) { coordinator.stop() }

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        override var layer: AVCaptureVideoPreviewLayer { super.layer as! AVCaptureVideoPreviewLayer }
        var rotation: AVCaptureDevice.RotationCoordinator?
        override func layoutSubviews() {
            super.layoutSubviews()
            // El iPad se puede girar con la cámara puesta.
            if let angle = rotation?.videoRotationAngleForHorizonLevelPreview, layer.connection?.isVideoRotationAngleSupported(angle) == true {
                layer.connection?.videoRotationAngle = angle
            }
        }
    }

    final class Reader: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let session = AVCaptureSession()
        var onCode: (String) -> Void = { _ in }
        private let queue = DispatchQueue(label: "bob.camara")
        private var last: (text: String, at: Date)?

        func start(_ view: Preview) {
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) ?? .default(for: .video) else { return }
            view.rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: view.layer)
            queue.async { [self] in
                guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return }
                session.addInput(input)
                let output = AVCaptureMetadataOutput()
                guard session.canAddOutput(output) else { return }
                session.addOutput(output)
                output.setMetadataObjectsDelegate(self, queue: .main)
                if output.availableMetadataObjectTypes.contains(.qr) { output.metadataObjectTypes = [.qr] }
                session.startRunning()
                DispatchQueue.main.async { view.setNeedsLayout() }
            }
        }

        func stop() { queue.async { [session] in session.stopRunning() } }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
            // Llega muchas veces por segundo. El mismo se repite de vez en cuando: el archivo puede llegar después que el código.
            if let last, last.text == text, Date().timeIntervalSince(last.at) < 1 { return }
            last = (text, Date())
            onCode(text)
        }
    }
}
