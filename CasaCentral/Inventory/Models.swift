import Foundation
import SwiftData

enum InventorySchema: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Home.self, Room.self, Belonging.self, MediaAsset.self, Assignment.self]
    }

    static func open(url: URL? = nil, memory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: Self.self)
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration(
                schema: schema, isStoredInMemoryOnly: memory, cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, configurations: configuration)
    }
}

@Model final class Home {
    var id = UUID()
    var name = ""
    var created = Date()
    var address = ""
    var latitude: Double?
    var longitude: Double?
    var accuracy: Double?
    var start = ""
    var end = ""
    var client = ""
    var phone = ""
    var email = ""
    var coverID: UUID?
    var nextSequence = 0
    @Relationship(deleteRule: .cascade, inverse: \Room.home) var spaces: [Room]?
    @Relationship(deleteRule: .cascade, inverse: \MediaAsset.home) var assets: [MediaAsset]?

    init(_ name: String) { self.name = name }

    var rooms: [Room] { (spaces ?? []).sorted { ($0.position, $0.id) < ($1.position, $1.id) } }
    var items: [Belonging] { rooms.flatMap(\.items) }
    var total: Decimal { items.reduce(0) { $0 + $1.total } }
    var pending: Int { rooms.reduce(0) { $0 + $1.pending.count } }
    var ready: Bool { !items.isEmpty && pending == 0 && !missingReportMedia }
    var missingReportMedia: Bool {
        if coverID != nil && cover?.originalMissing != false { return true }
        return rooms.contains { room in
            room.assignments?.contains { $0.role != .serial && $0.originalMissing } == true
        }
    }
    var cover: MediaAsset? { assets?.first { $0.id == coverID } }
    var exteriors: [MediaAsset] {
        // Existing properties have only a cover ID, without a position.
        (assets ?? []).filter { $0.id == coverID || $0.exteriorPosition != nil }
            .sorted { ($0.exteriorPosition ?? 0, $0.id) < ($1.exteriorPosition ?? 0, $1.id) }
    }
}

@Model final class Room {
    var id = UUID()
    var home: Home?
    var name = ""
    var kind = ""
    var position = 0
    var coverID: UUID?
    @Relationship(deleteRule: .cascade, inverse: \Belonging.room) var contents: [Belonging]?
    @Relationship(deleteRule: .cascade, inverse: \Assignment.room) var assignments: [Assignment]?

    init(_ kind: String, in home: Home, custom: String = "") {
        self.kind = kind
        let rooms = home.rooms
        position = (rooms.last?.position ?? -1) + 1
        var n = rooms.filter { $0.kind == kind }.count + 1
        name = custom.trimmed.isEmpty ? (n == 1 ? kind : "\(kind) \(n)") : custom.trimmed
        while custom.trimmed.isEmpty && rooms.contains(where: { $0.name == name }) {
            n += 1
            name = "\(kind) \(n)"
        }
        self.home = home
    }

    var items: [Belonging] { (contents ?? []).sorted { ($0.number, $0.id) < ($1.number, $1.id) } }
    var pending: [Assignment] {
        (assignments ?? []).filter { $0.item == nil && $0.role == .item }.sorted(by: Assignment.earlier)
    }
    var overviews: [Assignment] {
        (assignments ?? []).filter { $0.role == .overview }.sorted(by: Assignment.earlier).leading(coverID)
    }
    var cover: MediaAsset? {
        (assignments ?? []).first { $0.asset?.id == coverID }?.asset ?? overviews.first?.asset
    }
    var total: Decimal { items.reduce(0) { $0 + $1.total } }
}

@Model final class Belonging {
    var id = UUID()
    var room: Room?
    var number = 0
    var name = ""
    var category = ""
    var brand = ""
    var modelName = ""
    var serial = ""
    var quantity = 1
    var cents: Int?
    var purchased = ""
    var store = ""
    var condition = ""
    var notes = ""
    // Keep both legacy fields for SwiftData compatibility. The UI reads the actual item details.
    var reviewed = false
    var flaggedForReview = false
    var coverID: UUID?
    @Relationship(inverse: \Assignment.item) var links: [Assignment]?

    init(in room: Room) {
        number = (room.items.last?.number ?? 0) + 1
        self.room = room
    }

    var title: String { name.trimmed.isEmpty ? "Item \(number)" : name.trimmed }
    var photos: [Assignment] {
        (links ?? []).filter { $0.role == .item }.sorted { ($0.position, $0.id) < ($1.position, $1.id) }
            .leading(coverID)
    }
    var receipts: [Assignment] { (links ?? []).filter { $0.role == .receipt }.sorted(by: Assignment.earlier) }
    var serialScans: [Assignment] { (links ?? []).filter { $0.role == .serial }.sorted(by: Assignment.earlier) }
    var hasReceipt: Bool { links?.contains { $0.role == .receipt && !$0.originalMissing } == true }
    var cover: MediaAsset? { photos.first { $0.asset?.id == coverID }?.asset ?? photos.first?.asset }
    var total: Decimal { Decimal(cents ?? 0) * Decimal(quantity) / 100 }
}

enum Role: String, Sendable { case overview, item, receipt, serial }

@Model final class Assignment {
    var id = UUID()
    var room: Room?
    var item: Belonging?
    var asset: MediaAsset?
    var purpose = "item"
    var sequence = 0
    var position = 0
    var recognizedText = ""
    var recognitionError = ""
    var receiptName: String?
    // Clockwise turns after EXIF orientation, specific to this use of the original.
    var scanQuarterTurns: Int?

    init(asset: MediaAsset, room: Room, role: Role, sequence: Int) {
        self.asset = asset
        self.room = room
        self.purpose = role.rawValue
        self.sequence = sequence
        position = sequence
    }

    var originalMissing: Bool { asset?.originalMissing != false }
    var role: Role { Role(rawValue: purpose) ?? .item }
    static func earlier(_ a: Assignment, _ b: Assignment) -> Bool { (a.sequence, a.id) < (b.sequence, b.id) }
}

@Model final class MediaAsset {
    var id = UUID()
    var home: Home?
    var type = ""
    var captured = Date()
    var exteriorPosition: Int?
    var width = 0
    var height = 0
    @Transient var originalMissing = false
    @Attribute(.externalStorage) var originalData: Data? {
        didSet { originalMissing = originalData == nil }
    }
    @Relationship(inverse: \Assignment.asset) var links: [Assignment]?

    init(id: UUID, home: Home, type: String, width: Int, height: Int, data: Data) {
        self.id = id
        self.home = home
        self.type = type
        self.width = width
        self.height = height
        originalData = data
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Decimal {
    var usd: String { formatted(.currency(code: "USD").locale(Locale(identifier: "en_US"))) }
}

extension Array where Element == Assignment {
    /// Keep the capture sequence intact for undo, even when the user changes the cover.
    func leading(_ cover: UUID?) -> Self {
        guard let cover, let index = firstIndex(where: { $0.asset?.id == cover }), index != startIndex else {
            return self
        }
        var ordered = self
        ordered.insert(ordered.remove(at: index), at: 0)
        return ordered
    }
}

extension Room {
    var progress: String {
        let unsorted = pending.count
        let count = items.count
        if unsorted == 0 && count == 0 {
            return overviews.isEmpty ? "Not photographed yet" : "Photographed · no items yet"
        }
        return unsorted > 0
            ? "\(unsorted) \(unsorted == 1 ? "photo" : "photos") to sort"
            : "\(count) \(count == 1 ? "item" : "items")"
    }
}
