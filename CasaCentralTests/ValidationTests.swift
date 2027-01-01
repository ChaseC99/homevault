import PDFKit
import SwiftData
import Testing

@testable import CasaCentral

extension CasaCentralTests {
    @Test func deleteOnlyUnusedOriginals() throws {
        let photo = try storage.save(Original(fixture()), room: room, role: .item)
        let item = try storage.createItem(named: "Lamp", photos: [photo.id], in: room)
        let shared = try #require(photo.asset)
        let other = Room("Office", in: home)
        storage.context.insert(other)
        let second = Assignment(asset: shared, room: other, role: .overview, sequence: 1)
        storage.context.insert(second)
        let independent = try storage.save(Original(fixture("photo-2.jpg")), room: room, role: .item)
        let untouched = independent.asset?.id
        try storage.remove([photo])
        try storage.remove(item)
        #expect(room.items.isEmpty && room.pending.count == 1)
        #expect(other.overviews.first?.asset?.originalData != nil)
        try storage.remove(other)
        #expect(home.rooms.count == 1)
        #expect(try storage.context.fetchCount(FetchDescriptor<MediaAsset>()) == 1)
        #expect(home.assets?.first?.id == untouched)
    }

    @Test func failedMoveAndDeleteKeepOriginalLocation() throws {
        let original = try Original(fixture())
        let photo = try storage.save(original, room: room, role: .item)
        let item = try storage.createItem(named: "Lamp", photos: [photo.id], in: room)
        let other = Room("Kitchen", in: home)
        storage.context.insert(other)
        try storage.context.save()
        storage.failNextSave = true
        #expect(throws: InventoryError.self) { try storage.move(item, to: other) }
        #expect(room.items.count == 1 && other.items.isEmpty)
        #expect(item.room?.id == room.id && photo.room?.id == room.id)
        storage.failNextSave = true
        #expect(throws: InventoryError.self) { try storage.remove(item) }
        #expect(room.items.count == 1 && room.pending.isEmpty)
        #expect(item.photos.first?.asset?.originalData == original.data)
    }

    @Test func repeatedCapturesAndFailedAppend() throws {
        let data = try fixture()
        for _ in 0..<50 { try storage.save(Original(data), room: room, role: .item) }
        let original = room.pending
        #expect(original.map(\.sequence) == Array(0..<50))
        let item = try storage.createItem(named: "Lamp", photos: [original[3].id], in: room)
        storage.failNextSave = true
        #expect(throws: InventoryError.self) {
            try storage.attach([original[2].id, original[0].id], in: room, to: item)
        }
        #expect(room.pending.count == 49 && item.photos.count == 1)
        let last = try storage.attach([original[2].id, original[0].id], in: room, to: item)
        #expect(last.item.photos.map(\.sequence) == [3, 0, 2])
        try storage.undo(last)
        #expect(room.pending.count == 49 && item.photos.count == 1)
    }

    @Test func independentReportOptions() async throws {
        _ = try storage.save(Original(fixture("photo-1.jpg")), room: room, role: .overview)
        _ = try storage.save(Original(fixture("photo-2.jpg")), room: room, role: .item)
        let third = try storage.save(Original(fixture("photo-3.jpg")), room: room, role: .item)
        let item = try storage.createItem(named: "Chair", photos: [third.id], in: room)
        home.client = "Sample Client"
        home.address = "123 Sample Lane"
        item.quantity = 2
        item.cents = 38000
        item.notes = String(repeating: "Long notes fit above the footer. ", count: 90) + "LASTLINE"
        let bytes = try fixture("receipt-two-pages.pdf")
        let pdf = try #require(PDFDocument(data: bytes))
        pdf.page(at: 0)?.rotation = 90
        let blank = PDFPage()
        blank.setBounds(CGRect(x: 0, y: 0, width: 612, height: 792), for: .mediaBox)
        pdf.insert(blank, at: 2)
        let modified = try #require(pdf.dataRepresentation())
        try storage.save(Original(modified, allowPDF: true), room: room, role: .receipt, item: item)
        for toggle in [\ReportOptions.cover, \.overviews, \.photos, \.receipts] {
            var options = ReportOptions(organizerPhone: "+44 20 7946 0123", organizerEmail: "contact@example.com")
            options.organizer = "Taylor Test"
            options.business = "Sample LLC"
            options[keyPath: toggle] = false
            let output = try await Export.generate(container: storage.container, homeID: home.id, options: options)
            defer { output.remove() }
            let doc = try #require(PDFDocument(url: output.url))
            let text = try #require(doc.string)
            #expect(text.contains("Sample Client") == options.cover)
            #expect(text.contains("123 Sample Lane") == options.cover)
            #expect(text.contains("Taylor Test") == options.cover)
            #expect(text.contains("Sample LLC") == options.cover)
            #expect(text.contains("+44 20 7946 0123") == options.cover)
            #expect(text.contains("contact@example.com") == options.cover)
            #expect(text.contains("ROOM OVERVIEW") == options.overviews)
            #expect(text.contains("Photo to sort 1") == options.photos)
            #expect(text.contains("Photo 1 of 1") == options.photos)
            #expect(text.contains("Receipt 3 of 3") == options.receipts)
            #expect(text.contains("Receipt page 2 of 2") == options.receipts)
            #expect(text.contains("LASTLINE"))
            #expect(text.contains("$760.00"))
            let author = doc.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String
            #expect(author == (options.cover ? "Taylor Test, Sample LLC" : "Casa Central"))
        }
    }

    @Test func unreadableReceiptRequiresExplicitExclusion() async throws {
        let item = Belonging(in: room)
        storage.context.insert(item)
        let link = try storage.save(
            Original(fixture("receipt-two-pages.pdf"), allowPDF: true), room: room, role: .receipt, item: item)
        try storage.write { link.asset?.originalData = Data([0, 1]) }
        do {
            let file = try await Export.generate(
                container: storage.container, homeID: home.id, options: ReportOptions())
            file.remove()
            Issue.record("Unreadable receipt was silently omitted.")
        } catch { #expect(error.localizedDescription.contains("receipt")) }
        let file = try await Export.generate(
            container: storage.container, homeID: home.id, options: ReportOptions(receipts: false))
        defer { file.remove() }
        #expect(PDFDocument(url: file.url)?.pageCount == 3)
    }
}
