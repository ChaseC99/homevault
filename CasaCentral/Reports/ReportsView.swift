import PDFKit
import SwiftUI

private struct ReportRequest: Equatable {
    let revision: Int
    let options: ReportOptions
    let attempt: Int
}

private struct ReportPreview {
    let request: ReportRequest
    let file: ExportFile
    let document: PDFDocument
}

struct ReportScreen: View {
    @Environment(Storage.self) private var storage
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("organizer") private var organizer = ""
    @AppStorage("business") private var business = ""
    @AppStorage("phone") private var organizerPhone = ""
    @AppStorage("email") private var organizerEmail = ""
    let home: Home
    @State private var options = ReportOptions()
    @State private var rotations = ReceiptRotations()
    @State private var preview: ReportPreview?
    @State private var error: String?
    @State private var attempt = 0
    @State private var saving = false
    @State private var sharing = false
    @State private var showOptions = false

    private var request: ReportRequest {
        var settings = options
        settings.organizer = organizer
        settings.business = business
        settings.organizerPhone = organizerPhone
        settings.organizerEmail = organizerEmail
        return ReportRequest(revision: storage.revision, options: settings, attempt: attempt)
    }

    var body: some View {
        let request = request
        let empty = home.items.isEmpty
        let ready = preview?.request == request
        GeometryReader { proxy in
            let wide = proxy.size.width >= 750
            HStack(spacing: 0) {
                if wide || empty || showOptions {
                    ReportControls(home: home, options: $options)
                        .padding(.trailing, wide && !empty ? 16 : 0)
                        .background(Color(uiColor: .systemGroupedBackground))
                        .frame(width: wide && !empty ? 330 : nil)
                        .safeAreaInset(edge: .bottom) {
                            if !wide && !empty {
                                Button("View PDF", systemImage: "doc.richtext") { showOptions = false }
                                    .buttonStyle(AccentButtonStyle()).controlSize(.large).padding()
                            }
                        }
                }
                if !empty && (wide || !showOptions) {
                    ReportCanvas(document: preview?.document, ready: ready, error: error) { attempt += 1 }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .safeAreaInset(edge: .bottom) {
                            if !wide {
                                Button("Report Options", systemImage: "slider.horizontal.3") { showOptions = true }
                                    .buttonStyle(.bordered).padding(8).background(.regularMaterial, in: Capsule())
                                    .padding(.bottom, 8)
                            }
                        }
                }
            }
        }
        .navigationTitle("Inventory Report")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !empty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { saving = true } label: {
                        HStack {
                            Image(systemName: "arrow.down.circle")
                            if sizeClass == .regular { Text("Download PDF") }
                        }
                    }
                    .accessibilityLabel("Download PDF")
                    .accessibilityHint("Saves a copy to Files.")
                    .disabled(!ready)
                }
                if #available(iOS 26, *) {
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Print or Share", systemImage: "square.and.arrow.up") { sharing = true }
                        .disabled(!ready)
                }
            }
        }
        .sheet(isPresented: $saving) {
            if let preview { SaveReport(url: preview.file.url) }
        }
        .sheet(isPresented: $sharing) {
            if let preview { ShareFile(url: preview.file.url) }
        }
        .task(id: empty || saving || sharing ? nil : request) {
            guard !empty, !saving, !sharing, !ready else { return }
            await generate(request)
        }
        .onDisappear {
            if !saving && !sharing {
                preview?.file.remove()
                preview = nil
            }
        }
    }

    private func generate(_ request: ReportRequest) async {
        error = nil
        do {
            // Coalesce switch changes before starting another full-resolution export.
            try await Task.sleep(for: .milliseconds(250))
            let file = try await Export.generate(
                container: storage.container, homeID: home.id, options: request.options, rotations: rotations)
            guard !Task.isCancelled, request == self.request else {
                file.remove()
                return
            }
            guard let document = PDFDocument(url: file.url) else {
                file.remove()
                throw InventoryError("Unable to open the report.")
            }
            let previous = preview
            preview = ReportPreview(request: request, file: file, document: document)
            previous?.file.remove()
        } catch {
            guard !Task.isCancelled, request == self.request else { return }
            self.error = error.localizedDescription
        }
    }
}

private struct ReportCanvas: View {
    let document: PDFDocument?
    let ready: Bool
    let error: String?
    let retry: () -> Void

    var body: some View {
        if let error, !ready {
            ContentUnavailableView {
                Label("Couldn’t create PDF", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Retry", action: retry)
            }
        } else {
            ZStack {
                if let document { PDFPreview(document: document) }
                if !ready {
                    ProgressView("Generating PDF…")
                        .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }
}

private struct ReportControls: View {
    let home: Home
    @Binding var options: ReportOptions
    @Environment(Storage.self) private var storage

    var body: some View {
        let _ = storage.revision
        let items = home.items
        let missing = items.filter { $0.cents == nil }.count
        let receipts = items.reduce(0) { $0 + $1.receipts.count }
        Form {
            Section {
                Text(home.name).font(.headline)
                LabeledContent("Inventory value", value: home.total.usd)
                Text(
                    "\(items.count) \(items.count == 1 ? "item" : "items") · \(home.pending) to sort · \(receipts) \(receipts == 1 ? "receipt" : "receipts")"
                )
                .font(.subheadline).foregroundStyle(.secondary)
            } footer: {
                if items.isEmpty {
                    Text("Create at least one item in a room to generate a PDF.")
                } else if missing > 0 {
                    Text("Items without a price appear in the report but don’t count toward the total.")
                }
            }
            Section {
                Toggle("Cover details", isOn: $options.cover)
                Toggle("Room overviews", isOn: $options.overviews)
                Toggle("Item photos and Photos to Sort", isOn: $options.photos)
                Toggle("Receipts", isOn: $options.receipts)
            } header: {
                Text("Include")
            } footer: {
                Text("The property name always appears. Turn off Cover details to omit the address, client and organizer, including the PDF author credit. Included photos may contain location and other metadata.")
            }.disabled(items.isEmpty)
        }
        .listSectionSpacing(.compact)
    }
}

private struct SaveReport: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [url], asCopy: true)
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
}

struct ShareFile: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
