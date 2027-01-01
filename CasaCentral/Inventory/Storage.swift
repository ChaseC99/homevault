import ImageIO
import PDFKit
import SwiftData
import SwiftUI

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
            Self.thumbnail(data, size: 64) != nil
        else {
            throw InventoryError("Unable to read this file. Choose an intact image or an unlocked receipt PDF.")
        }
        let rotated = (info[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        width = rotated ? h : w
        height = rotated ? w : h
        type = uti as String
    }

    static func importReceipt(from url: URL) async throws -> Original {
        try Task.checkCancellation()
        let read = Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            try Task.checkCancellation()
            // Coordinate with Files providers so cloud-backed selections can be
            // materialized before reading. Keep the security scope through validation.
            var coordinationError: NSError?
            var result: Result<Original, Error>?
            NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) {
                localURL in
                result = Result {
                    try Task.checkCancellation()
                    let data = try Data(contentsOf: localURL)
                    try Task.checkCancellation()
                    return try Original(data, allowPDF: true)
                }
            }
            if let coordinationError { throw coordinationError }
            guard let result else { throw InventoryError("Unable to open this receipt.") }
            return try result.get()
        }
        return try await withTaskCancellationHandler {
            let original = try await read.value
            try Task.checkCancellation()
            return original
        } onCancel: {
            read.cancel()
        }
    }

    static func thumbnail(_ data: Data, size: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// All UI mutations use explicit, synchronous commits. A failed write cannot roll back another draft.
@MainActor @Observable final class Storage {
    let container: ModelContainer
    let context: ModelContext
    // Keep the few matching models registered so their transient flags survive refaulting.
    private let unavailableOriginals: [MediaAsset]
    @ObservationIgnored private(set) var thumbnailCleanup: Task<Void, Never>?
    private(set) var revision = 0
    #if DEBUG
        var failNextSave = false
    #endif

    init(_ container: ModelContainer) throws {
        self.container = container
        context = container.mainContext
        context.autosaveEnabled = false
        // Let the store check for nulls without loading full-resolution photos into the UI.
        unavailableOriginals = try context.fetch(FetchDescriptor<MediaAsset>(
            predicate: #Predicate { $0.originalData == nil }))
        for asset in unavailableOriginals { asset.originalMissing = true }
        _ = try context.fetchCount(FetchDescriptor<Home>())
    }

    @discardableResult func write<T>(retiring: [UUID] = [], _ change: () throws -> T) throws -> T {
        do {
            let result = try change()
            #if DEBUG
                if failNextSave {
                    failNextSave = false
                    throw InventoryError("Test write failed.")
                }
            #endif
            let retired = retiring + context.deletedModelsArray.compactMap { ($0 as? MediaAsset)?.id }
            try context.save()
            if !retired.isEmpty {
                thumbnailCleanup = Task { await ThumbnailCache.shared.remove(retired) }
            }
            revision += 1
            return result
        } catch {
            if #unavailable(iOS 26) { restoreLoadedValues() }
            context.rollback()
            throw error
        }
    }

    // On iOS 18 rollback removes the pending change set, but loaded objects may still
    // expose the rejected values and inverse relationships. Refresh only affected
    // records from a clean reader before rolling back. Never save the repair.
    private func restoreLoadedValues() {
        let reader = ModelContext(container)
        let inserted = context.insertedModelsArray
        let newIDs = Set(inserted.map(\.persistentModelID))
        let changed = context.changedModelsArray.filter { !newIDs.contains($0.persistentModelID) }
        func local<T: PersistentModel>(_ other: T?) -> T? {
            guard let other else { return nil }
            return context.model(for: other.persistentModelID) as? T
        }
        for model in inserted {
            switch model {
            case let link as Assignment:
                link.room = nil
                link.item = nil
                link.asset = nil
            case let asset as MediaAsset: asset.home = nil
            case let item as Belonging: item.room = nil
            case let room as Room: room.home = nil
            default: break
            }
        }
        for model in changed {
            let saved = reader.model(for: model.persistentModelID)
            switch (model, saved) {
            case (let home as Home, let old as Home):
                home.nextSequence = old.nextSequence
                home.name = old.name
                home.address = old.address
                home.client = old.client
                home.email = old.email
                home.phone = old.phone
                home.latitude = old.latitude
                home.longitude = old.longitude
                home.accuracy = old.accuracy
                home.start = old.start
                home.end = old.end
                home.coverID = old.coverID
            case (let room as Room, let old as Room):
                room.coverID = old.coverID
                room.name = old.name
            case (let item as Belonging, let old as Belonging):
                try? ItemDraft(old).apply(to: item)
                item.number = old.number
                item.coverID = old.coverID
                item.room = local(old.room)
                item.flaggedForReview = old.flaggedForReview
            case (let link as Assignment, let old as Assignment):
                link.item = local(old.item)
                link.room = local(old.room)
                link.position = old.position
                link.purpose = old.purpose
                link.recognizedText = old.recognizedText
                link.recognitionError = old.recognitionError
                link.receiptName = old.receiptName
                link.scanQuarterTurns = old.scanQuarterTurns
            case (let asset as MediaAsset, let old as MediaAsset):
                asset.exteriorPosition = old.exteriorPosition
            default: break
            }
        }
    }

    @discardableResult func save(_ original: Original, room: Room, role: Role, item: Belonging? = nil) throws
        -> Assignment
    {
        guard room.modelContext == context, !room.isDeleted, let home = room.home,
            item == nil || (item?.modelContext == context && item?.isDeleted == false && item?.room == room),
            (role != .receipt && role != .serial) || item != nil, role != .overview || item == nil,
            original.type != "com.adobe.pdf" || role == .receipt
        else { throw InventoryError("Choose a valid room and item for this attachment.") }
        let id = original.id
        if let existing = try context.fetch(FetchDescriptor<MediaAsset>(predicate: #Predicate { $0.id == id }))
            .first
        {
            guard let link = existing.links?.first(where: {
                $0.room?.id == room.id && $0.role == role && $0.item?.id == item?.id
            })
            else { throw InventoryError("This photo is already saved elsewhere.") }
            return link
        }
        return try write {
            let asset = MediaAsset(
                id: id, home: home, type: original.type, width: original.width, height: original.height,
                data: original.data)
            context.insert(asset)
            let link = Assignment(asset: asset, room: room, role: role, sequence: home.nextSequence)
            home.nextSequence += 1
            context.insert(link)
            link.item = item
            return link
        }
    }

    /// Keep the label even if the gallery photo is later moved or removed.
    func serialScan(of photo: Assignment, for item: Belonging) throws -> Assignment {
        guard photo.modelContext == context, !photo.isDeleted, photo.role == .item, photo.item == item,
            let room = item.room, photo.room == room, let home = room.home,
            let asset = photo.asset, asset.originalData != nil
        else { throw InventoryError("Original photo unavailable.") }
        if let saved = item.serialScans.first(where: { $0.asset == asset }) { return saved }
        return try write {
            let link = Assignment(asset: asset, room: room, role: .serial, sequence: home.nextSequence)
            home.nextSequence += 1
            context.insert(link)
            link.item = item
            return link
        }
    }

    /// A shared original has a separate attachment, name and review history on each item.
    func attachReceipt(_ source: Assignment, to item: Belonging) throws -> Assignment {
        guard source.modelContext == context, !source.isDeleted, source.role == .receipt,
            item.modelContext == context, !item.isDeleted, let room = item.room, let home = room.home,
            source.item?.room?.home == home, let asset = source.asset, asset.home == home, asset.originalData != nil
        else { throw InventoryError("Choose an available receipt from this property.") }
        if let saved = item.receipts.first(where: { $0.asset == asset }) { return saved }
        return try write {
            let link = Assignment(asset: asset, room: room, role: .receipt, sequence: home.nextSequence)
            home.nextSequence += 1
            context.insert(link)
            link.item = item
            link.receiptName = source.receiptName
            link.recognizedText = source.recognizedText
            link.recognitionError = source.recognitionError
            link.scanQuarterTurns = source.scanQuarterTurns
            return link
        }
    }
}

extension View {
    func problem(_ message: Binding<String?>) -> some View {
        alert(
            "Casa Central",
            isPresented: Binding(
                get: { message.wrappedValue != nil },
                set: {
                    if !$0 { message.wrappedValue = nil }
                })
        ) {
            Button("OK") {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
