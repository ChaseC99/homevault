import SwiftUI

struct ItemFilter: Equatable {
    enum Review: String, CaseIterable {
        case all = "All items"
        case pending = "Needs review"
        case reviewed = "Reviewed"
    }
    enum Order: String, CaseIterable {
        case review = "Unreviewed first"
        case az = "Name A–Z"
        case za = "Name Z–A"
        case cheap = "Unit price ↑"
        case costly = "Unit price ↓"
        case few = "Quantity ↑"
        case many = "Quantity ↓"
    }

    var search = ""
    var review = Review.all
    var category: String?
    var order = Order.review

    static func categories(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.map(\.trimmed).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func results(_ items: [Belonging]) -> [Belonging] {
        let query = search.trimmed
        return items.filter { item in
            if review != .all && item.reviewed != (review == .reviewed) { return false }
            if let category, item.category.trimmed.caseInsensitiveCompare(category) != .orderedSame {
                return false
            }
            return query.isEmpty
                || [item.title, item.serial, item.category, item.brand, item.modelName, item.notes]
                    .joined(separator: " ").localizedStandardContains(query)
        }.sorted { a, b in
            switch order {
            case .review: return !a.reviewed && b.reviewed
            case .cheap, .costly:
                if a.cents != b.cents {
                    guard let x = a.cents, let y = b.cents else { return a.cents != nil }
                    return order == .cheap ? x < y : x > y
                }
            case .few, .many:
                if a.quantity != b.quantity {
                    return order == .few ? a.quantity < b.quantity : a.quantity > b.quantity
                }
            case .az, .za: break
            }
            return a.title.localizedStandardCompare(b.title)
                == (order == .za ? .orderedDescending : .orderedAscending)
        }
    }
}

struct ItemList: View {
    let room: Room
    @Binding var editor: Belonging?
    @Binding var reviewing: Bool
    @Binding var readingPosition: UUID?
    let viewportCenter: CGFloat
    @State private var filter = ItemFilter()

    var body: some View {
        let items = room.items
        let results = filter.results(items)
        Section {
            if room.remaining > 0 {
                Button("Review Items (\(room.remaining))", systemImage: "checklist") { reviewing = true }
            }
            HStack(spacing: 16) {
                TextField("Search items", text: $filter.search)
                Menu {
                    Picker("Review status", selection: $filter.review) {
                        ForEach(ItemFilter.Review.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Category", selection: $filter.category) {
                        Text("All categories").tag(nil as String?)
                        Text("Uncategorized").tag(Optional(""))
                        ForEach(ItemFilter.categories(items.map(\.category)), id: \.self) {
                            Text($0).tag(Optional($0))
                        }
                    }
                } label: {
                    Label(
                        "Filter items",
                        systemImage: filter.category != nil || filter.review != .all
                            ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                Menu {
                    Picker("Sort items", selection: $filter.order) {
                        ForEach(ItemFilter.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Label("Sort items", systemImage: "arrow.up.arrow.down")
                }
            }.labelStyle(.iconOnly).buttonStyle(.borderless)
            if filter != ItemFilter() {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(results.count) of \(items.count) · \(filter.order.rawValue)")
                        if filter.review != .all { Text(filter.review.rawValue) }
                        if let category = filter.category {
                            Text(category.isEmpty ? "Uncategorized" : category)
                        }
                    }.font(.caption)
                    Spacer()
                    Button("Reset") { filter = ItemFilter() }.buttonStyle(.borderless)
                }
            }
            if results.isEmpty { ContentUnavailableView("No matching items", systemImage: "magnifyingglass") }
            ForEach(results, id: \.id) { item in
                Button {
                    editor = item
                } label: {
                    ItemRow(item: item)
                }
                .foregroundStyle(.primary)
                .id(item.id)
                // Remember a stable item rather than a pixel offset that changes on resize.
                .onGeometryChange(for: Bool.self) { geometry in
                    let frame = geometry.frame(in: .global).insetBy(dx: 0, dy: -10)
                    return frame.minY <= viewportCenter && viewportCenter <= frame.maxY
                } action: { centered in
                    if centered { readingPosition = item.id }
                }
            }
        } header: {
            Text("Items (\(items.count))")
        }
    }
}

struct ItemRow: View {
    let item: Belonging
    var body: some View {
        HStack(spacing: 12) {
            Thumbnail(asset: item.cover, side: 54)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.headline)
                Text(item.cents == nil ? "Price not recorded" : item.total.usd)
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("\(item.photos.count) \(item.photos.count == 1 ? "photo" : "photos")").font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(item.reviewed ? "Reviewed" : "Needs review").font(.caption.bold())
                .foregroundStyle(item.reviewed ? Color.accentColor : Color.primary)
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(
                    (item.reviewed ? Color.accentColor : .orange).opacity(0.14), in: .rect(cornerRadius: 10))
        }
    }
}

struct ReviewSession: View {
    @Environment(\.dismiss) private var dismiss
    @State private var queue: [Belonging]

    init(items: [Belonging]) {
        _queue = State(initialValue: items.filter { !$0.reviewed })
    }

    var body: some View {
        if let item = queue.first {
            ItemEditor(
                item: item, remaining: queue.count,
                next: {
                    if queue.count > 1 { queue.removeFirst() } else { dismiss() }
                }
            ).id(item.id)
        } else {
            ContentUnavailableView("All items reviewed", systemImage: "checkmark.circle")
                .onAppear { dismiss() }
        }
    }
}
