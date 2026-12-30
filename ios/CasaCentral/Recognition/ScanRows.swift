import PDFKit
import SwiftUI

struct ScanThumbnail: View {
    let link: Assignment
    @State private var image: CGImage?

    var body: some View {
        Color(uiColor: .tertiarySystemFill)
            .frame(width: 50, height: 64)
            .overlay {
                if let image {
                    Image(uiImage: link.previewRotation.applying(to: UIImage(cgImage: image)))
                        .resizable().scaledToFit()
                } else {
                    Image(systemName: "doc").foregroundStyle(.secondary)
                }
            }
            .clipShape(.rect(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.quaternary) }
            .accessibilityHidden(true)
            .task(id: link.id) {
                image = nil
                guard let asset = link.asset, let bytes = asset.originalData else { return }
                let pdf = asset.type == "com.adobe.pdf"
                let preview = await Task.detached(priority: .utility) { [pdf] in
                    if pdf {
                        return PDFDocument(data: bytes)?.page(at: 0)?
                            .thumbnail(of: CGSize(width: 160, height: 210), for: .mediaBox).cgImage
                    }
                    return Original.thumbnail(bytes, size: 240)
                }.value
                if !Task.isCancelled { image = preview }
            }
    }
}

struct ScanActions: View {
    @Environment(Storage.self) private var storage
    let link: Assignment
    let reader: ScanReader
    @Binding var showingText: Bool

    var body: some View {
        Button("Review details", systemImage: "checklist") {
            reader.session = ScanSession(role: link.role, scans: [link])
        }
        Button("Read Again", systemImage: "text.viewfinder") {
            reader.read(link, storage: storage)
            reader.session = ScanSession(role: link.role, scans: [link])
        }
        .disabled(reader.pending.contains(link.id))
        if !link.recognizedText.isEmpty {
            Button("Extracted Text", systemImage: "text.alignleft") { showingText = true }
        }
    }
}

struct ExtractedText: View {
    @Environment(\.dismiss) private var dismiss
    let text: String

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .navigationTitle("Extracted Text").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

struct ReceiptRow: View {
    @Environment(Storage.self) private var storage
    let link: Assignment
    let reader: ScanReader
    let open: () -> Void
    @State private var name = ""
    @State private var renaming = false
    @State private var deleting = false
    @State private var showingText = false
    @State private var error: String?
    @State private var fields = ReceiptFields("")

    private var pdf: Bool { link.asset?.type == "com.adobe.pdf" }
    private var title: String {
        fields.title(customName: link.receiptName, pdf: pdf)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button(action: open) {
                    HStack(spacing: 10) {
                        ScanThumbnail(link: link)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title).font(.subheadline.weight(.semibold)).lineLimit(2)
                            if reader.pending.contains(link.id) {
                                ProgressView("Reading…").controlSize(.small).font(.caption)
                            } else if let value = fields.date, let date = CalendarField.decode(value) {
                                Text(date, format: .dateTime.month().day().year())
                                    .font(.caption).foregroundStyle(.secondary)
                            } else if let captured = link.asset?.captured {
                                Text("Added \(captured.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open Receipt")
                .accessibilityValue(title)
                Menu {
                    Button("Rename", systemImage: "pencil") {
                        name = title
                        renaming = true
                    }
                    ScanActions(link: link, reader: reader, showingText: $showingText)
                    Button("Delete Receipt", systemImage: "trash", role: .destructive) { deleting = true }
                } label: {
                    Label("Receipt Options", systemImage: "ellipsis.circle")
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                }
                .buttonStyle(.borderless)
            }
            if !link.recognitionError.isEmpty {
                Text(link.recognitionError).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .onChange(of: link.recognizedText, initial: true) { fields = ReceiptFields(link.recognizedText) }
        .task(id: link.id) {
            // Derive the preview direction once for receipts saved before orientation was recorded.
            if !pdf, link.scanQuarterTurns == nil, !reader.pending.contains(link.id) {
                reader.read(link, storage: storage, orientationOnly: true)
            }
        }
        .alert("Rename Receipt", isPresented: $renaming) {
            TextField("Receipt name", text: $name)
            Button("Save") {
                do {
                    try storage.write { link.receiptName = name.trimmed }
                } catch { self.error = error.localizedDescription }
            }
            .disabled(name.trimmed.isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .modifier(DeleteConfirmation(name: "Receipt", showing: $deleting) { try storage.remove([link]) })
        .sheet(isPresented: $showingText) { ExtractedText(text: link.recognizedText) }
        .problem($error)
    }
}
