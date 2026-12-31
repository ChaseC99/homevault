import SwiftUI

private func zoomLabel(_ factor: CGFloat) -> String {
    Double(factor).formatted(.number.precision(.fractionLength(0...1))) + "×"
}

struct CameraPreview: View {
    let camera: Camera
    let shutter: Int
    let enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var initialZoom: CGFloat?
    @State private var target: CGPoint?

    var body: some View {
        ZStack {
            Color.black
            if camera.ready {
                Viewfinder(camera: camera)
                    .contentShape(.rect)
                    .gesture(
                        MagnifyGesture()
                            .updating($initialZoom) { _, start, _ in
                                if start == nil { start = camera.zoom }
                            }
                            .onChanged { value in
                                guard enabled, let initialZoom else { return }
                                target = nil
                                camera.setZoom(initialZoom * value.magnification)
                            }
                    )
                    .onTapGesture { point in
                        guard enabled else { return }
                        if camera.focus(at: point) { target = point }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Camera viewfinder")
                    .accessibilityValue(zoomLabel(camera.zoom))
                    .accessibilityAdjustableAction { direction in
                        guard enabled else { return }
                        camera.setZoom(camera.zoom + (direction == .increment ? 0.1 : -0.1))
                    }
                    .overlay {
                        if let target {
                            RoundedRectangle(cornerRadius: 3).stroke(.yellow, lineWidth: 1.5)
                                .frame(width: 68, height: 68)
                                .position(target)
                                .allowsHitTesting(false)
                        }
                    }
                    .task(id: target) {
                        guard target != nil else { return }
                        try? await Task.sleep(for: .seconds(1.2))
                        if !Task.isCancelled { target = nil }
                    }
                    .phaseAnimator([false, true], trigger: shutter) { view, dimmed in
                        view.opacity(dimmed ? 0.35 : 1)
                    } animation: { dimmed in
                        dimmed ? .linear(duration: 0.06) : .easeOut(duration: reduceMotion ? 0.06 : 0.14)
                    }
                    .onChange(of: shutter) {
                        target = nil
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea(.container)
            } else if let reason = camera.unavailable {
                ContentUnavailableView {
                    Label("Camera unavailable", systemImage: "camera")
                } description: {
                    Text(reason)
                } actions: {
                    if camera.denied, let url = URL(string: UIApplication.openSettingsURLString) {
                        Link("Open Settings", destination: url)
                    } else {
                        Button("Retry Camera") { Task { await camera.start() } }
                    }
                }
            } else {
                ProgressView("Opening camera…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
