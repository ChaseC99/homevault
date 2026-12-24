import PhotosUI
import SwiftUI

struct CaptureView: View {
    @Environment(Storage.self) private var storage
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    let room: Room
    let role: Role
    var item: Belonging?
    @State private var photos: [PhotosPickerItem] = []
    @State private var count = 0
    @State private var busy = false
    @State private var failed: Original?
    @State private var message: String?
    @State private var last: MediaAsset?
    @State private var inspected: MediaAsset?
    @State private var camera = Camera()

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading) {
                    Text(room.name).font(.headline)
                    Text(role == .overview ? "Room overviews" : role == .receipt ? "Receipts" : "Item photos")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.bordered).disabled(
                    busy || failed != nil || !photos.isEmpty)
            }
            .padding(.horizontal)
            ZStack {
                if camera.ready {
                    Viewfinder(camera: camera)
                } else if let reason = camera.unavailable {
                    ContentUnavailableView {
                        Label("Camera unavailable", systemImage: "camera")
                    } description: {
                        Text(reason)
                    } actions: {
                        if camera.denied {
                            Link("Open Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
                        }
                    }
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            if camera.ready {
                Slider(value: Binding(get: { camera.zoom }, set: { camera.setZoom($0) }), in: 1...camera.maximum)
                    .accessibilityLabel("Camera zoom").frame(maxWidth: 200)
            }
            StorageWarning().font(.footnote)
            Text(busy ? "Saving…" : "\(count) saved").font(.subheadline.monospacedDigit())
            HStack {
                PhotosPicker(
                    selection: $photos, selectionBehavior: .ordered, matching: .images,
                    preferredItemEncoding: .current
                ) {
                    Label("Import", systemImage: "photo.on.rectangle").labelStyle(.iconOnly).font(.title2).frame(
                        width: 60, height: 60)
                }.disabled(busy || failed != nil)
                Spacer()
                Button(action: shoot) {
                    Circle().fill(.white).padding(5).overlay(Circle().stroke(.white, lineWidth: 3)).frame(
                        width: 72, height: 72)
                }
                .accessibilityLabel("Take photo")
                .disabled(!camera.ready || busy || failed != nil)
                .opacity(camera.ready ? 1 : 0.4)
                Spacer()
                Button {
                    inspected = last
                } label: {
                    Thumbnail(asset: last, side: 60)
                }
                .disabled(last == nil).accessibilityLabel("Last saved photo")
            }.padding(.horizontal, 30)
        }
        .padding(.vertical)
        .background(.black)
        .preferredColorScheme(.dark)
        .tint(.white)
        .interactiveDismissDisabled()
        .task { await camera.start() }
        .onChange(of: phase) { _, state in
            if state == .active && camera.denied { Task { await camera.start() } }
        }
        .onDisappear { camera.stop() }
        .sheet(item: $inspected) { Inspector(asset: $0) }
        .onChange(of: photos) { old, new in
            if old.isEmpty && !new.isEmpty && !busy { importPhotos() }
        }
        .alert("Photo not saved", isPresented: Binding(get: { message != nil }, set: { _ in })) {
            if failed != nil || !photos.isEmpty {
                Button("Retry") {
                    message = nil
                    importPhotos()
                }
                Button("Discard unsaved", role: .destructive) {
                    message = nil
                    failed = nil
                    photos = []
                }
            } else {
                Button("OK") { message = nil }
            }
        } message: {
            Text(message ?? "")
        }
    }

    private func shoot() {
        busy = true
        camera.take { result in
            defer { busy = false }
            do { try save(result.get()) } catch { message = error.localizedDescription }
        }
    }

    private func save(_ original: Original) throws {
        failed = original
        last = try storage.save(original, room: room, role: role, item: item).asset
        failed = nil
        count += 1
    }

    private func importPhotos() {
        busy = true
        Task {
            defer { busy = false }
            do {
                if let failed {
                    try save(failed)
                    if !photos.isEmpty { photos.removeFirst() }
                }
                while let next = photos.first {
                    guard let data = try await next.loadTransferable(type: Data.self) else {
                        throw InventoryError("This photo could not be loaded. Check that it’s on this device.")
                    }
                    try save(Original(data))
                    photos.removeFirst()
                }
            } catch { message = error.localizedDescription }
        }
    }
}
