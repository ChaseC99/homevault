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
        storage = try Storage(InventoryV1.open(memory: true))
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
            let writer = try Storage(InventoryV1.open(url: url))
            let home = Home("Property")
            writer.context.insert(home)
            let room = Room("Living Room", in: home)
            writer.context.insert(room)
            try writer.save(first, room: room, role: .item)
            try writer.save(second, room: room, role: .item)
        }
        let reader = try Storage(InventoryV1.open(url: url))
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
