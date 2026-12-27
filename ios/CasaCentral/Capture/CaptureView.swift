import AVKit
import PhotosUI
import SwiftUI

struct CaptureView: View {
    @Environment(Storage.self) private var storage
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    let room: Room?
    var role: Role = .item
    var item: Belonging?
    var singlePhoto: ((Original) throws -> Void)?
    var receiptSaved: ((Assignment) -> Void)?
    @State private var photos: [PhotosPickerItem] = []
    @State private var choosing = false
    @State private var busy = false
    @State private var failed: Original?
    @State private var message: String?
    @State private var inspected: Assignment?
    @State private var camera = Camera()
    @State private var shutter = 0
    @State private var lastSave: UUID?

    private var available: Bool {
        phase == .active && !choosing && !busy && photos.isEmpty && failed == nil && message == nil && inspected == nil
    }

    private var canShoot: Bool { camera.ready && available }

    private var purpose: LocalizedStringKey {
        if room == nil { return "Exterior Photo" }
        if singlePhoto != nil { return "Scan serial number" }
        switch role {
        case .overview: return "Room photos"
        case .receipt: return "Receipts"
        case .item: return "Item photos"
        }
    }

    var body: some View {
        let _ = storage.revision
        let roll = singlePhoto == nil ? CaptureRoll(room: room, role: role, item: item).photos : []
        GeometryReader { geometry in
            let size = geometry.size
            let landscape = size.width > size.height
            let controls = landscape
                ? AnyLayout(ZStackLayout(alignment: .bottomTrailing))
                : AnyLayout(VStackLayout(spacing: 6))
            if inspected != nil {
                CaptureReview(photos: roll, room: room?.name, purpose: purpose, selected: $inspected)
            } else {
                ZStack(alignment: .bottom) {
                    CameraPreview(camera: camera, shutter: shutter, enabled: canShoot)
                        .overlay(alignment: .top) {
                            StorageWarning().font(.footnote)
                                .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
                        }
                    controls {
                        CaptureTray(
                            photos: roll, room: room?.name, purpose: purpose,
                            toSort: item == nil && role == .item, lastSave: lastSave, busy: busy
                        ) { photo in
                            lastSave = nil
                            inspected = photo
                        }
                        .disabled(!available)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, landscape ? 106 : 12)
                        .padding(.bottom, landscape ? 12 : 0)
                        CaptureControls(
                            rail: landscape, single: singlePhoto != nil,
                            available: available, canShoot: canShoot,
                            choose: { choosing = true }, shoot: shoot, done: { dismiss() })
                            .frame(maxHeight: landscape ? .infinity : nil)
                    }
                    .padding(.bottom, landscape ? 0 : 10)
                }
                .frame(width: size.width, height: size.height)
            }
        }
        .background(.black)
        .preferredColorScheme(.dark)
        .statusBarHidden(inspected == nil)
        .tint(.white)
        .interactiveDismissDisabled()
        .onCameraCaptureEvent(isEnabled: canShoot) { event in
            if event.phase == .ended { shoot() }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: shutter)
        .task { await camera.start() }
        .onChange(of: phase) { _, state in
            if state == .active && camera.denied { Task { await camera.start() } }
        }
        .onDisappear { camera.stop() }
        .photosPicker(
            isPresented: $choosing, selection: $photos, maxSelectionCount: singlePhoto == nil ? nil : 1,
            selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .current
        )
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
        guard canShoot else { return }
        shutter += 1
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
        lastSave = link.id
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

private struct CaptureTray: View {
    let photos: [Assignment]
    let room: String?
    let purpose: LocalizedStringKey
    let toSort: Bool
    let lastSave: UUID?
    let busy: Bool
    let inspect: (Assignment) -> Void
    @State private var confirmed = false

    var body: some View {
        HStack(spacing: 10) {
            if photos.isEmpty {
                if busy { ProgressView().controlSize(.small).accessibilityLabel("Saving") }
                if let room {
                    Text(room).fontWeight(.semibold).truncationMode(.middle)
                        .accessibilityIdentifier("capture.room")
                    Text("·").accessibilityHidden(true)
                }
                Text(purpose).foregroundStyle(.white.opacity(0.85)).layoutPriority(1)
            } else {
                CaptureFilmstrip(photos: photos, inspect: inspect)
                HStack(spacing: 4) {
                    if busy {
                        ProgressView().controlSize(.small).accessibilityLabel("Saving")
                    } else if confirmed {
                        Image(systemName: "checkmark").accessibilityHidden(true)
                    }
                    if toSort { Text("\(photos.count) to sort") } else { Text("\(photos.count) saved") }
                }
                .fontWeight(.medium)
                .foregroundStyle(confirmed && !busy ? Color.accentColor : .white)
                .accessibilityElement(children: .combine)
                .layoutPriority(1)
                .padding(.trailing, 6)
            }
        }
        .lineLimit(1)
        .font(.subheadline.monospacedDigit())
        .padding(.horizontal, photos.isEmpty ? 14 : 6)
        .padding(.vertical, photos.isEmpty ? 9 : 6)
        .background(.black.opacity(0.65), in: .rect(cornerRadius: 17))
        .frame(maxWidth: 530, minHeight: 60)
        .task(id: lastSave) {
            guard lastSave != nil else { return }
            confirmed = true
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { confirmed = false }
        }
    }
}

private struct CaptureControls: View {
    let rail: Bool
    let single: Bool
    let available: Bool
    let canShoot: Bool
    let choose: () -> Void
    let shoot: () -> Void
    let done: () -> Void

    var body: some View {
        let layout = rail ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            Button(action: choose) {
                Image(systemName: "photo.badge.plus").font(.title2)
                    .frame(width: 52, height: 52)
                    .background(.black.opacity(0.6), in: Circle())
                    .contentShape(.rect)
            }
            .frame(width: 80, height: 60)
            .accessibilityLabel("Import")
            .disabled(!available)
            Spacer(minLength: 4)
            Button(action: shoot) {
                Circle().fill(.white).padding(6)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    .frame(width: 78, height: 78)
                    .background(.black.opacity(0.4), in: Circle())
                    .shadow(color: .black.opacity(0.3), radius: 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Take photo")
            .disabled(!canShoot)
            .opacity(canShoot ? 1 : 0.45)
            Spacer(minLength: 4)
            Button(action: done) {
                Text(single ? "Cancel" : "Done")
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 68, minHeight: 44)
                    .background(.black.opacity(0.6), in: Capsule())
            }
            .frame(width: 80, height: 60)
            .disabled(!available)
        }
        .padding(rail ? .vertical : .horizontal, 16)
        .padding(rail ? .horizontal : .vertical, rail ? 14 : 6)
        .frame(maxWidth: rail ? nil : 430, maxHeight: rail ? 430 : nil)
    }
}
