import Foundation
import SwiftData
import Testing

@testable import CasaCentral

extension CasaCentralTests {
    @Test func phoneFormatting() {
        #expect("5035550123".formattedPhone == "(503) 555-0123")
        #expect("1-503-555-0123".formattedPhone == "1 (503) 555-0123")
        #expect("+1 503.555.0123".formattedPhone == "+1 (503) 555-0123")
        #expect("5550123".formattedPhone == "555-0123")
        for input in ["", "(503) 555-0123", "+44 20 7946 0958", "5035550123 ext. 4", "50355"] {
            #expect(input.formattedPhone == input)
        }
    }

    @Test func pilotWalkthrough() throws {
        let data = try fixture()
        for i in 0..<8 {
            try storage.save(Original(data), room: room, role: i < 2 ? .overview : .item)
        }
        let order = room.pending.map(\.id)
        #expect(order.count == 6 && room.overviews.count == 2 && room.items.isEmpty)
        let sofa = try storage.createItem(named: " Sofa ", photos: [order[2], order[0]], in: room)
        #expect(sofa.photos.map(\.id) == [order[0], order[2]])
        #expect(sofa.name == "Sofa")
        var draft = ItemDraft(sofa)
        draft.price = "380"
        draft.quantity = "2"
        try storage.write { try draft.apply(to: sofa) }
        for photo in room.pending {
            _ = try storage.createItem(named: "Chair", photos: [photo.id], in: room)
        }
        #expect(room.items.count == 5 && room.pending.isEmpty)
        #expect(room.total == 760 && home.total == 760 && home.ready)
        #expect(room.progress == "5 items")
        let other = Room("Bedroom", in: home)
        storage.context.insert(other)
        try storage.save(Original(fixture("receipt.png")), room: room, role: .receipt, item: sofa)
        try storage.move(sofa, to: other)
        #expect(other.items.count == 1 && room.items.count == 4)
        #expect(sofa.receipts.first?.room == other)
        #expect(sofa.photos.allSatisfy { $0.room == other })
        #expect(sofa.hasReceipt && home.ready)
        let alien = Room("Kitchen", in: Home("Another"))
        #expect(throws: InventoryError.self) { try storage.move(sofa, to: alien) }
    }

    @Test func removalReturnsOriginalsAndRemovesDetailsAndReceiptsAtomically() throws {
        let first = try storage.save(Original(fixture()), room: room, role: .item)
        let other = try storage.save(Original(fixture("photo-2.jpg")), room: room, role: .item)
        let last = try storage.save(Original(fixture("photo-3.jpg")), room: room, role: .item)
        let item = try storage.createItem(named: "Table", photos: [last.id, first.id], in: room)
        let receipt = try storage.save(
            Original(fixture("receipt.png")), room: room, role: .receipt, item: item)
        try storage.write {
            item.name = "Table"
            item.coverID = last.asset?.id
            item.cents = 12345
        }
        storage.failNextSave = true
        #expect(throws: InventoryError.self) { try storage.remove(item) }
        #expect(item.receipts == [receipt] && item.photos == [last, first])
        #expect(item.hasReceipt && room.pending == [other])
        #expect(home.total == Decimal(string: "123.45"))

        try storage.remove(item)
        #expect(room.items.isEmpty && home.total == 0)
        #expect(room.pending == [first, other, last])
        #expect(try storage.context.fetchCount(FetchDescriptor<Belonging>()) == 0)
        #expect(try storage.context.fetchCount(FetchDescriptor<Assignment>()) == 3)
        #expect(try storage.context.fetchCount(FetchDescriptor<MediaAsset>()) == 3)
        #expect(try first.asset?.originalData == fixture())
        #expect(try last.asset?.originalData == fixture("photo-3.jpg"))
    }

