import Foundation
import PDFKit
import SwiftData
import SwiftUI
import Testing

@testable import CasaCentral

extension CasaCentralTests {
    @Test func batchRoomsCommitTogether() throws {
        var plan = [RoomPlan]()
        for kind in ["Bedroom", "Kitchen", "Bedroom"] {
            plan.append(.next(kind, home: home, pending: plan))
        }
        plan.append(.next("Custom", custom: "Sunroom", home: home, pending: plan))
        #expect(home.rooms.count == 1)
        #expect(plan.map(\.name) == ["Bedroom 2", "Kitchen", "Bedroom 3", "Sunroom"])
        storage.failNextSave = true
        #expect(throws: InventoryError.self) { try storage.addRooms(plan, to: home) }
        #expect(home.rooms.count == 1)
        _ = try storage.addRooms(plan, to: home)
        #expect(home.rooms.map(\.name) == ["Bedroom", "Bedroom 2", "Kitchen", "Bedroom 3", "Sunroom"])
    }

    @Test func coverOrderAndReclassification() throws {
        let first = try storage.save(Original(fixture()), room: room, role: .overview)
        let second = try storage.save(Original(fixture("photo-2.jpg")), room: room, role: .overview)
        try storage.write { room.coverID = second.asset?.id }
        #expect(room.overviews.map(\.id) == [second.id, first.id])
        #expect(room.progress == "Photographed · no items yet")
        try storage.returnToQueue(second)
        #expect(room.cover?.id == first.asset?.id)
        try storage.returnToQueue(first)
        #expect(room.pending.map(\.id) == [first.id, second.id])
        let item = try storage.group([first.id, second.id], in: room).item
        try storage.write {
            item.coverID = second.asset?.id
            item.reviewed = true
        }
        #expect(item.photos.map(\.id) == [second.id, first.id])
        #expect(home.ready)
        let removed = try RemovedPhoto(second, item: item)
        try storage.remove([second])
        #expect(!home.ready)
        #expect(item.photos.count == 1)
        try storage.restore(removed, to: item)
        #expect(home.ready)
        #expect(item.photos.map(\.id) == [removed.linkID, first.id])
        #expect(item.cover?.originalData == removed.data.data)
    }

    @Test func chosenCoverLeadsTheExportedItemPage() async throws {
        let item = Belonging(in: room)
        storage.context.insert(item)
        let portrait = try fixture("report-portrait.jpg")
        try storage.save(Original(portrait), room: room, role: .item, item: item)
        try storage.save(Original(fixture("report-landscape.jpg")), room: room, role: .item, item: item)
        let cover = try storage.save(Original(portrait), room: room, role: .item, item: item)
        try storage.write { item.coverID = cover.asset?.id }
        let report = try await Export.generate(
            container: storage.container, homeID: home.id, options: ReportOptions())
        defer { report.remove() }
        let page = try #require(PDFDocument(url: report.url)?.page(at: 2)?.string)
        // The two portraits only share the first page when the last shot leads.
        #expect(page.contains("Photo 2 of 3"))
    }

    @Test func undoAppendOnlyRestoresUnchangedReview() throws {
        let first = try storage.save(Original(fixture()), room: room, role: .item)
        let second = try storage.save(Original(fixture()), room: room, role: .item)
        let item = try storage.group([first.id], in: room).item
        try storage.write { item.reviewed = true }
        let change = try storage.group([second.id], in: room, into: item)
        #expect(!item.reviewed)
        try storage.undo(change)
        #expect(item.reviewed)
        let next = try storage.group([second.id], in: room, into: item)
        try storage.write { item.name = "Changed" }
        try storage.undo(next)
        #expect(!item.reviewed && item.name == "Changed")
    }

    @Test func filteringAndPriceOrder() throws {
        let a = Belonging(in: room)
        let b = Belonging(in: room)
        let c = Belonging(in: room)
        a.name = "Lamp"
        b.name = "Table"
        c.name = "Box"
        a.reviewed = true
        a.category = "Decor"
        b.category = "decor"
        a.quantity = 8
        a.cents = 100
        b.cents = 200
        let items = [a, b, c]
        var filter = ItemFilter()
        #expect(filter.results(items) == [b, c, a])
        filter.order = .cheap
        #expect(filter.results(items) == [a, b, c])
        filter.order = .costly
        #expect(filter.results(items) == [b, a, c])
        filter.order = .many
        #expect(filter.results(items) == [a, c, b])
        filter.category = "Decor"
        filter.review = .reviewed
        #expect(filter.results(items) == [a])
        filter.review = .pending
        #expect(filter.results(items) == [b])
        filter.category = ""
        #expect(filter.results(items) == [c])
        filter.search = "lamp"
        #expect(filter.results(items).isEmpty)
    }

    @Test func automaticReceiptReadingDoesNotOverwritePriceOrStore() async throws {
        let item = Belonging(in: room)
        storage.context.insert(item)
        let original = try Original(fixture("receipt-two-pages.pdf"), allowPDF: true)
        let link = try storage.save(original, room: room, role: .receipt, item: item)
        var form = ItemDraft(item)
        form.store = "My store"
        form.price = "123.45"
        let reader = ReceiptReader()
        reader.read(link, storage: storage, draft: Binding(get: { form }, set: { form = $0 }))
        await reader.finish()
        #expect(reader.pending.isEmpty)
        #expect(!link.recognizedText.isEmpty)
        #expect(link.asset?.originalData == original.data)
        #expect(form.store == "My store" && form.price == "123.45")
        #expect(form.purchased == "2026-11-21")
    }

    @Test func explicitReceiptPricesRoundToNearestCent() throws {
        #expect(try ItemDraft.cents(ReceiptPrice.price(cents: 76000, units: 1)) == 76000)
        #expect(try ItemDraft.cents(ReceiptPrice.price(cents: 999, units: 2)) == 500)
        #expect(try ItemDraft.cents(ReceiptPrice.price(cents: 100, units: 3)) == 33)
    }
}
