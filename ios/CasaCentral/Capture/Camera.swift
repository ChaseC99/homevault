@preconcurrency import AVFoundation
import SwiftUI

/// A virtual camera can call its widest lens 1 even when Camera displays 0.5×.
struct CameraZoom {
    private let range: ClosedRange<CGFloat>
    let multiplier: CGFloat

    init(minimum: CGFloat = 1, maximum: CGFloat = 4, multiplier: CGFloat = 1) {
        self.multiplier = multiplier
        let lower = minimum * multiplier
        range = lower...max(lower, min(8, maximum * multiplier))
    }

    func clamped(_ value: CGFloat) -> CGFloat {
        min(range.upperBound, max(range.lowerBound, value))
    }
}

/// Capture and session changes run on one serial queue. Only one shutter request is active at a time.
private final class CameraSession: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    let queue = DispatchQueue(label: "CasaCentral.camera")
    let output = AVCapturePhotoOutput()
    var device: AVCaptureDevice?
    private struct Shot {
        let id: Int64
        let crop: ViewfinderCrop
        let completion: (Result<Original, Error>) -> Void
    }
    private var pending: Shot?

    func configure() throws -> AVCaptureDevice {
        if let device { return device }
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera
        ]
        guard let device = types.lazy.compactMap({
            AVCaptureDevice.default($0, for: .video, position: .back)
        }).first else {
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
        NotificationCenter.default.addObserver(
            self, selector: #selector(subjectChanged), name: AVCaptureDevice.subjectAreaDidChangeNotification,
            object: device)
        return device
    }

    @objc private func subjectChanged(_ notification: Notification) {
        focus(at: nil)
    }

    func focus(at point: CGPoint?) {
        queue.async { [self] in
            guard let device, session.isRunning, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            let target = point ?? CGPoint(x: 0.5, y: 0.5)
            if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusPointOfInterest = target
                device.focusMode = .continuousAutoFocus
            }
            if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposurePointOfInterest = target
                device.exposureMode = .continuousAutoExposure
            }
            device.isSubjectAreaChangeMonitoringEnabled = point != nil
        }
    }

    func take(angle: CGFloat, crop: ViewfinderCrop, completion: @escaping (Result<Original, Error>) -> Void) {
        queue.async { [self] in
            guard session.isRunning, let connection = output.connection(with: .video) else {
                completion(.failure(InventoryError("Camera interrupted. Try again.")))
                return
            }
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
            // When supported, crop uncompressed pixels so the saved JPEG is encoded only once.
            let formats = [kCVPixelFormatType_32BGRA, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
            let format = formats.first(where: output.availablePhotoPixelFormatTypes.contains)
            let settings = AVCapturePhotoSettings(format: format.map { [kCVPixelBufferPixelFormatTypeKey as String: $0] })
            pending = Shot(id: settings.uniqueID, crop: crop, completion: completion)
            output.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?)
    {
        finish(id: photo.resolvedSettings.uniqueID) { crop in
            if let error { throw error }
            return try crop.original(from: photo)
        }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        if let error { finish(id: resolvedSettings.uniqueID) { _ in throw error } }
    }

    private func finish(id: Int64, process: @escaping (ViewfinderCrop) throws -> Original) {
        queue.async { [self] in
            guard let shot = pending, shot.id == id else { return }
            pending = nil
            shot.completion(Result { try process(shot.crop) })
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
    private var zoomOptions = CameraZoom()
    private(set) var zoom: CGFloat = 1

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
                    self.zoomOptions = CameraZoom(
                        minimum: device.minAvailableVideoZoomFactor, maximum: device.maxAvailableVideoZoomFactor,
                        multiplier: device.displayVideoZoomFactorMultiplier)
                    self.setZoom(self.zoom)
                    self.ready = true
                }
            } catch {
                DispatchQueue.main.async { self.unavailable = error.localizedDescription }
            }
        }
    }

    func attach(_ layer: AVCaptureVideoPreviewLayer) {
        previewLayer = layer
        guard let device else { return }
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

    func focus(at location: CGPoint) -> Bool {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-testInventory") { return true }
        #endif
        guard let layer = previewLayer, let device,
            device.isFocusPointOfInterestSupported || device.isExposurePointOfInterestSupported
        else { return false }
        let point = layer.captureDevicePointConverted(fromLayerPoint: location)
        guard (0...1).contains(point.x), (0...1).contains(point.y) else { return false }
        engine.focus(at: point)
        return true
    }

    func setZoom(_ value: CGFloat) {
        zoom = zoomOptions.clamped(value)
        let factor = zoom / zoomOptions.multiplier
        engine.queue.async { [engine] in
            guard let device = engine.device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            device.videoZoomFactor = max(
                device.minAvailableVideoZoomFactor, min(device.maxAvailableVideoZoomFactor, factor))
        }
    }

    func take(_ done: @escaping @MainActor (Result<Original, Error>) -> Void) {
        guard let layer = previewLayer, !layer.bounds.isEmpty else {
            done(.failure(InventoryError("The viewfinder is not ready. Try again.")))
            return
        }
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-testInventory") {
                if let text = ProcessInfo.processInfo.environment["TEST_CAMERA_TEXT"] {
                    let page = UIGraphicsImageRenderer(size: CGSize(width: 480, height: 640))
                    let bytes = page.pngData { context in
                        UIColor.white.setFill()
                        context.fill(CGRect(x: 0, y: 0, width: 480, height: 640))
                        (text as NSString).draw(at: CGPoint(x: 28, y: 28), withAttributes: [
                            .font: UIFont.systemFont(ofSize: 24), .foregroundColor: UIColor.black,
                        ])
                    }
                    done(Result { try Original(bytes) })
                    return
                }
                let example = UIGraphicsImageRenderer(size: CGSize(width: 160, height: 100)).image { ctx in
                    UIColor.systemTeal.setFill()
                    ctx.fill(CGRect(x: 0, y: 0, width: 160, height: 100))
                }
                done(Result {
                    guard let image = example.cgImage else { throw InventoryError("Missing test image.") }
                    let rect = AVMakeRect(aspectRatio: layer.bounds.size, insideRect: CGRect(origin: .zero, size: example.size))
                    let region = rect.applying(CGAffineTransform(scaleX: 1 / example.size.width, y: 1 / example.size.height))
                    return try ViewfinderCrop(region: region).original(from: image)
                })
                return
            }
        #endif
        do {
            let crop = try ViewfinderCrop(region: layer.metadataOutputRectConverted(fromLayerRect: layer.bounds))
            let angle = coordinator?.videoRotationAngleForHorizonLevelCapture ?? 90
            engine.take(angle: angle, crop: crop) { result in
                DispatchQueue.main.async { done(result) }
            }
        } catch { done(.failure(error)) }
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
        view.clipsToBounds = true
        if let layer = view.layer as? AVCaptureVideoPreviewLayer { camera.attach(layer) }
        return view
    }
    func updateUIView(_ uiView: Preview, context: Context) {}
    static func dismantleUIView(_ uiView: Preview, coordinator: Void) {
        (uiView.layer as? AVCaptureVideoPreviewLayer)?.session = nil
    }
}
