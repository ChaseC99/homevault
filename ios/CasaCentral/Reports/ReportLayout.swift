import UIKit

extension String {
    fileprivate var recorded: String { trimmed.isEmpty ? "—" : trimmed }
    fileprivate var reportDate: String {
        let parts = split(separator: "-")
        guard parts.count == 3 else { return "—" }
        return "\(parts[1])-\(parts[2])-\(parts[0])"
    }
}

extension ReportWriter {
    func layout(rotations: ReceiptRotations) async throws {
        try summary()
        for room in home.rooms {
            try Task.checkCancellation()
            try await table(room)
            let items = room.items
            var nextDetailTop: CGFloat?
            for (index, item) in items.enumerated() {
                try Task.checkCancellation()
                nextDetailTop = try await detail(
                    item, room, index + 1, items.count, rotations: rotations, availableTop: nextDetailTop)
            }
            if options.photos {
                let unassigned = try await Evidence.expand(room.pending, label: "Photo to sort", owner: room.name)
                more(unassigned) { _ in
                    page("\(home.name) · \(room.name)")
                    text("\(room.name) · Photos to Sort", 48, 40, 516, 20, heading)
                    rule(72, dark: true)
                    text(
                        "These photos are excluded from item counts and values.", 48, 86, 516, 9, dim: true
                    )
                    y = 111
                }
            }
        }
    }

    private func summary() throws {
        let footer = "Purchase prices from receipts or owner records."
        page(footer)
        text(home.name, 48, 40, 334, 26, heading)
        let now = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: .now)
        let generated = String(format: "%02d-%02d-%04d", now.month ?? 0, now.day ?? 0, now.year ?? 0)
        text("Generated \(generated)", 392, 54, 172, 10, dim: true, right: true)
        y = 86
        if options.cover {
            if let cover = home.cover {
                slot([Evidence(cover, owner: "\(home.name) cover")], top: y, height: 190, captions: false)
                y += 206
            } else if home.coverID != nil {
                throw InventoryError("The property cover is missing.")
            }
            let dates = [home.start, home.end == home.start ? "" : home.end].filter { !$0.isEmpty }
            let organizerContact = [options.organizerPhone.formattedPhone.trimmed, options.organizerEmail.trimmed]
                .filter { !$0.isEmpty }
            let blocks = [
                ("HOMEOWNER", [home.client.recorded, home.phone.formattedPhone.recorded, home.email.recorded]),
                ("PROPERTY ADDRESS", [home.address.recorded]),
                (
                    "INVENTORY TAKEN",
                    [
                        dates.map(\.reportDate).joined(separator: " – ").recorded,
                        "Prepared by \(options.organizer.recorded)", options.business.recorded,
                    ] + organizerContact
                ),
            ]
            let width: CGFloat = 476 / 3
            var columns = blocks.map { $0.1.flatMap { wrap($0, width: width) } }
            repeat {
                var bottom = y
                for i in columns.indices {
                    let x = 48 + CGFloat(i) * (width + 20)
                    rule(y, x, width, dark: true)
                    text(blocks[i].0, x, y + 7, width, 9, bold, dim: true)
                    var top = y + 24
                    while !columns[i].isEmpty && top + 15 < 718 {
                        text(columns[i].removeFirst(), x, top, width, 10, top == y + 24 ? bold : regular)
                        top += 15
                    }
                    bottom = max(bottom, top)
                }
                y = bottom + 20
                if columns.contains(where: { !$0.isEmpty }) { page(footer) }
            } while columns.contains(where: { !$0.isEmpty })
        }
        let items = home.items
        let pending = home.pending
        if pending > 0 {
            if y > 668 { page(footer) }
            let note = options.photos
                ? "PARTIAL INVENTORY · Photos to Sort (\(pending)) excluded from item counts and values."
                : "PARTIAL INVENTORY · Only recorded items are counted."
            for row in wrap(note, width: 516, font: regular.withSize(9)) {
                text(row, 48, y, 516, 9, dim: true)
                y += 14
            }
            y += 10
        }
        if y + 130 > 718 { page(footer) }
        rule(y, dark: true)
        text("Total", 48, y + 7, 260, 15, bold)
        text("\(items.count) \(items.count == 1 ? "item" : "items")", 310, y + 10, 100, 11, bold, right: true)
        text(home.total.usd, 418, y + 6, 146, 16, bold, right: true)
        let missing = items.filter { $0.cents == nil }.count
        text(
            "\(missing) without a recorded purchase price. Totals use per-unit price × quantity. Unknown prices are excluded.",
            48, y + 32, 516, 9, dim: true)
        y += 60

