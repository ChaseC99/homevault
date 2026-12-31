import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct PDFPreview: UIViewRepresentable {
    let document: PDFDocument
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePageContinuous
        view.autoScales = true
        view.document = document
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        if view.document !== document { view.document = document }
    }
}

struct Attachments: View {
    @Environment(Storage.self) private var storage
    let item: Belonging
    let reader: ScanReader
    @State private var importing = false
    @State private var importURL: URL?
    @State private var choosing = false
    @State private var chosenReceipt: Assignment?
    @State private var expanded = false
    @State private var error: String?
    @Binding var inspecting: Assignment?
    @Binding var loading: Bool

    var body: some View {
        let _ = storage.revision
        let receipts = item.receipts
        if !receipts.isEmpty {
            DisclosureGroup(isExpanded: $expanded) {
                ForEach(receipts) { link in
                    ReceiptRow(link: link, reader: reader) { inspecting = link }
                }
            } label: {
                DetailLabel(
                    title: "Receipts", symbol: "receipt", color: .blue,
                    summary: String(localized: "\(receipts.count) attached")
                )
            }
        }
        if receipts.isEmpty || expanded {
            PhotoSourceMenu(loading: $loading, importFinished: reader.finishImport, camera: {
                expanded = true
                reader.session = ScanSession(role: .receipt)
            }, imported: attach) {
                Button("Use Existing Receipt", systemImage: "receipt") {
                    expanded = true
                    choosing = true
                }
                Button("Choose from Files", systemImage: "doc.badge.plus") { importing = true }
            } label: {
                if receipts.isEmpty {
                    HStack(spacing: 12) {
                        DetailIcon(symbol: "receipt", color: .blue)
                        Text("Add Receipt")
                        Spacer()
                        Image(systemName: "plus.circle").accessibilityHidden(true)
                    }
                    .frame(minHeight: 44).contentShape(.rect)
                } else {
                    Label("Add Receipt", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(.tint.opacity(0.1), in: Capsule())
                        .padding(.leading, 28).padding(.vertical, 4)
                }
            }
            .sheet(isPresented: $choosing, onDismiss: {
                guard let chosenReceipt else { return }
                self.chosenReceipt = nil
                if chosenReceipt.recognizedText.isEmpty { reader.read(chosenReceipt, storage: storage) }
                reader.session = ScanSession(role: .receipt, scans: [chosenReceipt])
            }) {
                ExistingReceiptPicker(item: item) { chosenReceipt = $0 }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
                switch result {
                case .success(let url):
                    loading = true
                    importURL = url
                case .failure(let error):
                    self.error = error.localizedDescription
                }
            }
            .task(id: importURL) {
                guard let importURL else { return }
                defer {
                    self.importURL = nil
                    loading = false
                }
                do {
                    let original = try await Original.importReceipt(from: importURL)
                    try Task.checkCancellation()
                    try attach(original)
                    reader.finishImport()
                } catch is CancellationError {
                    return
                } catch { self.error = error.localizedDescription }
            }
            .overlay {
                if importURL != nil { ProgressView("Reading receipt…").padding().background(.regularMaterial) }
            }
            .problem($error)
        }
    }

    private func attach(_ original: Original) throws {
        guard item.modelContext == storage.context, !item.isDeleted, let room = item.room else { throw InventoryError("Room unavailable.") }
        let link = try storage.save(original, room: room, role: .receipt, item: item)
        expanded = true
        reader.importScan(link, storage: storage)
    }
}

struct SerialNumberField: View {
    @Environment(Storage.self) private var storage
    let item: Belonging
    @Binding var draft: ItemDraft
    let reader: ScanReader
    @Binding var inspecting: Assignment?
    @Binding var loading: Bool
    @State private var choosing = false
    @FocusState private var editing: Bool
    @State private var chosenPhoto: Assignment?
    @State private var error: String?

