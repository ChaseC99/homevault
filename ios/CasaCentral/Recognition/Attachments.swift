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
    @State private var error: String?
    @Binding var inspecting: Assignment?

    var body: some View {
        Section("Receipts") {
            ForEach(Array(item.receipts.enumerated()), id: \.element.id) { index, link in
                Button {
                    inspecting = link
                } label: {
                    Label(
                        "Receipt \(index + 1)",
                        systemImage: link.asset?.type == "com.adobe.pdf" ? "doc" : "photo")
                }
                Suggestions(link: link, draft: $draft, reader: reader)
            }
            Button("Photograph or Import Receipt", systemImage: "camera") { capture = .receipt }
            Button("Choose from Files", systemImage: "doc.badge.plus") { importing = true }
                .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
                    do {
                        guard let room = item.room else { throw InventoryError("Room unavailable.") }
                        let url = try result.get()
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        let data = try Data(contentsOf: url)
                        let original = try Original(data, allowPDF: true)
                        let link = try storage.save(original, room: room, role: .receipt, item: item)
                        reader.read(link, storage: storage, draft: $draft)
                    } catch { self.error = error.localizedDescription }
                }
                .problem($error)
                .problem(Binding(get: { reader.error }, set: { reader.error = $0 }))
        }
    }
}

struct SerialPhotos: View {
    let item: Belonging
    @Binding var draft: ItemDraft
    @State private var reader = ReceiptReader()

    var body: some View {
        if !item.photos.isEmpty {
            Section("Read Serial from Item Photos") {
                ForEach(item.photos) { link in
                    HStack {
                        Thumbnail(asset: link.asset, side: 42)
                        Suggestions(link: link, draft: $draft, reader: reader)
                    }
                }
            }.problem(Binding(get: { reader.error }, set: { reader.error = $0 }))
        }
    }
}

struct ReceiptPreview: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let link: Assignment
    @State private var deleting = false
    @State private var exporting = false
    @State private var error: String?

    var body: some View {
        VStack {
            if let asset = link.asset, let data = asset.originalData {
                if asset.type == "com.adobe.pdf", let pdf = PDFDocument(data: data) {
                    NavigationStack {
                        PDFPreview(document: pdf).navigationTitle("Receipt")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar { Button("Done") { dismiss() } }
                    }
                } else {
                    Inspector(asset: asset)
                }
                let type = UTType(asset.type) ?? .data
                Button("Save Original", systemImage: "square.and.arrow.down") { exporting = true }
                    .fileExporter(
                        isPresented: $exporting, document: OriginalFile(data: data), contentType: type,
                        defaultFilename: "Receipt-\(link.sequence + 1)"
                    ) { result in
                        if case .failure(let problem) = result { error = problem.localizedDescription }
                    }.problem($error)
            } else {
                ContentUnavailableView("Original unavailable", systemImage: "doc")
            }
            Button("Delete Receipt", role: .destructive) { deleting = true }.padding()
        }
        .modifier(
            DeleteConfirmation(name: "Receipt", showing: $deleting) {
                try storage.remove([link])
                dismiss()
            })
    }
}

private struct Suggestions: View {
    @Environment(Storage.self) private var storage
    let link: Assignment
    @Binding var draft: ItemDraft
    let reader: ReceiptReader

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if reader.pending.contains(link.id) {
                ProgressView("Reading…")
            } else {
                Button(
                    link.recognizedText.isEmpty && link.recognitionError.isEmpty ? "Read Text" : "Read Again",
                    systemImage: "text.viewfinder",
                    action: { reader.read(link, storage: storage, draft: $draft) }
                )
            }
            if !link.recognitionError.isEmpty {
                Text(link.recognitionError).foregroundStyle(.secondary).font(.caption)
            }
            if !link.recognizedText.isEmpty {
                if link.role == .receipt {
                    let parsed = ReceiptFields(link.recognizedText)
                    if let store = parsed.store { Button("Use store \(store)") { draft.store = store } }
                    if let date = parsed.date { Button("Use date \(date)") { draft.purchased = date } }
                    if let total = parsed.total {
                        ReceiptPrice(total: total, draft: $draft)
                    }
                } else if let serial = ReceiptFields.serial(link.recognizedText) {
                    Button("Use serial \(serial)") { draft.serial = serial }
                } else {
                    Text("No clear serial number found.")
                }
                DisclosureGroup("Extracted text") {
                    Text(link.recognizedText).font(.footnote).textSelection(.enabled)
                }
            }
        }
        .buttonStyle(.borderless)
    }
}

struct ReceiptPrice: View {
    let total: Int
    @Binding var draft: ItemDraft

    static func price(cents: Int, units: Int) -> String {
        let value = cents / units + (cents % units * 2 >= units ? 1 : 0)
        return (Decimal(value) / 100).description
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Receipt total \((Decimal(total) / 100).usd)").bold()
            Text("Use only if this receipt covers this item alone.").font(.footnote).foregroundStyle(.secondary)
            Button("Use as Unit Price") { draft.price = Self.price(cents: total, units: 1) }
            if let count = Int(draft.quantity), (2...99999).contains(count) {
                Button("Divide by \(count)") { draft.price = Self.price(cents: total, units: count) }
                Text("Rounds the unit price to the nearest cent.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct OriginalFile: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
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
