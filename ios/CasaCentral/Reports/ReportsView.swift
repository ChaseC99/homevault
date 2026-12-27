import PDFKit
import SwiftUI

struct ReportScreen: View {
    @Environment(Storage.self) private var storage
    @AppStorage("organizer") private var organizer = ""
    @AppStorage("business") private var business = ""
    let home: Home
    @State private var options = ReportOptions()
    @State private var file: ReportFile?
    @State private var pdf: PDFDocument?
    @State private var error: String?
    @State private var exporting: Task<Void, Never>?
    @State private var savedRevision = -1
    @State private var previous: ReportOptions?
    @State private var saving = false
    @State private var sharing = false
    @State private var showOptions = false

    private var current: ReportOptions {
        var result = options
        result.organizer = organizer
        result.business = business
        return result
    }
    private var stale: Bool { savedRevision != storage.revision || previous != current }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 750 && pdf != nil
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                if wide || pdf == nil || showOptions {
                    ReportControls(
                        home: home, options: $options, stale: stale, generated: pdf != nil,
                        previewVisible: wide, busy: exporting != nil,
                        generate: generate, cancel: { exporting?.cancel() }
                    )
                    .frame(width: wide ? 330 : nil)
                }
                if let pdf, wide || !showOptions {
                    PDFPreview(document: pdf)
                        .safeAreaInset(edge: .bottom) {
                            if !wide {
                                Button("Report Options", systemImage: "slider.horizontal.3") {
                                    showOptions = true
                                }
                                .buttonStyle(.bordered).padding(8).background(.regularMaterial, in: Capsule())
                                .padding(.bottom, 8)
                            }
                        }
                        .overlay(alignment: .top) {
                            if stale {
                                Text("Preview out of date").font(.headline).padding(10).background(
                                    .regularMaterial, in: Capsule()
                                ).padding()
                            }
                        }
                }
            }
        }
        .navigationTitle("Inventory Report")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if file != nil {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Save to Files", systemImage: "folder") { saving = true }.disabled(
                        stale || exporting != nil)
                    Button("Print or Share", systemImage: "square.and.arrow.up") { sharing = true }.disabled(
                        stale || exporting != nil)
                }
            }
        }
        .sheet(isPresented: $saving) {
            if let file { SaveReport(url: file.url) }
        }
        .sheet(isPresented: $sharing) {
            if let file { ShareReport(url: file.url) }
        }
        .problem($error)
        .onDisappear {
            exporting?.cancel()
            if !saving && !sharing {
                pdf = nil
                file?.remove()
                file = nil
            }
        }
    }

    private func generate() {
        guard !home.items.isEmpty, exporting == nil else { return }
        if pdf != nil && !stale {
            showOptions = false
            return
        }
        let revision = storage.revision
        let settings = current
        exporting = Task {
            defer { exporting = nil }
            do {
                let result = try await Export.generate(
                    container: storage.container, homeID: home.id, options: settings)
                guard !Task.isCancelled, let document = PDFDocument(url: result.url) else {
                    result.remove()
                    if !Task.isCancelled { error = "Unable to open the report." }
                    return
                }
                showOptions = false
                pdf = document
                file?.remove()
                file = result
                savedRevision = revision
                previous = settings
            } catch is CancellationError {
                return
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct ReportControls: View {
    let home: Home
    @Binding var options: ReportOptions
    let stale: Bool
    let generated: Bool
    let previewVisible: Bool
    let busy: Bool
    @Environment(Storage.self) private var storage
    let generate: () -> Void
    let cancel: () -> Void

    var body: some View {
        let _ = storage.revision
        let items = home.items
        let missing = items.filter { $0.cents == nil }.count
        let receipts = items.reduce(0) { $0 + $1.receipts.count }
        VStack(spacing: 0) {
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
                Section("Include") {
                    Toggle("Cover details", isOn: $options.cover)
                    Toggle("Room overviews", isOn: $options.overviews)
                    Toggle("Item photos and Photos to Sort", isOn: $options.photos)
                    Toggle("Receipts", isOn: $options.receipts)
                }.disabled(busy)
            }
            .listSectionSpacing(.compact)
            HStack {
                if busy {
                    ProgressView("Generating PDF…")
                    Spacer()
                    Button("Cancel", action: cancel)
                } else if previewVisible && !stale {
                    Label("PDF up to date", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                } else {
                    Button(action: generate) {
                        Label(
                            generated ? (stale ? "Update PDF" : "View PDF") : "Generate PDF",
                            systemImage: "doc.richtext"
                        )
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large).disabled(items.isEmpty)
                }
            }
            .padding().background(.bar)
        }
    }
}

private struct SaveReport: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [url], asCopy: true)
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
}

private struct ShareReport: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
