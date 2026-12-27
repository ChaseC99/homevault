import Foundation
import SwiftData
import Testing

@testable import CasaCentral

extension CasaCentralTests {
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
