import Foundation
import SwiftData

struct ItemDraft: Equatable {
    var name: String
    var category: String
    var brand: String
    var model: String
    var serial: String
    var quantity: String
    var price: String
    var purchased: String
    var store: String
    var condition: String
    var notes: String

    init(_ item: Belonging) {
        name = item.name
        category = item.category
        brand = item.brand
        model = item.modelName
        serial = item.serial
        quantity = String(item.quantity)
        price = item.cents.map { (Decimal($0) / 100).description } ?? ""
        purchased = item.purchased
        store = item.store
        condition = item.condition
        notes = item.notes
    }

    var hasDetails: Bool {
        quantity != "1"
            || [name, category, brand, model, serial, price, purchased, store, condition, notes].contains {
                !$0.trimmed.isEmpty
            }
    }

    static func cents(_ input: String) throws -> Int? {
        let text = input.trimmed
        guard !text.isEmpty else { return nil }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard parts.count <= 2, !parts[0].isEmpty, fraction.count <= 2,
            let value = Int(parts[0] + (fraction + "00").prefix(2)),
            text.allSatisfy({ "0123456789.".contains($0) })
        else {
            throw InventoryError("Enter a nonnegative unit price with up to two decimal places.")
        }
        return value
    }

    func apply(to item: Belonging) throws {
        guard let count = Int(quantity), (1...99999).contains(count) else {
            throw InventoryError("Quantity must be a whole number from 1 to 99,999.")
        }
        let value = try Self.cents(price)
        guard (value ?? 0) <= 9_007_199_254_740_991 / count else { throw InventoryError("Price is too large.") }
        item.name = name.trimmed
        item.category = category
        item.brand = brand
        item.modelName = model
        item.serial = serial
        item.quantity = count
        item.cents = value
        item.purchased = purchased
        item.store = store
        item.condition = condition
        item.notes = notes
        item.reviewed = false
    }
}

/// Only restore an earlier review if nothing else changed since the photo operation.
struct ReviewSnapshot {
    private let details: ItemDraft
    private let cover: UUID?
    private let links: Set<UUID>
    private let room: UUID?
    let reviewed: Bool

    init(_ item: Belonging) {
        details = ItemDraft(item)
        cover = item.coverID
        links = Set((item.links ?? []).map(\.id))
        room = item.room?.id
        reviewed = item.reviewed
    }

    func matches(_ item: Belonging) -> Bool {
        details == ItemDraft(item) && item.coverID == cover && item.room?.id == room
            && links == Set((item.links ?? []).map(\.id))
    }
}

struct Grouping: Identifiable {
    let id = UUID()
    let item: Belonging
    let photos: Set<UUID>
    let created: Bool
    let before: ReviewSnapshot
}

extension Storage {
    func group(_ ids: Set<UUID>, in room: Room, into existing: Belonging? = nil) throws -> Grouping {
        let selected = room.pending.filter { ids.contains($0.id) }
        guard !selected.isEmpty, selected.count == ids.count, existing == nil || existing?.room?.id == room.id
        else {
            throw InventoryError("Select unassigned photos from the same room.")
        }
        return try write {
            let item = existing ?? Belonging(in: room)
            if existing == nil { context.insert(item) }
            let before = ReviewSnapshot(item)
            let start = (item.photos.map(\.position).max() ?? -1) + 1
            for (i, photo) in selected.enumerated() {
                photo.item = item
                photo.position = start + i
            }
            item.reviewed = false
            return Grouping(item: item, photos: ids, created: existing == nil, before: before)
        }
    }

    func undo(_ group: Grouping) throws {
        let item = group.item
        let photos = item.photos.filter { group.photos.contains($0.id) }
        guard photos.count == group.photos.count else { throw InventoryError("These photos have changed.") }
        try write {
            for photo in photos {
                photo.item = nil
                if item.coverID == photo.asset?.id { item.coverID = nil }
            }
            if group.created && item.photos.isEmpty && item.receipts.isEmpty && !ItemDraft(item).hasDetails
                && !item.reviewed
            {
                context.delete(item)
            } else {
                item.reviewed = group.before.reviewed && group.before.matches(item)
            }
        }
    }

    func move(_ item: Belonging, to room: Room) throws {
        guard let source = item.room, let home = source.home, room.home?.id == home.id else {
            throw InventoryError("Items must stay within a property.")
        }
        try write {
            for photo in item.links ?? [] {
                if source.coverID == photo.asset?.id { source.coverID = nil }
                photo.room = room
            }
            item.number = (room.items.last?.number ?? 0) + 1
            item.room = room
            item.reviewed = false
        }
    }
}

struct RoomPlan: Identifiable {
    let id = UUID()
    let kind: String
    let name: String

    static func next(_ kind: String, custom: String = "", home: Home, pending: [RoomPlan]) -> Self {
        let rooms = home.rooms
        var number = rooms.filter { $0.kind == kind }.count + pending.filter { $0.kind == kind }.count + 1
        var name = custom.trimmed
        if name.isEmpty {
            let names = Set(rooms.map(\.name) + pending.map(\.name))
            repeat {
                name = number == 1 ? kind : "\(kind) \(number)"
                number += 1
            } while names.contains(name)
        }
        return RoomPlan(kind: kind, name: name)
    }
}

extension Storage {
    func addRooms(_ plans: [RoomPlan], to home: Home) throws -> [Room] {
        try write {
            plans.map { plan in
                let room = Room(plan.kind, in: home, custom: plan.name)
                context.insert(room)
                return room
            }
        }
    }

    func returnToQueue(_ photo: Assignment) throws {
        guard let room = photo.room, photo.role == .overview, photo.item == nil else {
            throw InventoryError("Choose a room overview.")
        }
        try write {
            if room.coverID == photo.asset?.id { room.coverID = nil }
            photo.purpose = Role.item.rawValue
        }
    }
}