    @Test func onlyNamedSelectionsCreateItems() throws {
        let photo = try storage.save(Original(fixture()), room: room, role: .item)
        let overview = try storage.save(Original(fixture()), room: room, role: .overview)
        #expect(throws: InventoryError.self) {
            try storage.createItem(named: " \n ", photos: [photo.id], in: room)
        }
        #expect(throws: InventoryError.self) {
            try storage.createItem(named: "Lamp", photos: [], in: room)
        }
        #expect(throws: InventoryError.self) {
            try storage.createItem(named: "Lamp", photos: [photo.id, overview.id], in: room)
        }
        storage.failNextSave = true
        #expect(throws: InventoryError.self) {
            try storage.createItem(named: "Lamp", photos: [photo.id], in: room)
        }
        #expect(room.items.isEmpty && room.pending == [photo] && room.overviews == [overview])
        #expect(try storage.context.fetchCount(FetchDescriptor<Belonging>()) == 0)
        let item = try storage.createItem(named: "Lamp", photos: [photo.id], in: room)
        #expect(throws: InventoryError.self) {
            try storage.createItem(named: "Duplicate", photos: [photo.id], in: room)
        }
        #expect(home.items == [item] && home.ready)
        let other = try #require(storage.addRooms([RoomPlan(kind: "Office", name: "Office")], to: home).first)
        let extra = try storage.save(Original(fixture()), room: other, role: .item)
        #expect(throws: InventoryError.self) { try storage.attach([extra.id], in: other, to: item) }
        #expect(item.photos == [photo] && other.pending == [extra])
    }

    @Test func invalidEditsAndUndoPreserveDetails() throws {
        let photo = try storage.save(Original(fixture()), room: room, role: .item)
        let item = try storage.createItem(named: "Table", photos: [photo.id], in: room)
        let extra = try storage.save(Original(fixture()), room: room, role: .item)
        let addition = try storage.attach([extra.id], in: room, to: item)
        var draft = ItemDraft(item)
        draft.name = "Table"
        draft.price = "0.00"
        try storage.write { try draft.apply(to: item) }
        draft.price = "4.555"
        #expect(throws: InventoryError.self) { try storage.write { try draft.apply(to: item) } }
        #expect(item.cents == 0)
        draft.price = "9.2"
        storage.failNextSave = true
        #expect(throws: InventoryError.self) { try storage.write { try draft.apply(to: item) } }
        #expect(item.cents == 0)
        try storage.undo(addition)
        #expect(room.pending.count == 1 && room.items.first?.name == "Table")
        #expect(try ItemDraft.cents("") == nil)
        #expect(try ItemDraft.cents("9.2") == 920)
    }
}

extension CasaCentralTests {
    @Test func blankNameIsADraftAndMissingDetailsFollowEdits() throws {
        let photo = try storage.save(Original(fixture()), room: room, role: .item)
        let item = try storage.createItem(named: "Lamp", photos: [photo.id], in: room)
        var draft = ItemDraft(item)
        draft.name = "  "
        draft.notes = "Check the shade"
        try storage.write { try draft.apply(to: item) }
        #expect(item.name.isEmpty && item.title == "Item 1")
        #expect(item.notes == draft.notes)
        #expect(item.missingDetails == ["name", "price"])
        #expect(ItemFilter(detail: .name).results(room.items) == [item])
        draft.name = "Standing lamp"
        draft.price = "0"
        try storage.write { try draft.apply(to: item) }
        #expect(item.missingDetails.isEmpty)
        try storage.remove([photo])
        #expect(item.missingDetails == ["photo"])
    }

    @Test func photoDragChangesCoverButPreservesCaptureSequence() throws {
        let data = try fixture()
        let first = try storage.save(Original(data), room: room, role: .item)
        let middle = try storage.save(Original(data), room: room, role: .item)
        let last = try storage.save(Original(data), room: room, role: .item)
        let item = try storage.createItem(named: "Chair", photos: [first.id, middle.id, last.id], in: room)
        try storage.movePhoto(last.id, onto: first.id, in: item)
        #expect(item.photos == [last, first, middle])
        #expect(item.cover == last.asset)
        storage.failNextSave = true
        #expect(throws: InventoryError.self) { try storage.movePhoto(last.id, onto: middle.id, in: item) }
        #expect(item.photos == [last, first, middle])
        try storage.movePhoto(last.id, onto: middle.id, in: item)
        #expect(item.photos == [first, middle, last])
        #expect(item.cover == first.asset)
        try storage.remove(item)
        #expect(room.pending == [first, middle, last])
    }

