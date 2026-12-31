import CoreImage
import ImageIO
import SwiftData
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import CasaCentral

extension CasaCentralTests {
    @Test func reuseReceiptWithinProperty() throws {
        let source = Belonging(in: room)
        let kitchen = Room("Kitchen", in: home)
        let target = Belonging(in: kitchen)
        let third = Belonging(in: kitchen)
        let other = Home("Other")
        let outside = Belonging(in: Room("Kitchen", in: other))
        try storage.write {
            storage.context.insert(source)
            storage.context.insert(kitchen)
            storage.context.insert(target)
            storage.context.insert(third)
            storage.context.insert(other)
            storage.context.insert(outside)
        }
        let pdf = try Original(fixture("receipt-two-pages.pdf"), allowPDF: true)
        let original = try storage.save(pdf, room: room, role: .receipt, item: source)
        try storage.write {
            original.receiptName = "Order 12"
            original.recognizedText = "OAK HOME STORE\n11/21/2026\nTOTAL $159.98"
            original.scanQuarterTurns = 1
        }
        #expect(target.availableReceipts == [original])
        #expect(source.availableReceipts.isEmpty && outside.availableReceipts.isEmpty)
        #expect(throws: InventoryError.self) { try storage.attachReceipt(original, to: outside) }
        storage.failNextSave = true
        #expect(throws: InventoryError.self) { try storage.attachReceipt(original, to: target) }
        #expect(target.receipts.isEmpty && !original.sharedReceipt)

        let copy = try storage.attachReceipt(original, to: target)
        #expect(try storage.attachReceipt(original, to: target) === copy)
        #expect(copy.asset === original.asset && home.assets?.count == 1)
        #expect(copy.room == kitchen && copy.item == target && original.item == source)
        #expect(copy.recognizedText == original.recognizedText && copy.scanQuarterTurns == 1)
        #expect(copy.receiptName == "Order 12")
        #expect(copy.sharedReceipt && original.sharedReceipt)
        #expect(target.availableReceipts.isEmpty && third.availableReceipts.count == 1)
        try storage.write { copy.receiptName = "Appliances" }
        #expect(original.receiptName == "Order 12")

        var draft = ItemDraft(target)
        let details = ScanDetail.suggestions(role: .receipt, text: copy.recognizedText, draft: draft,
                                             sharedReceipt: copy.sharedReceipt)
        ScanDetail.apply(details, to: &draft)
        #expect(draft.store == "OAK HOME STORE" && draft.purchased == "2026-11-21")
        #expect(draft.price.isEmpty)
        try storage.remove(room)
        #expect(copy.asset?.originalData == pdf.data && !copy.sharedReceipt)
        try storage.remove([copy])
        #expect(home.assets?.isEmpty == true)
    }

    @Test func storeNamesIgnoreCaseAndOuterWhitespace() {
        #expect(ItemFilter.distinctNames([" Cedar Home ", "", "oak", " \n", "cedar home"]) == ["Cedar Home", "oak"])
    }

    @Test func confirmLabelWithCorrectionsAndExclusions() throws {
        var draft = ItemDraft(Belonging(in: room))
        draft.serial = "Existing"
        let text = "Brand: Oak Home\nModel: AX-572\nSerial: 804267"
        var details = ScanDetail.suggestions(role: .serial, text: text, draft: draft)
        #expect(details.map(\.id) == [.serial, .brand, .model])
        #expect(details.filter(\.included).map(\.id) == [.brand, .model])
        let serial = try #require(details.firstIndex { $0.id == .serial })
        let brand = try #require(details.firstIndex { $0.id == .brand })
        details[serial].selected = true
        details[serial].value = " 804268 "
        details[brand].excluded = true
        #expect(draft.serial == "Existing" && draft.model.isEmpty)
        ScanDetail.apply(details, to: &draft)
        #expect(draft.serial == "804268" && draft.brand.isEmpty && draft.model == "AX-572")
        draft.model = "Newer edit"
        ScanDetail.apply(details, to: &draft)
        #expect(draft.model == "Newer edit")
    }

    @Test func receiptPriceIsIncludedByDefaultAndSupportsCorrections() throws {
        var draft = ItemDraft(Belonging(in: room))
        let text = "OAK HOME STORE\n11/21/2026\nTOTAL $159.98"
        var details = ScanDetail.suggestions(role: .receipt, text: text, draft: draft)
        #expect(details.filter(\.included).map(\.id) == [.store, .date, .price])
        let index = try #require(details.firstIndex { $0.id == .price })
        #expect(details[index].value == "159.98" && draft.price.isEmpty)
        details[index].excluded = true
        var skipped = draft
        ScanDetail.apply(details, to: &skipped)
        #expect(skipped.store == "OAK HOME STORE" && skipped.purchased == "2026-11-21" && skipped.price.isEmpty)
        details[index].excluded = false
        details[index].value = "79.999"
        #expect(details[index].priceError != nil && !details[index].included)
        details[index].value = "79.99"
        ScanDetail.apply(details, to: &draft)
        #expect(draft.price == "79.99" && draft.store == "OAK HOME STORE")
    }

