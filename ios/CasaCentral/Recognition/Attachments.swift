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
    @State private var importing = false
    @State private var error: String?
    @State private var inspecting: Assignment?
    @State private var reading: UUID?

    var body: some View {
        Section("Receipts") {
            ForEach(Array(item.receipts.enumerated()), id: \.element.id) { index, link in
                Button {
                    inspecting = link
                } label: {
                    Label(
                        "Receipt \(index + 1)", systemImage: link.asset?.type == "com.adobe.pdf" ? "doc" : "photo")
                }
                Suggestions(link: link, draft: $draft, reading: $reading)
            }
            Button("Photograph or Import Receipt", systemImage: "camera") { capture = .receipt }
            Button("Choose from Files", systemImage: "doc.badge.plus") { importing = true }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
            do {
                guard let room = item.room else { throw InventoryError("Room unavailable.") }
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                let original = try Original(data, allowPDF: true)
                try storage.save(original, room: room, role: .receipt, item: item)
            } catch { self.error = error.localizedDescription }
        }
        .sheet(item: $inspecting) { link in ReceiptPreview(link: link) }
        .problem($error)
        if !item.photos.isEmpty {
            Section("Serial recognition") {
                ForEach(item.photos) { link in
                    HStack {
                        Thumbnail(asset: link.asset, side: 42)
                        Suggestions(link: link, draft: $draft, reading: $reading)
                    }
                }
            }
        }
    }
}

struct ReceiptPreview: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let link: Assignment
    @State private var deleting = false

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
    @Binding var reading: UUID?
    @State private var error: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if reading == link.id {
                ProgressView("Reading…")
            } else {
                Button(
                    link.recognizedText.isEmpty && link.recognitionError.isEmpty ? "Read Text" : "Read Again",
                    systemImage: "text.viewfinder", action: read
                )
                .disabled(reading != nil)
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
                        Text("Receipt total \((Decimal(total) / 100).usd)").foregroundStyle(.secondary)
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
        .problem($error)
        .onDisappear { task?.cancel() }
    }

    private func read() {
        guard let asset = link.asset, let data = asset.originalData else {
            error = "Original missing."
            return
        }
        reading = link.id
        task = Task {
            defer { reading = nil }
            var result = ""
            var failure = ""
            do {
                result = try await Recognition.read(data, pdf: asset.type == "com.adobe.pdf")
                if result.isEmpty { failure = "No text found. Try a clearer image." }
            } catch { failure = error.localizedDescription }
            guard !Task.isCancelled, link.modelContext != nil, !link.isDeleted else { return }
            do {
                try storage.write {
                    if !result.isEmpty { link.recognizedText = result }
                    link.recognitionError = failure
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}
