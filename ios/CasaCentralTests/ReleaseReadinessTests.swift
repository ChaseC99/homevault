import Foundation
import PDFKit
import SwiftData
import Testing

@testable import CasaCentral

extension CasaCentralTests {
    @Test func concurrentPropertyEditsProtectOriginals() throws {
        let first = try Original(fixture())
        let second = try Original(fixture("photo-2.jpg"))
        try storage.write { storage.setExteriors([.new(first)], on: home) }
        let baseline = PropertyDraft(home)
        let initial = home.exteriors.map(ExteriorPhoto.saved)
        var edit = baseline
        edit.client = "Pat"
        try storage.saveProperty(edit, photos: initial + [.new(second)], to: home, since: baseline)
        var other = baseline
        other.phone = "555-0100"
        try storage.saveProperty(other, photos: initial, to: home, since: baseline)
        let reader = ModelContext(storage.container)
        let stored = try #require(reader.fetch(FetchDescriptor<Home>()).first)
        #expect(stored.exteriors.map(\.id) == [first.id, second.id])
        #expect(stored.client == "Pat" && stored.phone == "555-0100")
        #expect(throws: InventoryError.self) {
            try storage.saveProperty(other, photos: [], to: home, since: baseline)
        }
        other.client = "New name"
        #expect(throws: InventoryError.self) {
            try storage.saveProperty(other, photos: initial, to: home, since: baseline)
        }
        #expect(home.exteriors.count == 2 && home.client == "Pat")
        try storage.remove(home)
        #expect(throws: InventoryError.self) {
            try storage.saveProperty(other, photos: initial, to: home, since: baseline)
        }
        #expect(try storage.context.fetchCount(FetchDescriptor<Home>()) == 0)
    }

    @Test func concurrentItemEditsAndConflicts() throws {
        let item = Belonging(in: room)
        try storage.write { storage.context.insert(item) }
        let baseline = ItemDraft(item)
        var first = baseline
        first.price = "125.00"
        first.name = "Chair "
        let saved = try storage.saveItem(first, to: item, since: baseline)
        var other = baseline
        other.notes = "Dining room"
        let merged = try storage.saveItem(other, to: item, since: baseline)
        #expect(merged.price == "125" && merged.name == "Chair")
        first.name += "pair"
        _ = try storage.saveItem(first, to: item, since: saved)
        #expect(item.cents == 12500 && item.notes == other.notes && item.name == "Chair pair")
        other.price = "75"
        #expect(throws: InventoryError.self) { try storage.saveItem(other, to: item, since: baseline) }
        #expect(item.cents == 12500)
        let current = ItemDraft(item)
        var changed = current
        changed.price = "125.50"
        storage.failNextSave = true
        #expect(throws: InventoryError.self) { try storage.saveItem(changed, to: item, since: current) }
        #expect(item.cents == 12500)
        try storage.remove(item)
        #expect(throws: InventoryError.self) { try storage.saveItem(changed, to: item, since: current) }
    }

    @Test func thumbnailRemovalRequiresSuccessfulCommit() async throws {
        let original = try Original(fixture())
        let exterior = try Original(fixture("photo-2.jpg"))
        try storage.save(original, room: room, role: .item)
        try storage.write { storage.setExteriors([.new(exterior)], on: home) }
        let cache = ThumbnailCache.shared
        for image in [original, exterior] {
            #expect(await cache.image(id: image.id, data: image.data) != nil)
        }
        try storage.write { storage.setExteriors([], on: home) }
        await storage.thumbnailCleanup?.value
        #expect(await cache.image(id: exterior.id) == nil)
        storage.failNextSave = true
        #expect(throws: InventoryError.self) { try storage.remove(home) }
        await storage.thumbnailCleanup?.value
        #expect(await cache.image(id: original.id) != nil)
        try storage.remove(home)
        await storage.thumbnailCleanup?.value
        #expect(await cache.image(id: original.id) == nil)
        #expect(try storage.context.fetchCount(FetchDescriptor<MediaAsset>()) == 0)
    }

    @Test func reopenedInventoryIdentifiesMissingOriginal() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "store")
        do {
            let writer = try Storage(InventorySchema.open(url: url))
            let property = Home("Test House")
            writer.context.insert(property)
            let space = Room("Office", in: property)
            writer.context.insert(space)
            let link = try writer.save(Original(fixture()), room: space, role: .item)
            _ = try writer.createItem(named: "Desk", photos: [link.id], in: space)
            #expect(property.ready)
            try writer.write { link.asset?.originalData = nil }
        }
        let reader = try Storage(InventorySchema.open(url: url))
        let property = try #require(reader.context.fetch(FetchDescriptor<Home>()).first)
        let item = try #require(property.items.first)
        #expect(!property.ready)
        #expect(ItemFilter.DetailFilter.photo.includes(item))
        do {
            let output = try await Export.generate(container: reader.container, homeID: property.id, options: .init())
            output.remove()
            Issue.record("Included an unavailable photo.")
        } catch {
            #expect(error.localizedDescription.contains("Office · Desk"))
        }
        let output = try await Export.generate(
            container: reader.container, homeID: property.id, options: ReportOptions(photos: false))
        defer { output.remove() }
        #expect(PDFDocument(url: output.url) != nil)
    }

    @Test func priceUsesDecimalPadSeparatorWithoutGrouping() throws {
        let german = Locale(identifier: "de_DE")
        #expect(try ItemDraft.cents("19,95", locale: german) == 1995)
        #expect(try ItemDraft.cents("19.95", locale: german) == 1995)
        #expect(try ItemDraft.cents("19,", locale: german) == 1900)
        for invalid in ["1.200,99", "1,234", "1.234", "19,999", "1,2,3", "-1,00"] {
            #expect(throws: InventoryError.self) { try ItemDraft.cents(invalid, locale: german) }
        }
        #expect(throws: InventoryError.self) { try ItemDraft.cents("19,95", locale: Locale(identifier: "en_US")) }
    }

    @Test func receiptFileReadAndValidation() async throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let bytes = try fixture("receipt-two-pages.pdf")
        try bytes.write(to: url)
        let original = try await Original.importReceipt(from: url)
        #expect(original.type == "com.adobe.pdf" && original.data == bytes)
        try Data([1, 2]).write(to: url)
        await #expect(throws: InventoryError.self) { try await Original.importReceipt(from: url) }
        let task = Task { try await Original.importReceipt(from: url) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
