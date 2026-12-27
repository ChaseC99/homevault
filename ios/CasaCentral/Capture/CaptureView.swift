import PhotosUI
import SwiftUI

struct CaptureView: View {
    @Environment(Storage.self) private var storage
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    let room: Room?
    var role: Role = .item
    var item: Belonging?
    @State private var photos: [PhotosPickerItem] = []
    var singlePhoto: ((Original) throws -> Void)?
    var receiptSaved: ((Assignment) -> Void)?
    private var saved: [Assignment] {
        guard let room else { return [] }
        if let item { return role == .receipt ? item.receipts : item.photos }
        return role == .overview ? room.overviews : room.pending
    }
    private var latest: MediaAsset? { last ?? saved.max(by: Assignment.earlier)?.asset }
    @State private var zoomOpen = false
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
                    Text(room?.name ?? "Exterior Photo").font(.headline)
                    if room != nil {
                        Text(
                            singlePhoto != nil
                                ? "Scan serial number"
                                : role == .overview
                                    ? "Room overviews" : role == .receipt ? "Receipts" : "Item photos"
                        )
                        .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if singlePhoto == nil {
                    Text("\(saved.count) saved").font(.subheadline.monospacedDigit())
                    Button {
                        inspected = latest
                    } label: {
                        Thumbnail(asset: latest, side: 48)
                    }.disabled(latest == nil).accessibilityLabel("Last saved photo")
                        .accessibilityValue("\(saved.count) saved")
                } else {
                    Button("Cancel") { dismiss() }.disabled(busy)
                }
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
                            Link(
                                "Open Settings",
                                destination: URL(string: UIApplication.openSettingsURLString)!)
                        }
                    }
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            if camera.ready {
                HStack {
                    if zoomOpen {
                        Slider(
                            value: Binding(get: { camera.zoom }, set: { camera.setZoom($0) }),
                            in: 1...max(1.01, camera.maximum)
                        )
                        .accessibilityLabel("Camera zoom").frame(maxWidth: 200)
                    }
                    Button("\(camera.zoom.formatted(.number.precision(.fractionLength(0...1))))×") {
                        zoomOpen.toggle()
                    }
                    .buttonStyle(.bordered).monospacedDigit().accessibilityLabel("Adjust zoom")
                }
            }
            StorageWarning().font(.footnote)
            if busy { Text(singlePhoto == nil ? "Saving…" : "Loading…").font(.subheadline) }
            HStack {
                PhotosPicker(
                    selection: $photos, maxSelectionCount: singlePhoto == nil ? nil : 1,
                    selectionBehavior: .ordered, matching: .images,
                    preferredItemEncoding: .current
                ) {
                    Label("Import", systemImage: "photo.on.rectangle").labelStyle(.iconOnly).font(.title2)
                        .frame(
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
                    dismiss()
                } label: {
                    Image(systemName: "checkmark").font(.title2.bold()).frame(width: 60, height: 60)
                        .background(Color.accentColor, in: Circle())
                }.accessibilityLabel("Done").opacity(singlePhoto == nil ? 1 : 0)
                    .disabled(singlePhoto != nil || busy || failed != nil || !photos.isEmpty)
                    .accessibilityHidden(singlePhoto != nil)
            }.padding(.horizontal, 30)
        }
        .padding(.vertical)
        .background(.black)
        .environment(\.colorScheme, .dark)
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
        zoomOpen = false
        busy = true
        camera.take { result in
            defer { busy = false }
            do { try save(result.get()) } catch { message = error.localizedDescription }
        }
    }

    private func save(_ original: Original) throws {
        failed = original
        if let singlePhoto {
            try singlePhoto(original)
            failed = nil
            dismiss()
            return
        }
        guard let room else { throw InventoryError("Room unavailable.") }
        let link = try storage.save(original, room: room, role: role, item: item)
        last = link.asset
        failed = nil
        if role == .receipt { receiptSaved?(link) }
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
                        throw InventoryError(
                            "This photo could not be loaded. Check that it’s on this device.")
                    }
                    try save(Original(data))
                    photos.removeFirst()
                }
            } catch { message = error.localizedDescription }
        }
    }
}
