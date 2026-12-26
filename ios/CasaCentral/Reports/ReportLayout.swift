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
    func layout() throws {
        try summary()
        for room in home.rooms {
            try Task.checkCancellation()
            try table(room)
            let items = room.items
            for (index, item) in items.enumerated() {
                try Task.checkCancellation()
                try detail(item, room, index + 1, items.count)
            }
            if options.photos {
                let unassigned = try Evidence.expand(room.pending, label: "Unassigned photo", owner: room.name)
                more(unassigned) {
                    page("\(home.name) · \(room.name)")
                    text("\(room.name) · unassigned photos", 48, 40, 516, 20, heading)
                    rule(72, dark: true)
                    text(
                        "Not labeled as items. Excluded from item counts and values.", 48, 86, 516, 9, dim: true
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
                slot([Evidence(cover)], top: y, height: 190, captions: false)
                y += 206
            } else if home.coverID != nil {
                throw InventoryError("The property cover is missing.")
            }
            let dates = [home.start, home.end == home.start ? "" : home.end].filter { !$0.isEmpty }
            let blocks = [
                ("HOMEOWNER", [home.client.recorded, home.phone.recorded, home.email.recorded]),
                ("PROPERTY ADDRESS", [home.address.recorded]),
                (
                    "INVENTORY TAKEN",
                    [
                        dates.map(\.reportDate).joined(separator: " – ").recorded,
                        "Prepared by \(options.organizer.recorded)", options.business.recorded,
                    ]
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
        } else {
            text(home.address, 48, y, 516, 10, dim: true)
            y += 25
        }
        let items = home.items
        let needs = items.filter { !$0.reviewed }.count
        if needs > 0 || home.pending > 0 {
            if y > 668 { page(footer) }
            let needText = needs == 1 ? "1 item record needs details." : "\(needs) item records need details."
            let photoText =
                home.pending == 1 ? "1 unassigned photo is" : "\(home.pending) unassigned photos are"
            let note = "PARTIAL INVENTORY · \(needText) \(photoText) excluded from item counts and values."
            for row in wrap(note, width: 516, font: regular.withSize(9)) {
                text(row, 48, y, 516, 9, dim: true)
                y += 14
            }
            y += 10
        }
        func header() {
            if y + 65 > 718 { page(footer) }
            text("Summary by room", 48, y, 516, 13, bold)
            y += 25
            text("Room", 48, y, 320, 10, bold, dim: true)
            text("Items", 370, y, 68, 10, bold, dim: true, right: true)
            text("Purchase total", 444, y, 120, 10, bold, dim: true, right: true)
            y += 22
            rule(y - 4)
        }
        header()
        for room in home.rooms {
            if y + 25 > 718 { header() }
            text(room.name, 48, y, 320, 11)
            text(String(room.items.count), 370, y, 68, 11, right: true)
            text(room.total.usd, 444, y, 120, 11, right: true)
            y += 25
            rule(y - 5)
        }
        if y + 65 > 718 { header() }
        rule(y - 5, dark: true)
        text("Total", 48, y + 3, 320, 11, bold)
        text(String(items.count), 370, y + 3, 68, 11, bold, right: true)
        text(home.total.usd, 444, y + 3, 120, 11, bold, right: true)
        let missing = items.filter { $0.cents == nil }.count
        text(
            "\(missing) without a recorded purchase price. Totals use per-unit price × quantity. Unknown prices are excluded.",
            48, y + 30, 516, 9, dim: true)
    }

    private func table(_ room: Room) throws {
        let items = room.items
        func start() {
            page("Photos and receipts for each item are on the pages after this table.")
            text(room.name, 48, 40, 240, 20, heading)
            text(
                "\(home.name) · \(items.count) \(items.count == 1 ? "item" : "items") · \(room.total.usd)", 304,
                50, 260, 10, dim: true, right: true
            )
            rule(72, dark: true)
            y = 86
        }
        func header() {
            text("Photo", 48, y, 40, 9, bold, dim: true)
            text("Item", 90, y, 190, 9, bold, dim: true)
            text("Qty", 285, y, 32, 9, bold, dim: true, right: true)
            text("Purchased", 329, y, 72, 9, bold, dim: true)
            text("Price", 404, y, 96, 9, bold, dim: true, right: true)
            text("Receipt", 512, y, 52, 9, bold, dim: true, right: true)
            y += 22
            rule(y - 4)
        }
        start()
        if options.overviews {
            let images = try Evidence.expand(room.overviews, label: "Overview", owner: room.name)
            for (index, image) in images.enumerated() {
                if index % 4 == 0 {
                    if y + 120 > 718 { start() }
                    text("ROOM OVERVIEW", 48, y, 516, 9, bold, dim: true)
                    y += 20
                }
                slot(
                    [image], x: 48 + CGFloat(index % 4) * 130.5, top: y, width: 124.5, height: 84,
                    captions: false)
                if index % 4 == 3 || index == images.count - 1 { y += 100 }
            }
        }
        if y + 66 > 718 { start() }
        header()
        if items.isEmpty { text("No item records yet.", 48, y + 8, 516, 10, dim: true) }
        for item in items {
            if y + 44 > 718 {
                start()
                header()
            }
            if options.photos, let photo = item.cover {
                slot([Evidence(photo)], top: y + 5, width: 32, height: 32, captions: false)
            } else {
                text("—", 58, y + 12, 28, 10, dim: true)
            }
            text(item.title, 90, y + 10, 190, 10, bold)
            text(String(item.quantity), 285, y + 10, 32, right: true)
            text(item.purchased.reportDate, 329, y + 10, 72, 9)
            text(price(item), 404, y + 10, 96, right: true)
            text(item.receipts.isEmpty ? "None" : "Yes", 512, y + 10, 52, right: true)
            y += 44
            rule(y - 2)
        }
    }

    private func price(_ item: Belonging) -> String { item.cents.map { (Decimal($0) / 100).usd } ?? "—" }

    private func detail(_ item: Belonging, _ room: Room, _ number: Int, _ count: Int) throws {
        func start(_ extra: String = "") {
            page("\(home.name) · \(room.name)")
            let label = "\(room.name) · Item \(number) of \(count)" + (extra.isEmpty ? "" : " · " + extra)
            text(label.uppercased(), 48, 40, 516, 9, bold, dim: true)
            text(item.title, 48, 54, extra.isEmpty ? 362 : 516, 22, heading)
            if extra.isEmpty {
                text("PURCHASE PRICE", 424, 40, 140, 9, bold, dim: true, right: true)
                text(price(item), 424, 54, 140, 22, heading, right: true)
            }
            rule(89, dark: true)
            y = 103
        }
        var photos = options.photos ? try Evidence.expand(item.photos, label: "Photo", owner: item.title) : []
        var receipts =
            options.receipts ? try Evidence.expand(item.receipts, label: "Receipt", owner: item.title) : []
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
        start()
        slot(first, top: y, height: 387)
        y += 416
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
        text(note, 48, 691, 516, 9, dim: true)
        more(photos + receipts) { start("more photos") }
        while columns.contains(where: { !$0.isEmpty }) {
            start("more details")
            drawColumns(&columns, limit: 718)
        }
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
        }
    }

    private func more(_ media: [Evidence], header: () -> Void) {
        for i in stride(from: 0, to: media.count, by: 2) {
            header()
            let pair = Array(media[i...].prefix(2))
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
