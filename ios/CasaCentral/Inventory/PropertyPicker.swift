import SwiftData
import SwiftUI

struct PropertyTitle: View {
    let home: Home
    let columnWidth: CGFloat
    let select: (UUID) -> Void
    @State private var choosing = false

    var body: some View {
        Button {
            choosing = true
        } label: {
            HStack(spacing: 6) {
                Text(home.name)
                    .font(.title2.bold())
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.down.circle.fill")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
                    .font(.body)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.primary)
            // Reserve space for the native sidebar toggle and keep the toolbar from sizing this as an icon.
            .frame(maxWidth: max(0, columnWidth - 90), minHeight: 44, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.leading, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Switch property")
        .accessibilityValue(home.name)
        .popover(isPresented: $choosing, arrowEdge: .top) {
            PropertyPicker(currentID: home.id) { id in
                choosing = false
                select(id)
            }
            // A regular iPad window can give its sidebar a compact size class.
            .frame(idealWidth: 360, idealHeight: 470)
            .presentationBackground(.background)
            .presentationCompactAdaptation(.sheet)
            .presentationDetents([.medium, .large])
        }
    }
}

private struct PropertyPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Home.created, order: .reverse) private var homes: [Home]
    let currentID: UUID
    let select: (UUID) -> Void
    @State private var search = ""
    @State private var adding = false
    @State private var newID: UUID?

    private var results: [Home] {
        let term = search.trimmed
        return term.isEmpty
            ? homes
            : homes.filter {
                [$0.name, $0.address, $0.client].joined(separator: " ").localizedStandardContains(term)
            }
    }

    var body: some View {
        let matches = results
        VStack(spacing: 0) {
            HStack {
                Text("Properties").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
            }.padding(.horizontal).padding(.top)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Name, address or client", text: $search)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !search.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { search = "" }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(.quaternary, in: Capsule())
            .padding(.horizontal).padding(.vertical, 10)
            List(matches) { property in
                Button {
                    select(property.id)
                } label: {
                    PropertyRow(home: property, selected: currentID == property.id)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(currentID == property.id ? .isSelected : [])
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.immediately)
            .overlay {
                if matches.isEmpty { ContentUnavailableView.search(text: search) }
            }
            Divider()
            Button {
                adding = true
            } label: {
                Label("Add Property", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
                    .contentShape(.rect)
            }
            .keyboardShortcut("n")
        }
        .sheet(
            isPresented: $adding,
            onDismiss: {
                if let newID { select(newID) }
            }
        ) {
            PropertyForm { newID = $0 }
        }
    }
}

private struct PropertyRow: View {
    let home: Home
    let selected: Bool

    var body: some View {
        let items = home.items
        let pending = home.pending
        let remaining = items.filter { !$0.reviewed }.count
        HStack(spacing: 12) {
            Thumbnail(asset: home.cover, symbol: "house.fill", side: 50)
            VStack(alignment: .leading, spacing: 3) {
                Text(home.name).font(.headline)
                if !home.address.isEmpty || !home.client.isEmpty {
                    Text(home.address.isEmpty ? home.client : home.address)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Text("\(home.total.usd) · \(items.count) \(items.count == 1 ? "item" : "items")")
                    .font(.caption).foregroundStyle(.secondary)
                if home.ready {
                    Label("Report ready", systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(.tint)
                } else if pending + remaining > 0 {
                    Text("\(pending) to label · \(remaining) to review")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if selected {
                Image(systemName: "checkmark").font(.headline).foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 3)
        .contentShape(.rect)
    }
}
