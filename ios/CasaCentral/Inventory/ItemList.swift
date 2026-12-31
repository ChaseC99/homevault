import SwiftUI

struct ItemFilter: Equatable {
    enum DetailFilter: String, CaseIterable {
        case all = "All items"
        case name = "Missing name"
        case photo = "Missing photo"
        case price = "Missing price"
        case date = "Missing purchase date"
        case receipt = "Missing receipt"
        case serial = "Missing serial number"

        func includes(_ item: Belonging) -> Bool {
            switch self {
            case .all: true
            case .name: item.name.trimmed.isEmpty
            case .photo: item.photos.isEmpty || item.photos.contains(where: \.originalMissing)
            case .price: item.cents == nil
            case .date: item.purchased.trimmed.isEmpty
            case .receipt: !item.hasReceipt || item.receipts.contains(where: \.originalMissing)
            case .serial: item.serial.trimmed.isEmpty
            }
        }
    }
    enum Order: String, CaseIterable {
        case added = "Order added"
        case az = "Name A–Z"
        case za = "Name Z–A"
        case cheap = "Unit price ↑"
        case costly = "Unit price ↓"
        case few = "Quantity ↑"
        case many = "Quantity ↓"
    }

    var search = ""
    var detail = DetailFilter.all
    var category: String?
    var order = Order.added

    static func distinctNames(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.map(\.trimmed).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func results(_ items: [Belonging]) -> [Belonging] {
        let query = search.trimmed
        let matches = items.filter { item in
            guard detail.includes(item) else { return false }
            if let category, item.category.trimmed.caseInsensitiveCompare(category) != .orderedSame {
                return false
            }
            return query.isEmpty
                || [item.title, item.serial, item.category, item.brand, item.modelName, item.notes]
                    .joined(separator: " ").localizedStandardContains(query)
        }
        // Room.items stays in ascending number order for numbering and PDF pagination.
        guard order != .added else { return matches.reversed() }
        return matches.sorted { a, b in
            switch order {
            case .cheap, .costly:
                if a.cents != b.cents {
                    guard let x = a.cents, let y = b.cents else { return a.cents != nil }
                    return order == .cheap ? x < y : x > y
                }
            case .few, .many:
                if a.quantity != b.quantity {
                    return order == .few ? a.quantity < b.quantity : a.quantity > b.quantity
                }
            case .az, .za, .added: break
            }
            return a.title.localizedStandardCompare(b.title)
                == (order == .za ? .orderedDescending : .orderedAscending)
        }
    }
}

struct ItemList: View {
    let items: [Belonging]
    @Binding var readingPosition: UUID?
    let viewportCenter: CGFloat
    @State private var filter = ItemFilter()
    @State private var searching = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        let results = filter.results(items)
        Section {
            if searching {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search items", text: $filter.search)
                        .focused($searchFocused)
                        .submitLabel(.search)
                    Button("Cancel") {
                        searching = false
                        filter.search = ""
                    }
                    .buttonStyle(.borderless)
                }
            }
            if filter != ItemFilter() {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(results.count) of \(items.count) · \(filter.order.rawValue)")
                        if filter.detail != .all { Text(filter.detail.rawValue) }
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
                NavigationLink(value: RoomDestination.item(item)) {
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
            HStack(spacing: 0) {
                Text("Items").font(.headline).foregroundStyle(Color(uiColor: .label))
                Spacer()
                Button {
                    searching.toggle()
                    if !searching { filter.search = "" }
                } label: {
                    Label("Search items", systemImage: "magnifyingglass")
                        .frame(minWidth: 44, minHeight: 44)
                }
                Menu {
                    Picker("Item details", selection: $filter.detail) {
                        ForEach(ItemFilter.DetailFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Category", selection: $filter.category) {
                        Text("All categories").tag(nil as String?)
                        Text("Uncategorized").tag(Optional(""))
                        ForEach(ItemFilter.distinctNames(items.map(\.category)), id: \.self) {
                            Text($0).tag(Optional($0))
                        }
                    }
                } label: {
                    Label(
                        "Filter items",
                        systemImage: filter.category != nil || filter.detail != .all
                            ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .frame(minWidth: 44, minHeight: 44)
                }
                Menu {
                    Picker("Sort items", selection: $filter.order) {
                        ForEach(ItemFilter.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Label("Sort items", systemImage: "arrow.up.arrow.down")
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .font(.body)
            .textCase(nil)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .onChange(of: searching) { searchFocused = searching }
        }
    }
}

struct ItemRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let item: Belonging
    var body: some View {
        let count = item.photos.count
        let category = item.category.trimmed
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 10))
        HStack(spacing: 12) {
            Thumbnail(asset: item.cover, side: 54)
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.headline)
                    HStack(spacing: 6) {
                        if category.isEmpty {
                            Text("^[\(count) photo](inflect: true)")
                        } else {
                            Text("\(category) · ^[\(count) photo](inflect: true)")
                        }
                        if item.hasReceipt {
                            Image(systemName: "receipt").accessibilityLabel("Receipt attached")
                        }
                        if !item.serial.trimmed.isEmpty {
                            Image(systemName: "barcode").accessibilityLabel("Serial number added")
                        }
                    }
                    .foregroundStyle(.secondary)
                    MissingDetails(item: item)
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                if item.cents != nil {
                    Text(item.total.usd).font(.body.weight(.medium).monospacedDigit())
                        .layoutPriority(1)
                } else {
                    Text("—").foregroundStyle(.secondary).accessibilityLabel("No price")
                }
            }
        }
    }
}

struct MissingDetails: View {
    let item: Belonging

    var body: some View {
        let details = item.missingDetails
        if !details.isEmpty {
            Text("Missing \(details.formatted(.list(type: .and)))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

extension Belonging {
    var missingDetails: [String] {
        var missing: [String] = []
        if ItemFilter.DetailFilter.name.includes(self) { missing.append(String(localized: "name")) }
        if ItemFilter.DetailFilter.photo.includes(self) { missing.append(String(localized: "photo")) }
        if ItemFilter.DetailFilter.price.includes(self) { missing.append(String(localized: "price")) }
        return missing
    }
}