    @Test func movingPhotosBetweenRoomsPreservesOriginalsAndRejectsStaleSelections() throws {
        let office = try #require(storage.addRooms([RoomPlan(kind: "Office", name: "Office")], to: home).first)
        let original = try Original(fixture())
        let first = try storage.save(original, room: room, role: .item)
        let second = try storage.save(Original(fixture()), room: room, role: .item)
        let ids: Set<UUID> = [second.id, first.id]
        let another = Room("Kitchen", in: Home("Elsewhere"))
        #expect(throws: InventoryError.self) {
            try storage.movePhotos(ids, from: room, to: another, asRoomPhotos: true)
        }
        try storage.movePhotos(ids, from: room, to: office, asRoomPhotos: true)
        #expect(office.overviews == [first, second] && room.pending.isEmpty)
        try storage.returnToQueue(first)
        try storage.returnToQueue(second)
        let item = try storage.createItem(named: "Chair", photos: ids, in: office)
        let receipt = try storage.save(Original(fixture("receipt.png")), room: office, role: .receipt, item: item)
        try storage.write { item.coverID = first.asset?.id }
        #expect(throws: InventoryError.self) {
            try storage.movePhotos(ids, from: office, to: room, asRoomPhotos: true)
        }
        #expect(throws: InventoryError.self) {
            try storage.movePhotos([first.id, receipt.id], from: office, item: item, to: room, asRoomPhotos: true)
        }
        storage.failNextSave = true
        #expect(throws: InventoryError.self) {
            try storage.movePhotos([first.id], from: office, item: item, to: room, asRoomPhotos: false)
        }
        #expect(item.photos == [first, second] && item.coverID == first.asset?.id)
        try storage.movePhotos([first.id], from: office, item: item, to: room, asRoomPhotos: false)
        #expect(item.coverID == nil && item.cover == second.asset)
        #expect(item.room == office && item.receipts == [receipt] && receipt.room == office)
        #expect(room.pending == [first] && first.item == nil && first.asset?.originalData == original.data)
    }

    @Test func exteriorChangesAndReceiptNameSurviveReopen() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "store")
        let left = try Original(fixture())
        let right = try Original(fixture("photo-2.jpg"))
        do {
            let writer = try Storage(InventorySchema.open(url: url))
            let home = Home("Park")
            let room = Room("Den", in: home)
            let item = Belonging(in: room)
            writer.context.insert(home)
            writer.context.insert(room)
            writer.context.insert(item)
            let link = try writer.save(Original(fixture("receipt.png")), room: room, role: .receipt, item: item)
            try writer.write {
                link.receiptName = "Original invoice"
                writer.setExteriors([.new(left), .new(right)], on: home)
            }
            #expect(home.cover?.id == left.id)
            let reversed = home.exteriors.reversed().map(ExteriorPhoto.saved)
            try writer.write { writer.setExteriors(reversed, on: home) }
            writer.failNextSave = true
            #expect(throws: InventoryError.self) {
                try writer.write {
                    writer.setExteriors([], on: home)
                    link.receiptName = "Wrong"
                }
            }
            #expect(home.exteriors.map(\.id) == [right.id, left.id])
            #expect(link.receiptName == "Original invoice")
        }
        let reader = try Storage(InventorySchema.open(url: url))
        let home = try #require(reader.context.fetch(FetchDescriptor<Home>()).first)
        #expect(home.exteriors.map(\.id) == [right.id, left.id])
        #expect(home.cover?.originalData == right.data)
        #expect(home.items.first?.receipts.first?.receiptName == "Original invoice")
        try reader.write { reader.setExteriors(home.exteriors.dropFirst().map(ExteriorPhoto.saved), on: home) }
        #expect(home.cover?.id == left.id)
        #expect(home.assets?.count == 2)
        #expect(home.items.first?.receipts.first?.asset?.originalData != nil)
    }
}