    var body: some View {
        let _ = storage.revision
        let scans = item.serialScans
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                DetailIcon(symbol: "barcode", color: .purple)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Serial number").accessibilityHidden(true)
                    SelectAllField(title: "Serial number", text: $draft.serial, editing: $editing, prompt: Text("Enter number"))
                        .font(.subheadline).foregroundStyle(editing ? .primary : .secondary)
                        .autocorrectionDisabled()
                }
                .contentShape(.rect)
                .onTapGesture { editing = true }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                if scans.contains(where: { reader.pending.contains($0.id) }) {
                    ProgressView().accessibilityLabel("Reading product label")
                } else {
                    PhotoSourceMenu(
                        loading: $loading, limit: 1, importFinished: reader.finishImport,
                        camera: { reader.session = ScanSession(role: .serial) }, imported: attach
                    ) {
                        if let first = item.photos.first {
                            Button("From Item Photos", systemImage: "photo.stack") {
                                editing = false
                                if item.photos.count == 1 {
                                    read(first)
                                } else {
                                    choosing = true
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "text.viewfinder").accessibilityHidden(true)
                            Text("Scan")
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12).frame(minHeight: 34)
                        .background(.tint.opacity(0.1), in: Capsule())
                        .frame(minHeight: 44).contentShape(.rect).fixedSize()
                    }
                }
            }
            ForEach(scans) { link in
                LabelScanRow(link: link, reader: reader) { inspecting = link }
            }
        }
        .sheet(isPresented: $choosing, onDismiss: {
            if let chosenPhoto { read(chosenPhoto) }
            chosenPhoto = nil
        }) {
            SerialPhotoPicker(photos: item.photos, choosing: $choosing) { chosenPhoto = $0 }
                .presentationDetents([.medium, .large])
        }
        .problem($error)
    }

    private func attach(_ original: Original) throws {
        guard let room = item.room else { throw InventoryError("Room unavailable.") }
        reader.importScan(try storage.save(original, room: room, role: .serial, item: item), storage: storage)
    }

    private func read(_ photo: Assignment) {
        do {
            reader.importScan(try storage.serialScan(of: photo, for: item), storage: storage)
            reader.finishImport()
        } catch { self.error = error.localizedDescription }
    }
}

private struct LabelScanRow: View {
    @Environment(Storage.self) private var storage
    let link: Assignment
    let reader: ScanReader
    let open: () -> Void
    @State private var showingText = false
    @State private var deleting = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 10) {
                    ScanThumbnail(link: link)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Label scan").font(.subheadline.weight(.semibold))
                        if let captured = link.asset?.captured {
                            Text(captured, format: .dateTime.month().day().year().hour().minute())
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open Label Scan")
            if !reader.pending.contains(link.id) {
                Menu("Label Scan Options", systemImage: "ellipsis.circle") {
                    ScanActions(link: link, reader: reader, showingText: $showingText)
                    Button("Delete Label Scan", systemImage: "trash", role: .destructive) { deleting = true }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(minWidth: 44, minHeight: 44)
            }
        }
        .modifier(DeleteConfirmation(
            name: "Label Scan", showing: $deleting,
            contents: "Item photos and saved details will be kept."
        ) { try storage.remove([link]) })
        .sheet(isPresented: $showingText) { ExtractedText(text: link.recognizedText) }
    }
}

private struct SerialPhotoPicker: View {
    let photos: [Assignment]
    @Binding var choosing: Bool
    let select: (Assignment) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))]) {
                    ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                        Button {
                            choosing = false
                            select(photo)
                        } label: {
                            Thumbnail(asset: photo.asset)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Scan photo \(index + 1)")
                    }
                }.padding()
            }
            .navigationTitle("Scan Item Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosing = false } }
            }
        }
    }
}

/// Process a batch serially, independently of which form rows are visible.
@MainActor @Observable final class ScanReader {
    var pending = Set<UUID>()
    var error: String?
    private var tail: Task<Void, Never>?
    var session: ScanSession?
    private var imports: [Assignment] = []

    func importScan(_ link: Assignment, storage: Storage) {
        imports.append(link)
        read(link, storage: storage)
    }

    // PhotoSourceMenu streams originals one at a time. Review once the picker finishes.
    func finishImport() {
        guard let first = imports.first else { return }
        session = ScanSession(role: first.role, scans: imports)
        imports.removeAll()
    }

    func finish() async { await tail?.value }

    func read(_ link: Assignment, storage: Storage, orientationOnly: Bool = false) {
        let id = link.id
        guard pending.insert(id).inserted else { return }
        let previous = tail
        tail = Task {
            defer { pending.remove(id) }
            await previous?.value
            guard link.modelContext != nil, !link.isDeleted else { return }
            guard let asset = link.asset, let data = asset.originalData else {
                error = "Original missing."
                return
            }
            var reading: ScanReading?
            var failure = ""
            do {
                reading = try await Recognition.scan(
                    data, pdf: asset.type == "com.adobe.pdf", productLabel: link.role == .serial)
                if reading?.text.isEmpty == true { failure = "No text found. Try a clearer image." }
            } catch { failure = error.localizedDescription }
            guard link.modelContext != nil, !link.isDeleted else { return }
            let result = reading?.text ?? ""
            do {
                try storage.write {
                    if link.scanQuarterTurns == nil, let reading {
                        link.scanQuarterTurns = reading.rotation.rawValue
                    }
                    guard !orientationOnly else { return }
                    if !result.isEmpty { link.recognizedText = result }
                    link.recognitionError = failure
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}
