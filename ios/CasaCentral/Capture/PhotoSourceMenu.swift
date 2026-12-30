import PhotosUI
import SwiftUI

/// Keep the library accessible even when camera access is unavailable or denied.
struct PhotoSourceMenu<Extra: View, MenuLabel: View>: View {
    @Binding var loading: Bool
    var limit: Int?
    var importFinished: (() -> Void)?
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
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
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
                    if error == nil { importFinished?() }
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
        .onChange(of: error) {
            // If a later pick failed, review the successful imports after the alert closes.
            if error == nil { importFinished?() }
        }
    }
}