        let rooms = home.rooms.map { SummaryRow(name: $0.name, items: $0.items) }
        let grouped = Dictionary(grouping: items) { item in
            let category = item.category.trimmed
            return category.isEmpty ? "uncategorized" : category.lowercased()
        }
        let categories = grouped.map { key, group in
            let name = key == "uncategorized" ? "Uncategorized" : group[0].category.trimmed
            return SummaryRow(name: name, items: group)
        }.sorted { a, b in
            if a.name == "Uncategorized" { return false }
            if b.name == "Uncategorized" { return true }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }

        // Keep the two breakdowns together and repeat only the headers that still have rows.
        var roomRows = rooms[...]
        var categoryRows = categories[...]
        repeat {
            try Task.checkCancellation()
            let paired = !roomRows.isEmpty && !categoryRows.isEmpty
            let width: CGFloat = paired ? 248 : 516
            drawSummary(&roomRows, title: "Summary by room", label: "Room", x: 48, width: width)
            drawSummary(
                &categoryRows, title: "Summary by category", label: "Category",
                x: paired ? 316 : 48, width: width)
            if !roomRows.isEmpty || !categoryRows.isEmpty { page(footer) }
        } while !roomRows.isEmpty || !categoryRows.isEmpty
    }

    private struct SummaryRow {
        let name: String
        let count: Int
        let total: Decimal

        init(name: String, items: [Belonging]) {
            self.name = name
            count = items.count
            total = items.reduce(0) { $0 + $1.total }
        }
    }

    private func drawSummary(
        _ rows: inout ArraySlice<SummaryRow>, title: String, label: String, x: CGFloat, width: CGFloat
    ) {
        guard !rows.isEmpty else { return }
        let nameWidth = width - 124
        let countX = x + width - 120
        let priceX = x + width - 80
        text(title, x, y, width, 13, bold)
        text(label, x, y + 24, nameWidth, 9, bold, dim: true)
        text("Items", countX, y + 24, 34, 9, bold, dim: true, right: true)
        text("Purchase total", priceX, y + 24, 80, 9, bold, dim: true, right: true)
        var top = y + 46
        rule(top - 5, x, width)
        while let row = rows.first {
            let lines = wrap(row.name, width: nameWidth)
            let height = CGFloat(lines.count) * 13 + 8
            if top + height > 718 && top > y + 46 { break }
            // Fit even a single exceptionally long custom name on a fresh page.
            let display = top + height <= 718 ? lines : [row.name]
            text(String(row.count), countX, top, 34, 10, right: true)
            text(row.total.usd, priceX, top, 80, 10, right: true)
            for line in display {
                text(line, x, top, nameWidth, 10)
                top += 13
            }
            top += 8
            rule(top - 5, x, width)
            rows.removeFirst()
        }
    }

    private func table(_ room: Room) async throws {
        let itemX: CGFloat = options.photos ? 90 : 48
        let rowHeight: CGFloat = options.photos ? 44 : 32
        let items = room.items
        func start() {
            page("\(home.name) · \(room.name)")
            text(room.name, 48, 40, 240, 20, heading)
            text(
                "\(home.name) · \(items.count) \(items.count == 1 ? "item" : "items") · \(room.total.usd)", 304,
                50, 260, 10, dim: true, right: true
            )
            rule(72, dark: true)
            y = 86
        }
        func header() {
            if options.photos { text("Photo", 48, y, 40, 9, bold, dim: true) }
            text("Item", itemX, y, 280 - itemX, 9, bold, dim: true)
            text("Qty", 285, y, 32, 9, bold, dim: true, right: true)
            text("Purchased", 329, y, 72, 9, bold, dim: true)
            text("Price", 404, y, 96, 9, bold, dim: true, right: true)
            text("Receipt", 512, y, 52, 9, bold, dim: true, right: true)
            y += 22
            rule(y - 4)
        }
        start()
        if options.overviews {
            let images = try await Evidence.expand(room.overviews, label: "Overview", owner: room.name)
            let columns = images.count == 1 ? 1 : 2
            let width: CGFloat = columns == 1 ? 516 : 252
            let height: CGFloat = columns == 1 ? 300 : 186
            for index in stride(from: 0, to: images.count, by: columns) {
                if y + height > 718 { start() }
                if index == 0 || y == 86 {
                    text("ROOM OVERVIEW", 48, y, 516, 9, bold, dim: true)
                    y += 20
                }
                for (column, image) in images[index...].prefix(columns).enumerated() {
                    let left = 48 + CGFloat(column) * (width + 12)
                    slot([image], x: left, top: y, width: width, height: height, captions: false)
                }
                y += height + 12
            }
        }
        if y + 22 + rowHeight > 718 { start() }
        header()
        if items.isEmpty { text("No item records yet.", 48, y + 8, 516, 10, dim: true) }
        for item in items {
            if y + rowHeight > 718 {
                start()
                header()
            }
            if options.photos, let photo = item.cover {
                slot([Evidence(photo, owner: "\(room.name) · \(item.title)")], top: y + 5, width: 32, height: 32, captions: false)
            } else if options.photos {
                text("—", 58, y + 12, 28, 10, dim: true)
            }
            text(item.title, itemX, y + 10, 280 - itemX, 10, bold)
            text(String(item.quantity), 285, y + 10, 32, right: true)
            text(item.purchased.reportDate, 329, y + 10, 72, 9)
            text(price(item), 404, y + 10, 96, right: true)
            text(item.receipts.isEmpty ? "None" : "Yes", 512, y + 10, 52, right: true)
            y += rowHeight
            rule(y - 2)
        }
    }

    private func price(_ item: Belonging) -> String { item.cents.map { (Decimal($0) / 100).usd } ?? "—" }

    private func detail(
        _ item: Belonging, _ room: Room, _ number: Int, _ count: Int,
        rotations: ReceiptRotations, availableTop: CGFloat?
    ) async throws -> CGFloat? {
        func start(_ extra: String = "", top: CGFloat? = nil) {
            if let top {
                y = top
            } else {
                page("\(home.name) · \(room.name)")
            }
            let label = "\(room.name) · Item \(number) of \(count)" + (extra.isEmpty ? "" : " · " + extra)
            text(label.uppercased(), 48, y, 516, 9, bold, dim: true)
            text(item.title, 48, y + 14, extra.isEmpty ? 362 : 516, 22, heading)
            if extra.isEmpty {
                text("PURCHASE PRICE", 424, y, 140, 9, bold, dim: true, right: true)
                text(price(item), 424, y + 14, 140, 22, heading, right: true)
            }
            y += 49
        }
        var photos = options.photos ? try await Evidence.expand(item.photos, label: "Photo", owner: "\(room.name) · \(item.title)") : []
        var receipts = options.receipts
            ? try await Evidence.expand(item.receipts, label: "Receipt", owner: "\(room.name) · \(item.title)", rotations: rotations)
            : []
        var first = [Evidence]()
        if !photos.isEmpty {
            first.append(photos.removeFirst())
            if first[0].portrait {
                if photos.first?.portrait == true {
                    first.append(photos.removeFirst())
                } else if photos.isEmpty && receipts.count == 1 {
                    first.append(receipts.removeFirst())
                }
            }
        } else if !receipts.isEmpty {
            first.append(receipts.removeFirst())
        }
        start(top: first.isEmpty ? availableTop : nil)
        if !first.isEmpty {
            rule(y, dark: true)
            y += 14
            slot(first, top: y, height: 387)
            y += 416
        }
        let receipt =
            item.receipts.isEmpty
            ? "None"
            : !options.receipts
                ? "Not included" : first.contains(where: \.receipt) ? "Shown above" : "With photos"
        var columns = details(item, receipt)
        drawColumns(&columns, limit: 675)
        var hints = [String]()
        if !photos.isEmpty { hints.append("\(photos.count) more photo\(photos.count == 1 ? "" : "s")") }
        if !receipts.isEmpty { hints.append("\(receipts.count) receipt\(receipts.count == 1 ? "" : "s")") }
        var note = hints.isEmpty ? "" : "Next pages: \(hints.joined(separator: " and ")), two per page."
        if columns.contains(where: { !$0.isEmpty }) { note += " Additional details follow." }
        if !note.isEmpty { text(note, 48, 691, 516, 9, dim: true) }
        more(photos + receipts) { pair in
            if pair.allSatisfy(\.receipt) {
                start("receipts")
            } else {
                start(pair.contains(where: \.receipt) ? "photo and receipt" : "more photos")
            }
            rule(y, dark: true)
            y += 14
        }
        while columns.contains(where: { !$0.isEmpty }) {
            start("more details")
            drawColumns(&columns, limit: 718)
        }
        // A text-only item can share the page if its header and standard detail rows fit.
        let nextTop = y + 24
        return first.isEmpty && nextTop + 49 + 120 <= 675 ? nextTop : nil
    }

    private typealias Row = (label: String, value: String, full: Bool, gap: CGFloat)
    private func details(_ item: Belonging, _ receipt: String) -> [ArraySlice<Row>] {
        func lines(_ label: String, _ value: String) -> [Row] {
            let lines = wrap(value, width: 98)
            return lines.enumerated().map { ($0 == 0 ? label : "", $1, false, $0 == lines.count - 1 ? 5 : 0) }
        }
        let purchase =
            lines("Price", price(item)) + lines("Date", item.purchased.reportDate) + lines("Store", item.store)
            + lines("Receipt", receipt)
        let identity =
            lines("Category", item.category) + lines("Brand", item.brand) + lines("Model", item.modelName)
            + lines("Serial #", item.serial) + lines("Quantity", String(item.quantity))
        var notes = lines("Condition", item.condition)
        notes.append(("Notes", "", true, 0))
        for row in wrap(item.notes, width: 158) { notes.append(("", row, true, 0)) }
        return [purchase[...], identity[...], notes[...]]
    }

    private func drawColumns(_ columns: inout [ArraySlice<Row>], limit: CGFloat) {
        let titles = ["PURCHASE", "IDENTIFICATION", "CONDITION & NOTES"]
        let width: CGFloat = 476 / 3
        var bottom = y
        for i in columns.indices {
            let x = 48 + CGFloat(i) * (width + 20)
            rule(y, x, width, dark: true)
            text(titles[i], x, y + 7, width, 9, bold, dim: true)
            var top = y + 25
            while !columns[i].isEmpty, top + 14 <= limit {
                let row = columns[i].removeFirst()
                if !row.label.isEmpty { text(row.label, x, top, 58, 10, dim: true) }
                let offset: CGFloat = row.full ? 0 : 60
                text(row.value, x + offset, top, width - offset, 10, row.label == "Price" ? bold : regular)
                top += 14 + row.gap
            }
            bottom = max(bottom, top)
        }
        y = bottom
    }

    private func more(_ media: [Evidence], header: ([Evidence]) -> Void) {
        for i in stride(from: 0, to: media.count, by: 2) {
            let pair = Array(media[i...].prefix(2))
            header(pair)
            if pair.count == 1 || pair.allSatisfy(\.portrait) {
                slot(pair, top: y, height: 718 - y - 15)
            } else {
                let h = (718 - y - 12) / 2 - 15
                slot([pair[0]], top: y, height: h)
                slot([pair[1]], top: y + h + 27, height: h)
            }
        }
    }
}
