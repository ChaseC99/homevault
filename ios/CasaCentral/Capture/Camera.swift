@preconcurrency import AVFoundation
import SwiftUI

/// Capture and session changes run on one serial queue. Only one shutter request is active at a time.
private final class CameraSession: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    let queue = DispatchQueue(label: "CasaCentral.camera")
    let output = AVCapturePhotoOutput()
    var device: AVCaptureDevice?
    private var completion: ((Result<Original, Error>) -> Void)?

    func configure() throws -> AVCaptureDevice {
        if let device { return device }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw InventoryError("Import photos from your photo library below.")
        }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output) else {
            throw InventoryError("Camera setup failed. Close the camera and try again.")
        }
        session.addInput(input)
        session.addOutput(output)
        self.device = device
        return device
    }

    func take(angle: CGFloat, completion: @escaping (Result<Original, Error>) -> Void) {
        queue.async { [self] in
            guard session.isRunning, let connection = output.connection(with: .video) else {
                completion(.failure(InventoryError("Camera interrupted. Try again.")))
                return
            }
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
            self.completion = completion
            output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?)
    {
        let result = Result {
            if let error { throw error }
            guard let data = photo.fileDataRepresentation() else { throw InventoryError("Retake the photo.") }
            return try Original(data)
        }
        finish(result)
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        if let error { finish(.failure(error)) }
    }

    private func finish(_ result: Result<Original, Error>) {
        queue.async { [self] in
            completion?(result)
            completion = nil
        }
    }
}

@MainActor @Observable final class Camera {
    private let engine = CameraSession()
    private var coordinator: AVCaptureDevice.RotationCoordinator?
    private var observation: NSKeyValueObservation?
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var device: AVCaptureDevice?
    var ready = false
    var denied = false
    var unavailable: String?
    var maximum: Double = 4
    var zoom: Double = 1

    func start() async {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-testInventory") {
                ready = true
                return
            }
        #endif
        guard AVCaptureDevice.default(for: .video) != nil else {
            unavailable = "Use Import to choose photos from your library."
            return
        }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            denied = true
            unavailable = "Allow camera access in Settings or import photos below."
            return
        }
        guard !Task.isCancelled else { return }
        denied = false
        unavailable = nil
        engine.queue.async { [engine] in
            do {
                let device = try engine.configure()
                engine.session.startRunning()
                DispatchQueue.main.async {
                    self.device = device
                    self.maximum = min(device.maxAvailableVideoZoomFactor, 8)
                    self.ready = true
                }
            } catch {
                DispatchQueue.main.async { self.unavailable = error.localizedDescription }
            }
        }
    }

    func attach(_ layer: AVCaptureVideoPreviewLayer) {
        guard let device else { return }
        previewLayer = layer
        layer.videoGravity = .resizeAspectFill
        layer.session = engine.session
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        self.coordinator = coordinator
        observation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) {
            [weak self] value, _ in
            let angle = value.videoRotationAngleForHorizonLevelPreview
            DispatchQueue.main.async {
                if let connection = self?.previewLayer?.connection, connection.isVideoRotationAngleSupported(angle)
                {
                    connection.videoRotationAngle = angle
                }
            }
        }
    }

    func setZoom(_ value: Double) {
        zoom = value
        engine.queue.async { [engine] in
            guard let device = engine.device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            device.videoZoomFactor = min(device.maxAvailableVideoZoomFactor, value)
        }
    }

    func take(_ done: @escaping @MainActor (Result<Original, Error>) -> Void) {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-testInventory") {
                let example = UIGraphicsImageRenderer(size: CGSize(width: 160, height: 100)).image { ctx in
                    UIColor.systemTeal.setFill()
                    ctx.fill(CGRect(x: 0, y: 0, width: 160, height: 100))
                }
                done(Result { try Original(example.pngData() ?? Data()) })
                return
            }
        #endif
        engine.take(angle: coordinator?.videoRotationAngleForHorizonLevelCapture ?? 90) { result in
            DispatchQueue.main.async { done(result) }
        }
    }

    func stop() { engine.queue.async { [engine] in engine.session.stopRunning() } }
}

struct Viewfinder: UIViewRepresentable {
    let camera: Camera
    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }
    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        if let layer = view.layer as? AVCaptureVideoPreviewLayer { camera.attach(layer) }
        return view
    }
    func updateUIView(_ uiView: Preview, context: Context) {}
}