    @Test func receiptSplitsTotalAndProtectsExistingPrice() throws {
        var draft = ItemDraft(Belonging(in: room))
        draft.purchased = "2026-11-20"
        draft.quantity = "2"
        let text = "OAK HOME STORE\n11/21/2026\nTOTAL $159.98"
        let details = ScanDetail.suggestions(role: .receipt, text: text, draft: draft)
        #expect(details.filter(\.included).map(\.id) == [.store, .price])
        ScanDetail.apply(details, to: &draft)
        #expect(draft.price == "79.99" && draft.purchased == "2026-11-20")
        draft.price = "80"
        var price = try #require(ScanDetail.suggestions(role: .receipt, text: text, draft: draft).first { $0.id == .price })
        #expect(!price.included && price.value == "79.99")
        ScanDetail.apply([price], to: &draft)
        #expect(draft.price == "80")
        price.selected = true
        ScanDetail.apply([price], to: &draft)
        #expect(draft.price == "79.99")
        price.value = "80.00"
        #expect(price.alreadySet && !price.included)
    }

    @Test func importCollectsOnlyNewScansAndDoesNotBlendReceipts() async throws {
        let item = Belonging(in: room)
        storage.context.insert(item)
        let first = try storage.save(Original(fixture("receipt.png")), room: room, role: .receipt, item: item)
        let second = try storage.save(Original(fixture("blank.png")), room: room, role: .receipt, item: item)
        let reader = ScanReader()
        reader.importScan(first, storage: storage)
        reader.importScan(second, storage: storage)
        #expect(reader.session == nil)
        reader.finishImport()
        #expect(reader.session?.scans == [first, second])
        await reader.finish()
        #expect(reader.pending.isEmpty && !first.recognizedText.isEmpty && !second.recognitionError.isEmpty)
        #expect(item.store.isEmpty && item.purchased.isEmpty && item.cents == nil)
        reader.session = nil
        reader.finishImport()
        #expect(reader.session == nil && item.receipts.count == 2)
    }

