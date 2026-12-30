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

    static func cents(_ input: String, quantity: Int = 1) throws -> Int? {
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
        guard quantity > 0, value <= 9_007_199_254_740_991 / quantity else {
            throw InventoryError("Price is too large.")
        }
        return value
    }

    func apply(to item: Belonging) throws {
        guard let count = Int(quantity), (1...99999).contains(count) else {
            throw InventoryError("Quantity must be a whole number from 1 to 99,999.")
        }
        let value = try Self.cents(price, quantity: count)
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
    }
}

struct PhotoAddition {
    let item: Belonging
    let photos: Set<UUID>
}

extension Storage {
    private func photosToSort(_ ids: Set<UUID>, in room: Room) throws -> [Assignment] {
        guard room.modelContext == context, !room.isDeleted, !ids.isEmpty else {
            throw InventoryError("Select photos in this room.")
        }
        let photos = room.pending.filter { ids.contains($0.id) }
        guard photos.count == ids.count else {
            throw InventoryError("Some photos are no longer available in Photos to Sort.")
        }
        return photos
    }

    func createItem(named name: String, photos ids: Set<UUID>, in room: Room) throws -> Belonging {
        let name = name.trimmed
        guard !name.isEmpty else { throw InventoryError("Enter an item name.") }
        let photos = try photosToSort(ids, in: room)
        return try write {
            let item = Belonging(in: room)
            item.name = name
            context.insert(item)
            assign(photos, to: item)
            return item
        }
    }

    func attach(_ ids: Set<UUID>, in room: Room, to item: Belonging) throws -> PhotoAddition {
        guard item.modelContext == context, !item.isDeleted, item.room == room else {
            throw InventoryError("Choose an item in this room.")
        }
        let photos = try photosToSort(ids, in: room)
        return try write {
            assign(photos, to: item)
            return PhotoAddition(item: item, photos: ids)
        }
    }

    private func assign(_ photos: [Assignment], to item: Belonging) {
        let start = (item.photos.map(\.position).max() ?? -1) + 1
        for (index, photo) in photos.enumerated() {
            photo.item = item
            photo.position = start + index
        }
    }

    /// Keep original media and capture order intact. Reject a stale drag as a whole.
    func movePhotos(_ ids: Set<UUID>, from source: Room, item: Belonging? = nil, to destination: Room,
                    asRoomPhotos: Bool) throws {
        guard source.modelContext == context, destination.modelContext == context,
            !source.isDeleted, !destination.isDeleted, let home = source.home, destination.home == home
        else { throw InventoryError("Photos must stay within a property.") }
        let photos: [Assignment]
        if let item {
            photos = item.photos.filter { ids.contains($0.id) }
            guard item.room == source, !item.isDeleted, !ids.isEmpty, photos.count == ids.count,
                photos.allSatisfy({ $0.room == source })
            else { throw InventoryError("These item photos have changed.") }
        } else {
            photos = try photosToSort(ids, in: source)
        }
        try write {
            for photo in photos {
                if source != destination && source.coverID == photo.asset?.id { source.coverID = nil }
                if item?.coverID == photo.asset?.id { item?.coverID = nil }
                photo.item = nil
                photo.room = destination
                photo.purpose = (asRoomPhotos ? Role.overview : .item).rawValue
            }
        }
    }

    /// Change display and report order without changing the room's capture sequence.
    func movePhoto(_ source: UUID, onto destination: UUID, in item: Belonging) throws {
        var photos = item.photos
        guard source != destination,
            let from = photos.firstIndex(where: { $0.id == source }),
            let to = photos.firstIndex(where: { $0.id == destination })
        else { return }
        photos.insert(photos.remove(at: from), at: to)
        try write {
            for (position, link) in photos.enumerated() { link.position = position }
            item.coverID = photos.first?.asset?.id
        }
    }

    func undo(_ addition: PhotoAddition) throws {
        let item = addition.item
        let photos = item.photos.filter { addition.photos.contains($0.id) }
        guard photos.count == addition.photos.count else { throw InventoryError("These photos have changed.") }
        try write {
            for photo in photos {
                photo.item = nil
                if item.coverID == photo.asset?.id { item.coverID = nil }
            }
        }
    }

    func move(_ item: Belonging, to room: Room) throws {
        guard let source = item.room, let home = source.home, room.home?.id == home.id else {
            throw InventoryError("Items must stay within a property.")
        }
        try write {
            for photo in item.links ?? [] {
                if photo.role != .serial, source.coverID == photo.asset?.id { source.coverID = nil }
                photo.room = room
            }
            item.number = (room.items.last?.number ?? 0) + 1
            item.room = room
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
