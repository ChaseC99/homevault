import SwiftUI

extension Belonging {
    var availableReceipts: [Assignment] {
        guard let home = room?.home else { return [] }
        var seen = Set(receipts.compactMap { $0.asset?.id })
        return home.items.flatMap(\.receipts).sorted(by: Assignment.earlier).filter { link in
            guard let asset = link.asset, asset.home == home else { return false }
            return seen.insert(asset.id).inserted
        }.reversed()
    }
}

extension Assignment {
    var sharedReceipt: Bool {
        role == .receipt && asset?.links?.contains { $0.role == .receipt && $0.item != item } == true
    }
}

struct ExistingReceiptPicker: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let item: Belonging
    let select: (Assignment) -> Void
    @State private var receipts: [Assignment] = []
    @State private var search = ""
    @State private var error: String?

    var body: some View {
        let query = search.trimmed
        let matches = receipts.filter { link in
            query.isEmpty || [link.receiptName, link.item?.title, link.room?.name, link.item?.store,
                              link.recognizedText].contains { $0?.localizedStandardContains(query) == true }
        }
        NavigationStack {
            List(matches) { link in
                Button {
                    do {
                        select(try storage.attachReceipt(link, to: item))
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                } label: {
                    ReceiptChoice(link: link)
                }
                .buttonStyle(.plain)
            }
            .overlay {
                if receipts.isEmpty {
                    ContentUnavailableView("No other receipts", systemImage: "receipt",
                        description: Text("Receipts on other items in this property will appear here."))
                } else if matches.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $search, prompt: "Store, item or receipt")
            .navigationTitle("Use Existing Receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear { receipts = item.availableReceipts }
            .problem($error)
        }
    }
}

private struct ReceiptChoice: View {
    let link: Assignment

    var body: some View {
        let fields = ReceiptFields(link.recognizedText)
        let date = fields.date.flatMap { CalendarField.decode($0) } ?? link.asset?.captured
        HStack(spacing: 12) {
            ScanThumbnail(link: link)
            VStack(alignment: .leading, spacing: 3) {
                Text(fields.title(customName: link.receiptName, pdf: link.asset?.type == "com.adobe.pdf"))
                    .font(.headline).lineLimit(2)
                Text([link.item?.title, link.room?.name].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).lineLimit(2)
                if let date {
                    Text(date, format: .dateTime.month().day().year()).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Image(systemName: "plus.circle").foregroundStyle(.tint).accessibilityHidden(true)
        }
        .contentShape(.rect)
    }
}