    @Test func labelPhotoSurvivesNoTextAndReopen() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "inventory")
        let original = try Original(fixture("blank.png"))
        do {
            let writer = try Storage(InventorySchema.open(url: url))
            let home = Home("Property")
            writer.context.insert(home)
            let room = Room("Office", in: home)
            writer.context.insert(room)
            let item = Belonging(in: room)
            writer.context.insert(item)
            let scan = try writer.save(original, room: room, role: .serial, item: item)
            #expect(scan.asset?.originalData == original.data)
            let reader = ScanReader()
            reader.read(scan, storage: writer)
            await reader.finish()
            #expect(!scan.recognitionError.isEmpty)
            try writer.write { scan.scanQuarterTurns = 1 }
        }
        let reopened = try Storage(InventorySchema.open(url: url))
        let item = try #require(reopened.context.fetch(FetchDescriptor<Belonging>()).first)
        let scan = try #require(item.serialScans.first)
        #expect(scan.asset?.originalData == original.data)
        #expect(scan.previewRotation == .clockwise)
        #expect(!scan.recognitionError.isEmpty)
        #expect(item.photos.isEmpty && !item.hasReceipt && item.room?.pending.isEmpty == true)
        let destination = Room("Kitchen", in: try #require(item.room?.home))
        reopened.context.insert(destination)
        try reopened.move(item, to: destination)
        #expect(scan.room == destination)
        try reopened.remove(item)
        #expect(try reopened.context.fetchCount(FetchDescriptor<MediaAsset>()) == 0)
        #expect(try reopened.context.fetchCount(FetchDescriptor<Assignment>()) == 0)
    }

    @Test func labelScanReusesItemOriginalAndDoesNotChangeCover() throws {
        let original = try Original(fixture())
        let photo = try storage.save(original, room: room, role: .item)
        let item = try storage.createItem(named: "Desk", photos: [photo.id], in: room)
        try storage.write { item.coverID = original.id }
        let link = try storage.serialScan(of: photo, for: item)
        #expect(try storage.serialScan(of: photo, for: item) === link)
        #expect(link.asset === photo.asset)
        #expect(item.serialScans == [link] && item.photos == [photo])
        #expect(home.assets?.count == 1)
        try storage.remove([link])
        #expect(item.coverID == original.id)
        #expect(photo.asset?.originalData == original.data)
        let second = try storage.serialScan(of: photo, for: item)
        try storage.remove([photo])
        #expect(item.photos.isEmpty && item.serialScans == [second])
        #expect(second.asset?.originalData == original.data)
        try storage.remove([second])
        #expect(home.assets?.isEmpty == true)
    }

    @Test func labelSaveIsAtomicAndRequiresItemAndImage() throws {
        let item = Belonging(in: room)
        try storage.write { storage.context.insert(item) }
        let original = try Original(fixture())
        let pdf = try Original(fixture("receipt-two-pages.pdf"), allowPDF: true)
        #expect(throws: InventoryError.self) { try storage.save(original, room: room, role: .serial) }
        #expect(throws: InventoryError.self) { try storage.save(pdf, room: room, role: .serial, item: item) }
        storage.failNextSave = true
        #expect(throws: InventoryError.self) { try storage.save(original, room: room, role: .serial, item: item) }
        #expect(item.serialScans.isEmpty)
        let scan = try storage.save(original, room: room, role: .serial, item: item)
        #expect(try storage.save(original, room: room, role: .serial, item: item) === scan)
        #expect(item.serialScans == [scan] && home.assets?.count == 1)
    }

    @Test func sharePreservesOriginalTypeNameAndBytes() throws {
        for name in ["receipt-two-pages.pdf", "receipt.png", "photo-1.jpg"] {
            let original = try Original(fixture(name), allowPDF: true)
            let file = try ExportFile.original(original.data, type: original.type, name: "Order/April:2")
            defer { file.remove() }
            #expect(file.url.deletingPathExtension().lastPathComponent == "Order-April-2")
            #expect(UTType(filenameExtension: file.url.pathExtension)?.identifier == original.type)
            #expect(try Data(contentsOf: file.url) == original.data)
        }
    }

    @Test func scanRotationsUseTextDirectionAfterEXIF() async throws {
        let bytes = try fixture("receipt.png")
        let pixels = try #require(UIImage(data: bytes)?.cgImage)
        let crop = try ViewfinderCrop(region: CGRect(x: 0, y: 0, width: 1, height: 1))
        for (exif, correction) in [(1, ScanRotation.upright), (3, .upsideDown), (6, .counterclockwise), (8, .clockwise)] {
            let original = try crop.original(from: pixels, metadata: [kCGImagePropertyOrientation as String: exif])
            let scan = try await Recognition.scan(original.data, pdf: false)
            #expect(scan.rotation == correction)
            #expect(ReceiptFields(scan.text).store == "OAK HOME STORE")
            #expect(ReceiptFields(scan.text).total == 76000)
            let image = try #require(UIImage(data: original.data))
            #expect(scan.rotation.applying(to: image).imageOrientation == .up)
            let thumb = try #require(Original.thumbnail(original.data, size: 240))
            let preview = scan.rotation.applying(to: UIImage(cgImage: thumb))
            #expect(preview.size.height > preview.size.width)
        }
    }

    @Test func orientingAnExistingReceiptLeavesSavedDetailsAlone() async throws {
        let item = Belonging(in: room)
        storage.context.insert(item)
        let pixels = try #require(UIImage(data: fixture("receipt.png"))?.cgImage)
        let crop = try ViewfinderCrop(region: CGRect(x: 0, y: 0, width: 1, height: 1))
        let original = try crop.original(from: pixels, metadata: [kCGImagePropertyOrientation as String: 6])
        let link = try storage.save(original, room: room, role: .receipt, item: item)
        try storage.write {
            link.receiptName = "My receipt"
            link.recognizedText = "Saved text"
        }
        var draft = ItemDraft(item)
        let reader = ScanReader()
        reader.read(link, storage: storage, orientationOnly: true)
        await reader.finish()
        #expect(link.previewRotation == .counterclockwise)
        #expect(link.receiptName == "My receipt" && link.recognizedText == "Saved text")
        #expect(draft.store.isEmpty && draft.purchased.isEmpty)
        try storage.write { link.scanQuarterTurns = 0 }
        reader.read(link, storage: storage)
        await reader.finish()
        #expect(link.previewRotation == .upright)
        #expect(draft.store.isEmpty)
        let details = ScanDetail.suggestions(role: .receipt, text: link.recognizedText, draft: draft)
        ScanDetail.apply(details, to: &draft)
        #expect(draft.store == "OAK HOME STORE" && link.asset?.originalData == original.data)
    }

    @Test func sidewaysLabelPreservesSourceAndManualValues() async throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 480, height: 320))
        let label = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 480, height: 320))
            let text = "Brand: Oak Home\nModel: AX-572\nSerial: 804267"
            (text as NSString).draw(at: CGPoint(x: 20, y: 40), withAttributes: [
                .font: UIFont.systemFont(ofSize: 30), .foregroundColor: UIColor.black,
            ])
        }
        let sideways = try #require(CIImage(image: label)?.oriented(.right))
        let image = try #require(CIContext().createCGImage(sideways, from: sideways.extent))
        let data = try #require(UIImage(cgImage: image).pngData())
        let item = Belonging(in: room)
        storage.context.insert(item)
        let link = try storage.save(Original(data), room: room, role: .serial, item: item)
        var draft = ItemDraft(item)
        draft.serial = "Manual"
        let reader = ScanReader()
        reader.importScan(link, storage: storage)
        reader.finishImport()
        await reader.finish()
        #expect(link.previewRotation == .counterclockwise)
        #expect(ProductFieldsScan(link.recognizedText).serial == "804267")
        #expect(link.asset?.originalData == data && draft.serial == "Manual")
        #expect(reader.session?.scans == [link])
        #expect(draft.brand.isEmpty && draft.store.isEmpty)
        let details = ScanDetail.suggestions(role: .serial, text: link.recognizedText, draft: draft)
        ScanDetail.apply(details, to: &draft)
        #expect(draft.serial == "Manual" && draft.model == "AX-572")
    }
}
