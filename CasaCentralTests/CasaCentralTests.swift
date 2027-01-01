import Foundation
import SwiftData
import Testing

@testable import CasaCentral

private class Resources {}

func fixture(_ name: String = "photo-1.jpg") throws -> Data {
    let url = try #require(Bundle(for: Resources.self).url(forResource: name, withExtension: nil))
    return try Data(contentsOf: url)
}

@MainActor
struct CasaCentralTests {
    let storage: Storage
    let home: Home
    let room: Room

    init() throws {
        storage = try Storage(InventorySchema.open(memory: true))
        home = Home("Garden House")
        storage.context.insert(home)
        room = Room("Bedroom", in: home)
        storage.context.insert(room)
        try storage.context.save()
    }

    @Test func originalSurvivesReopen() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "store")
        let first = try Original(fixture("report-landscape.jpg"))
        let second = try Original(fixture("receipt.png"))
        do {
            let writer = try Storage(InventorySchema.open(url: url))
            let home = Home("Property")
            writer.context.insert(home)
            let room = Room("Living Room", in: home)
            writer.context.insert(room)
            try writer.save(first, room: room, role: .item)
            try writer.save(second, room: room, role: .item)
        }
        let reader = try Storage(InventorySchema.open(url: url))
        let saved = try #require(reader.context.fetch(FetchDescriptor<Home>()).first?.rooms.first)
        #expect(saved.name == "Living Room")
        #expect(saved.pending.map(\.asset?.id) == [first.id, second.id])
        #expect(saved.pending.first?.asset?.originalData == first.data)
        #expect(saved.pending.last?.asset?.originalData == second.data)
    }

    @Test func retryIsIdempotent() throws {
        let original = try Original(fixture())
        storage.failNextSave = true
        #expect(throws: InventoryError.self) { try storage.save(original, room: room, role: .item) }
        #expect(room.home?.id == home.id && !room.isDeleted && room.modelContext != nil)
        #expect(room.pending.isEmpty)
        #expect(home.nextSequence == 0)
        try storage.save(original, room: room, role: .item)
        try storage.save(original, room: room, role: .item)
        #expect(room.pending.count == 1)
        #expect(home.assets?.count == 1)
        #expect(!home.ready && home.total == 0)
        #expect(throws: InventoryError.self) { try Original(Data([1, 2])) }
    }

    @Test func roomNumbers() throws {
        let other = Room("Bedroom", in: home)
        #expect(other.name == "Bedroom 2")
    }
}

extension CasaCentralTests {
    @Test func upgradeKeepsDraftAndOriginalWithoutFlagging() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "store")
        let bytes = try fixture()
        do {
            let schema = Schema(versionedSchema: InventoryV1.self)
            let config = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: config)
            let old = container.mainContext
            let home = InventoryV1.Home()
            old.insert(home)
            let room = InventoryV1.Room()
            old.insert(room)
            room.home = home
            let item = InventoryV1.Belonging()
            old.insert(item)
            item.room = room
            item.name = "Lamp"
            let asset = InventoryV1.MediaAsset()
            old.insert(asset)
            asset.home = home
            asset.originalData = bytes
            home.coverID = asset.id
            let link = InventoryV1.Assignment()
            old.insert(link)
            link.room = room
            link.item = item
            link.asset = asset
            try old.save()
        }
        do {
            let migrated = try Storage(InventorySchema.open(url: url))
            let item = try #require(migrated.context.fetch(FetchDescriptor<Home>()).first?.items.first)
            #expect(item.name == "Lamp" && !item.flaggedForReview)
            #expect(item.cover?.originalData == bytes)
            let home = try #require(item.room?.home)
            #expect(home.exteriors.first?.originalData == bytes)
            try migrated.write {
                migrated.setExteriors([], on: home)
                item.flaggedForReview = true
            }
            #expect(home.exteriors.isEmpty && home.cover == nil)
            #expect(item.cover?.originalData == bytes)
        }
        let reader = try Storage(InventorySchema.open(url: url))
        let item = try #require(reader.context.fetch(FetchDescriptor<Belonging>()).first)
        #expect(item.flaggedForReview)
        #expect(item.cover?.originalData == bytes)
    }
}

// V1's on-disk shape, kept independent of the current models for migration coverage.
private enum InventoryV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [Home.self, Room.self, Belonging.self, MediaAsset.self, Assignment.self]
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
        init() {}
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
        init() {}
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
        var reviewed = false
        var coverID: UUID?
        @Relationship(inverse: \Assignment.item) var links: [Assignment]?
        init() {}
    }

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
        init() {}
    }

    @Model final class MediaAsset {
        var id = UUID()
        var home: Home?
        var type = ""
        var captured = Date()
        var width = 0
        var height = 0
        @Attribute(.externalStorage) var originalData: Data?
        @Relationship(inverse: \Assignment.asset) var links: [Assignment]?
        init() {}
    }
}
