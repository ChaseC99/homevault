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
        let receipts = item.receipts
        if !receipts.isEmpty {
            DisclosureGroup(isExpanded: $expanded) {
                ForEach(Array(receipts.enumerated()), id: \.element.id) { index, link in
                    Button {
                        inspecting = link
                    } label: {
                        Label(
                            "Receipt \(index + 1)",
                            systemImage: link.asset?.type == "com.adobe.pdf" ? "doc" : "photo")
                    }
                    Suggestions(link: link, draft: $draft, reader: reader)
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
                HStack(spacing: 12) {
                    DetailIcon(symbol: "receipt", color: .blue)
                    Text("Add Receipt")
                    Spacer()
                    Image(systemName: "plus.circle").accessibilityHidden(true)
                }
                .frame(minHeight: 44).contentShape(.rect)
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
    @Binding var value: String
    @State private var camera = false
    @State private var libraryLoading = false
    @State private var choosing = false
    @FocusState private var editing: Bool
    @State private var scan: Scan?
    @State private var text: String?
    @State private var error: String?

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
                    TextField("Serial number", text: $value, prompt: Text("Enter number"))
                        .font(.subheadline).foregroundStyle(editing ? .primary : .secondary)
                        .autocorrectionDisabled().focused($editing)
                        .accessibilityLabel("Serial number")
                }
                .contentShape(.rect)
                .onTapGesture { editing = true }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                if !value.trimmed.isEmpty { DetailCheck() }
                if scan != nil {
                    ProgressView().accessibilityLabel("Reading serial number")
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
                        .frame(minHeight: 44).contentShape(.rect).fixedSize()
                    }
                }
            }
            if let text, scan == nil {
                SerialSuggestion(text: text) { candidate in
                    if let candidate { value = candidate }
                    self.text = nil
                }
            }
        }
        .onChange(of: value) { text = nil }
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
            text = nil
            do {
                let result = try await Recognition.read(scan.data, pdf: false, groupReceiptRows: false)
                try Task.checkCancellation()
                if let photo = scan.photo, photo.modelContext != nil, !photo.isDeleted {
                    try storage.write {
                        if !result.isEmpty { photo.recognizedText = result }
                        photo.recognitionError = result.isEmpty ? "No text found." : ""
                    }
                }
                text = result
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

private struct SerialSuggestion: View {
    let text: String
    let finish: (String?) -> Void

    var body: some View {
        HStack {
            if let candidate = ReceiptFields.serial(text) {
                Button("Use \(candidate)") { finish(candidate) }
            } else {
                Text(text.isEmpty ? "No text found. Try a closer photo." : "No clear serial number found.")
                    .foregroundStyle(.secondary).font(.subheadline)
            }
            Spacer()
            Button("Dismiss scan", systemImage: "xmark.circle.fill") { finish(nil) }
                .labelStyle(.iconOnly).foregroundStyle(.secondary).frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        if !text.isEmpty {
            DisclosureGroup("Extracted text") {
                Text(text).font(.footnote).textSelection(.enabled)
            }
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

    var body: some View {
        VStack {
            if let asset = link.asset, let data = asset.originalData {
                if asset.type == "com.adobe.pdf", let pdf = PDFDocument(data: data) {
                    NavigationStack {
                        PDFPreview(document: pdf).navigationTitle("Receipt")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .topBarLeading) {
                                    DeleteMediaMenu(name: "Receipt", action: remove)
                                }
                                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
                            }
                    }
                } else {
                    Inspector(asset: asset, deleteName: "Receipt", onDelete: remove)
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
        }
    }

    private func remove() throws {
        try storage.remove([link])
        dismiss()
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
                let parsed = ReceiptFields(link.recognizedText)
                if let store = parsed.store { Button("Use store \(store)") { draft.store = store } }
                if let date = parsed.date { Button("Use date \(date)") { draft.purchased = date } }
                if let total = parsed.total {
                    ReceiptPrice(total: total, draft: $draft)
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
            Text("Use only if this receipt covers this item alone.").font(.footnote).foregroundStyle(
                .secondary)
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
