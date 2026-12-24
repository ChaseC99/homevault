import SwiftData
import SwiftUI
import ImageIO
import PDFKit

struct InventoryError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Original: Sendable {
    let id: UUID
    let data: Data
    let type: String
    let width: Int
    let height: Int

    init(_ data: Data, id: UUID = UUID(), allowPDF: Bool = false) throws {
        self.data = data
        self.id = id
        if allowPDF, let document = PDFDocument(data: data), !document.isLocked, document.pageCount > 0 {
            type = "com.adobe.pdf"
            width = 0
            height = 0
            return
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              let uti = CGImageSourceGetType(source),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, w > 0,
              let h = info[kCGImagePropertyPixelHeight] as? Int, h > 0,
              Self.thumbnail(data, size: 64) != nil else {
            throw InventoryError("Unable to read this file. Choose an intact image or an unlocked receipt PDF.")
        }
        let rotated = (info[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        width = rotated ? h : w
        height = rotated ? w : h
        type = uti as String
    }

    static func thumbnail(_ data: Data, size: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// All UI mutations use explicit, synchronous commits. A failed write cannot roll back another draft.
@MainActor @Observable final class Storage {
    let container: ModelContainer
    let context: ModelContext
    private(set) var revision = 0
    #if DEBUG
    var failNextSave = false
    #endif

    init(_ container: ModelContainer) throws {
        self.container = container
        context = container.mainContext
        context.autosaveEnabled = false
        _ = try context.fetchCount(FetchDescriptor<Home>())
    }

    @discardableResult func write<T>(_ change: () throws -> T) throws -> T {
        do {
            let value = try change()
            #if DEBUG
            if failNextSave {
                failNextSave = false
                throw InventoryError("Test write failed.")
            }
            #endif
            try context.save()
            revision += 1
            return value
        } catch {
            context.rollback()
            throw error
        }
    }

    @discardableResult func save(_ original: Original, room: Room, role: Role, item: Belonging? = nil) throws -> Assignment {
        guard let home = room.home, room.modelContext != nil, !room.isDeleted,
              item == nil || item?.room?.id == room.id,
              role != .receipt || item != nil, role != .overview || item == nil,
              original.type != "com.adobe.pdf" || role == .receipt
        else { throw InventoryError("Choose a valid room and item for this attachment.") }
        let id = original.id
        if let existing = try context.fetch(FetchDescriptor<MediaAsset>(predicate: #Predicate { $0.id == id })).first {
            guard let link = existing.links?.first, link.room?.id == room.id, link.role == role,
                  link.item?.id == item?.id else { throw InventoryError("This photo is already saved elsewhere.") }
            return link
        }
        return try write {
            let asset = MediaAsset(id: id, home: home, type: original.type, width: original.width, height: original.height, data: original.data)
            context.insert(asset)
            let link = Assignment(asset: asset, room: room, role: role, sequence: home.nextSequence)
            home.nextSequence += 1
            context.insert(link)
            link.item = item
            item?.reviewed = false
            return link
        }
    }
}

extension View {
    func problem(_ message: Binding<String?>) -> some View {
        alert("Casa Central", isPresented: Binding(get: { message.wrappedValue != nil }, set: {
            if !$0 { message.wrappedValue = nil }
        })) { Button("OK") {} } message: { Text(message.wrappedValue ?? "") }
    }
}
