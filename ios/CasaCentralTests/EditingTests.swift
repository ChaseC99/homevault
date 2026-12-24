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
        let first = try storage.group([order[2], order[0]], in: room)
        #expect(first.item.photos.map(\.id) == [order[0], order[2]])
        try storage.undo(first)
        #expect(room.items.isEmpty)
        #expect(room.pending.map(\.id) == order)
        let group = try storage.group([order[2], order[0]], in: room)
        var draft = ItemDraft(group.item)
        draft.name = "Sofa"
        draft.price = "380"
        draft.quantity = "2"
        try storage.write { try draft.apply(to: group.item) }
        for photo in room.pending { _ = try storage.group([photo.id], in: room) }
        #expect(room.items.count == 5 && room.pending.isEmpty)
        #expect(room.total == 760 && home.total == 760)
        #expect(!home.ready)
        try storage.write { for item in room.items { item.reviewed = true } }
        #expect(home.ready)
        let other = Room("Bedroom", in: home)
        storage.context.insert(other)
        try storage.save(Original(fixture("receipt.png")), room: room, role: .receipt, item: group.item)
        #expect(!home.ready)
        try storage.move(group.item, to: other)
        #expect(other.items.count == 1 && room.items.count == 4)
        #expect(group.item.receipts.first?.room == other)
        #expect(group.item.photos.allSatisfy { $0.room == other })
        let alien = Room("Kitchen", in: Home("Another"))
        #expect(throws: InventoryError.self) { try storage.move(group.item, to: alien) }
    }

    @Test func invalidEditsAndUndoPreserveDetails() throws {
        let photo = try storage.save(Original(fixture()), room: room, role: .item)
        let group = try storage.group([photo.id], in: room)
        var draft = ItemDraft(group.item)
        draft.name = "Table"
        draft.price = "0.00"
        try storage.write { try draft.apply(to: group.item) }
        draft.price = "4.555"
        #expect(throws: InventoryError.self) { try storage.write { try draft.apply(to: group.item) } }
        #expect(group.item.cents == 0)
        draft.price = "9.2"
        storage.failNextSave = true
        #expect(throws: InventoryError.self) { try storage.write { try draft.apply(to: group.item) } }
        #expect(group.item.cents == 0)
        try storage.undo(group)
        #expect(room.pending.count == 1 && room.items.first?.name == "Table")
        #expect(try ItemDraft.cents("") == nil)
        #expect(try ItemDraft.cents("9.2") == 920)
    }
}
