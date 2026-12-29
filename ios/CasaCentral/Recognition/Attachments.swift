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
    @Binding var draft: ItemDraft
    @Binding var capture: Role?
    let reader: ReceiptReader
    @State private var importing = false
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
                    ReceiptRow(link: link, draft: $draft, reader: reader) { inspecting = link }
                }
            } label: {
                DetailLabel(
                    title: "Receipts", symbol: "receipt", color: .blue,
                    summary: String(localized: "\(receipts.count) attached")
                )
            }
        }
        if receipts.isEmpty || expanded {
            PhotoSourceMenu(loading: $loading, camera: {
                expanded = true
                capture = .receipt
            }, imported: attach) {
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
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let data = try Data(contentsOf: url)
                    let original = try Original(data, allowPDF: true)
                    try attach(original)
                } catch { self.error = error.localizedDescription }
            }
            .problem($error)
            .problem(Binding(get: { reader.error }, set: { reader.error = $0 }))
        }
    }

    private func attach(_ original: Original) throws {
        guard let room = item.room else { throw InventoryError("Room unavailable.") }
        let link = try storage.save(original, room: room, role: .receipt, item: item)
        expanded = true
        reader.read(link, storage: storage, draft: $draft)
    }
}

struct SerialNumberField: View {
    @Environment(Storage.self) private var storage
    let item: Belonging
    @Binding var draft: ItemDraft
    @State private var camera = false
    @State private var libraryLoading = false
    @State private var choosing = false
    @FocusState private var editing: Bool
    @State private var scan: Scan?
    @State private var result: ScanResult?
    @State private var error: String?

    private struct ScanResult {
        let id: UUID
        let preview: Data
        let text: String
        let fields: ProductFieldsScan
    }

    private struct Scan: Identifiable {
        let id = UUID()
        let data: Data
        var photo: Assignment?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                DetailIcon(symbol: "barcode", color: .purple)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Serial number").accessibilityHidden(true)
                    TextField("Serial number", text: $draft.serial, prompt: Text("Enter number"))
                        .font(.subheadline).foregroundStyle(editing ? .primary : .secondary)
                        .autocorrectionDisabled().focused($editing)
                        .accessibilityLabel("Serial number")
                }
                .contentShape(.rect)
                .onTapGesture { editing = true }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                if scan != nil {
                    ProgressView().accessibilityLabel("Reading product label")
                } else {
                    PhotoSourceMenu(
                        loading: $libraryLoading, limit: 1, camera: { camera = true },
                        imported: { scan = Scan(data: $0.data) }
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
            if let result, scan == nil {
                Divider()
                HStack {
                    ScanThumbnail(id: result.id, data: { result.preview })
                    Text("Label scan").font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("Dismiss scan", systemImage: "xmark.circle.fill") { self.result = nil }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                        .foregroundStyle(.secondary).frame(width: 44, height: 44)
                }
                ProductSuggestions(fields: result.fields, text: result.text, draft: $draft)
                    .id(result.id)
            }
        }
        .fullScreenCover(isPresented: $camera) {
            if let room = item.room {
                CaptureView(room: room, singlePhoto: { scan = Scan(data: $0.data) })
            }
        }
        .sheet(isPresented: $choosing) {
            SerialPhotoPicker(photos: item.photos, choosing: $choosing, select: read)
                .presentationDetents([.medium, .large])
        }
        .task(id: scan?.id) {
            guard let scan else { return }
            result = nil
            do {
                let result = try await Recognition.read(scan.data, pdf: false, productLabel: true)
                try Task.checkCancellation()
                if let photo = scan.photo, photo.modelContext != nil, !photo.isDeleted {
                    try storage.write {
                        if !result.isEmpty { photo.recognizedText = result }
                        photo.recognitionError = result.isEmpty ? "No text found." : ""
                    }
                }
                self.result = ScanResult(
                    id: scan.id, preview: scan.data, text: result, fields: ProductFieldsScan(result))
            } catch {
                if Task.isCancelled { return }
                self.error = error.localizedDescription
            }
            self.scan = nil
        }
        .problem($error)
    }

