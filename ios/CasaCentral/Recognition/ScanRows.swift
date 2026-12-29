import PDFKit
import SwiftUI

struct ScanThumbnail: View {
    let id: UUID
    let data: () -> Data?
    var pdf = false
    @State private var image: CGImage?

    var body: some View {
        Color(uiColor: .tertiarySystemFill)
            .frame(width: 50, height: 64)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else {
                    Image(systemName: "doc").foregroundStyle(.secondary)
                }
            }
            .clipShape(.rect(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.quaternary) }
            .accessibilityHidden(true)
            .task(id: id) {
                image = nil
                guard let bytes = data() else { return }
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

struct ScanSuggestion: View {
    let action: LocalizedStringKey
    let value: String
    var caption: LocalizedStringKey?
    var undoLabel: LocalizedStringKey?
    let use: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 12))
        VStack(spacing: 0) {
            Divider()
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    if let caption { Text(caption).font(.caption).foregroundStyle(.secondary) }
                    Text(value).font(.subheadline).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: use) {
                    HStack(spacing: 4) {
                        if undoLabel != nil { Image(systemName: "checkmark") }
                        Text(action)
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .layoutPriority(1)
                .accessibilityLabel(Text(undoLabel ?? action))
                .accessibilityValue(value)
            }
            .padding(.top, 4)
        }
    }
}

private struct ReceiptTextSuggestion: View {
    let action: LocalizedStringKey
    let undoLabel: LocalizedStringKey
    let suggestion: String
    var displayValue: String?
    @Binding var current: String
    @State private var previous: String?

    var body: some View {
        let canUndo = previous != nil && current == suggestion
        if canUndo || current.trimmed != suggestion {
            ScanSuggestion(
                action: canUndo ? "Undo" : action, value: displayValue ?? suggestion,
                undoLabel: canUndo ? undoLabel : nil
            ) {
                if canUndo, let previous {
                    current = previous
                    self.previous = nil
                } else {
                    previous = current
                    current = suggestion
                }
            }
            .onChange(of: current) { if current != suggestion { previous = nil } }
        }
    }
}

struct ReceiptRow: View {
    @Environment(Storage.self) private var storage
    let link: Assignment
    @Binding var draft: ItemDraft
    let reader: ReceiptReader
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
                        ScanThumbnail(id: link.id, data: { link.asset?.originalData }, pdf: pdf)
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
                    Button("Read Again", systemImage: "text.viewfinder") {
                        reader.read(link, storage: storage, draft: $draft)
                    }.disabled(reader.pending.contains(link.id))
                    if !link.recognizedText.isEmpty {
                        Button("Extracted Text", systemImage: "text.alignleft") { showingText = true }
                    }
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
            if let store = fields.store {
                ReceiptTextSuggestion(
                    action: "Set store", undoLabel: "Undo store change", suggestion: store, current: $draft.store)
                    .id(store)
            }
            if let date = fields.date, let decoded = CalendarField.decode(date) {
                ReceiptTextSuggestion(
                    action: "Set date", undoLabel: "Undo date change", suggestion: date,
                    displayValue: decoded.formatted(date: .abbreviated, time: .omitted), current: $draft.purchased)
                    .id(date)
            }
            if let total = fields.total {
                ReceiptPrice(total: total, draft: $draft)
                    .id(total)
            }
        }
        .padding(.vertical, 6)
        .onChange(of: link.recognizedText, initial: true) { fields = ReceiptFields(link.recognizedText) }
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
        .sheet(isPresented: $showingText) {
            NavigationStack {
                ScrollView {
                    Text(link.recognizedText).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding()
                }
                .navigationTitle("Extracted Text").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { showingText = false } }
            }
        }
        .problem($error)
    }
}

struct ReceiptPrice: View {
    let total: Int
    @Binding var draft: ItemDraft
    @State private var confirming = false
    @State private var change: (previous: String, applied: String)?

    static func price(cents: Int, units: Int) -> String {
        let value = cents / units + (cents % units * 2 >= units ? 1 : 0)
        return (Decimal(value) / 100).description
    }

    var body: some View {
        let amount = (Decimal(total) / 100).usd
        let canUndo = change?.applied == draft.price
        let price = canUndo ? (Decimal(string: draft.price) ?? 0).usd : ""
        ScanSuggestion(
            action: canUndo ? "\(price) · Undo" : "Set price…", value: amount,
            caption: "Receipt total", undoLabel: canUndo ? "Undo price change" : nil
        ) {
            if canUndo, let change {
                draft.price = change.previous
                self.change = nil
            } else {
                confirming = true
            }
        }
        .onChange(of: draft.price) { if change?.applied != draft.price { change = nil } }
        .confirmationDialog("Apply \(amount)?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Use as Unit Price") { apply(Self.price(cents: total, units: 1)) }
            if let count = Int(draft.quantity), (2...99999).contains(count) {
                let split = Self.price(cents: total, units: count)
                let unitPrice = (Decimal(string: split) ?? 0).usd
                Button("Divide by \(count) · \(unitPrice) each") { apply(split) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Use only if this receipt covers this item alone. Unit prices round to the nearest cent.")
        }
    }

    private func apply(_ price: String) {
        guard draft.price != price else { return }
        change = (draft.price, price)
        draft.price = price
    }
}
