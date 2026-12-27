import PhotosUI
import SwiftUI

/// Keep the library accessible even when camera access is unavailable or denied.
struct PhotoSourceMenu<Extra: View, MenuLabel: View>: View {
    @Binding var loading: Bool
    var limit: Int?
    let camera: () -> Void
    let imported: (Original) throws -> Void
    @ViewBuilder let extra: () -> Extra
    @ViewBuilder let label: () -> MenuLabel
    @State private var choosing = false
    @State private var library = false
    @State private var picks: [PhotosPickerItem] = []
    @State private var error: String?

    var body: some View {
        Button {
            choosing = true
        } label: {
            if loading { ProgressView() } else { label() }
        }
        .buttonStyle(.borderless)
        .disabled(loading)
        .confirmationDialog("Choose a source", isPresented: $choosing) {
            Button("Take Photo", systemImage: "camera", action: camera)
            Button("Photo Library", systemImage: "photo.on.rectangle") { library = true }
            extra()
            Button("Cancel", role: .cancel) {}
        }
        .photosPicker(
            isPresented: $library, selection: $picks, maxSelectionCount: limit,
            selectionBehavior: .ordered, matching: .images, preferredItemEncoding: .current
        )
        .onChange(of: picks) {
            guard !picks.isEmpty else { return }
            loading = true
            Task {
                defer {
                    picks = []
                    loading = false
                }
                do {
                    for pick in picks {
                        guard let data = try await pick.loadTransferable(type: Data.self) else {
                            throw InventoryError("Unable to load the selected photo.")
                        }
                        try imported(Original(data))
                    }
                } catch { self.error = error.localizedDescription }
            }
        }
        .problem($error)
    }
}

struct ExteriorPhotoMenu: View {
    var replacing: Bool
    @Binding var loading: Bool
    let picked: (Original) throws -> Void
    @State private var camera = false

    var body: some View {
        PhotoSourceMenu(loading: $loading, limit: 1, camera: { camera = true }, imported: picked) {
            EmptyView()
        } label: {
            Label(replacing ? "Change Cover Photo" : "Add Cover Photo", systemImage: "photo.badge.plus")
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .fullScreenCover(isPresented: $camera) {
            CaptureView(room: nil, singlePhoto: picked)
        }
    }
}