    private func read(_ photo: Assignment) {
        guard let data = photo.asset?.originalData else {
            error = "Original photo unavailable."
            return
        }
        scan = Scan(data: data, photo: photo)
    }
}

private struct ProductSuggestions: View {
    let fields: ProductFieldsScan
    let text: String
    @Binding var draft: ItemDraft

    var body: some View {
        if let serial = fields.serial {
            ScanTextSuggestion(
                action: "Set serial number", undoLabel: "Undo serial number change",
                suggestion: serial, current: $draft.serial)
        } else {
            Text(text.isEmpty ? "No text found. Try a closer photo." : "No clear serial number found.")
                .foregroundStyle(.secondary).font(.subheadline)
        }
        if let brand = fields.brand {
            ScanTextSuggestion(
                action: "Set brand", undoLabel: "Undo brand change", suggestion: brand, current: $draft.brand)
        }
        if let model = fields.model {
            ScanTextSuggestion(
                action: "Set model", undoLabel: "Undo model change", suggestion: model, current: $draft.model)
        }
        if !text.isEmpty {
            DisclosureGroup("Extracted text") {
                Text(text).font(.footnote).textSelection(.enabled)
            }.font(.subheadline)
        }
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

struct ReceiptPreview: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let link: Assignment
    @State private var exporting = false
    @State private var error: String?
    @State private var fields = ReceiptFields("")

    var body: some View {
        VStack {
            if let asset = link.asset, let data = asset.originalData {
                let title = fields.title(customName: link.receiptName, pdf: asset.type == "com.adobe.pdf")
                if asset.type == "com.adobe.pdf", let pdf = PDFDocument(data: data) {
                    NavigationStack {
                        PDFPreview(document: pdf).navigationTitle(title)
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .topBarLeading) {
                                    DeleteMediaMenu(name: "Receipt", action: remove)
                                }
                                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
                            }
                    }
                } else {
                    Inspector(asset: asset, title: title, deleteName: "Receipt", onDelete: remove)
                }
                let type = UTType(asset.type) ?? .data
                Button("Save Original", systemImage: "square.and.arrow.down") { exporting = true }
                    .fileExporter(
                        isPresented: $exporting, document: OriginalFile(data: data), contentType: type,
                        defaultFilename: link.receiptName ?? "Receipt-\(link.sequence + 1)"
                    ) { result in
                        if case .failure(let problem) = result { error = problem.localizedDescription }
                    }.problem($error)
            } else {
                ContentUnavailableView("Original unavailable", systemImage: "doc")
            }
        }
        .onChange(of: link.recognizedText, initial: true) { fields = ReceiptFields(link.recognizedText) }
    }

    private func remove() throws {
        try storage.remove([link])
        dismiss()
    }
}

private struct OriginalFile: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Process a batch serially, independently of which form rows are visible.
@MainActor @Observable final class ReceiptReader {
    var pending = Set<UUID>()
    var error: String?
    private var tail: Task<Void, Never>?

    func finish() async { await tail?.value }

    func read(_ link: Assignment, storage: Storage, draft: Binding<ItemDraft>) {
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
            var result = ""
            var failure = ""
            do {
                result = try await Recognition.read(data, pdf: asset.type == "com.adobe.pdf")
                if result.isEmpty { failure = "No text found. Try a clearer image." }
            } catch { failure = error.localizedDescription }
            guard link.modelContext != nil, !link.isDeleted else { return }
            do {
                try storage.write {
                    if !result.isEmpty { link.recognizedText = result }
                    link.recognitionError = failure
                }
                if link.role == .receipt && !result.isEmpty {
                    let fields = ReceiptFields(result)
                    if let store = fields.store, draft.wrappedValue.store.trimmed.isEmpty {
                        draft.wrappedValue.store = store
                    }
                    if let date = fields.date, draft.wrappedValue.purchased.isEmpty {
                        draft.wrappedValue.purchased = date
                    }
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}
