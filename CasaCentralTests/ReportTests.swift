import ImageIO
import PDFKit
import SwiftData
import Testing

@testable import CasaCentral

@MainActor
struct ReportTests {
    @Test func layoutReference() async throws {
        let storage = try Storage(InventorySchema.open(memory: true))
        let home = Home("Nguyen residence")
        storage.context.insert(home)
        home.address = "412 Oak Lane\nPortland, OR 97201"
        home.client = "Sample homeowner"
        home.email = "owner@example.com"
        home.phone = "5035550100"
        home.start = "2026-11-18"
        home.end = "2026-11-25"
        let room = Room("Living Room", in: home)
        storage.context.insert(room)
        let landscape = try fixture("report-landscape.jpg")
        let portrait = try fixture("report-portrait.jpg")
        let receipt = try fixture("receipt.png")
        let pages = try fixture("receipt-two-pages.pdf")
        let overview = try storage.save(Original(landscape), room: room, role: .overview)
        home.coverID = overview.asset?.id
        func add(_ title: String, _ photos: [Data], _ receipts: [Data] = [], in destination: Room? = nil) throws {
            let target = destination ?? room
            let item = Belonging(in: target)
            storage.context.insert(item)
            item.name = title
            for photo in photos { try storage.save(Original(photo), room: target, role: .item, item: item) }
            for receipt in receipts {
                try storage.save(Original(receipt, allowPDF: true), room: target, role: .receipt, item: item)
            }
            if !title.hasPrefix("Draft") {
                item.cents = 129900
                item.category = "Electronics"
                item.brand = "Sample"
                item.serial = "0Z4K3XR"
                item.purchased = "2024-03-14"
                item.modelName = "QN65S90D"
                item.store = "Sample store"
                item.condition = "Good"
                item.notes = "Wall-mounted above fireplace. Original box kept in garage."
            } else {
                item.flaggedForReview = true
            }
        }
        try add("Landscape television", [landscape, portrait, landscape, portrait, portrait], [receipt, pages])
        try add("Single portrait", [portrait])
        try add("Two portraits", [portrait, portrait, landscape])
        try add("Portrait with receipt", [portrait], [receipt])
        try add("Portrait then landscape", [portrait, landscape], [receipt])
        try add("Draft with missing fields", [landscape])
        let kitchen = Room("Kitchen", in: home)
        storage.context.insert(kitchen)
        try add("Kitchen item", [landscape], in: kitchen)
        try storage.context.save()
        let file = try await Export.generate(
            container: storage.container, homeID: home.id,
            options: ReportOptions(
                organizer: "Sample organizer", business: "Organized homes",
                organizerPhone: "5035550123", organizerEmail: "organizer@example.com"))
        defer { file.remove() }
        let doc = try #require(PDFDocument(url: file.url))
        #expect(doc.pageCount == 16)
        #expect(
            doc.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String
                == "Sample organizer, Organized homes")
        let strings = (0..<doc.pageCount).map { doc.page(at: $0)?.string ?? "" }
        guard strings.count == 16 else { return }
        for index in strings.indices {
            #expect(doc.page(at: index)?.bounds(for: .mediaBox).size == CGSize(width: 612, height: 792))
            #expect(strings[index].contains("Page \(index + 1) of 16"))
        }
        #expect(strings[0].contains("HOMEOWNER"))
        #expect(strings[0].contains("(503) 555-0100"))
        #expect(strings[0].contains("owner@example.com"))
        #expect(strings[0].contains("(503) 555-0123"))
        #expect(strings[0].contains("organizer@example.com"))
        #expect(!strings[0].contains("flagged") && !strings[0].contains("PARTIAL INVENTORY"))
        #expect(strings[0].contains("1 without a recorded purchase price"))
        #expect(strings[0].contains("11-18-2026"))
        #expect(strings[1].contains("03-14-2024"))
        #expect(strings[2].contains("Photo 1 of 5"))
        #expect(strings[4].contains("Photo 5 of 5"))
        #expect(strings[5].contains("Receipt 2 of 3"))
        #expect(strings[6].contains("Receipt 3 of 3") && strings[6].contains("RECEIPTS"))
        #expect(strings[10].contains("Shown above"))
        #expect(strings[15].contains("Kitchen item"))
        let bytes = try Data(contentsOf: file.url)
        #expect(bytes.range(of: landscape) != nil)
        try TestOutput.attach(file.url)
    }
}

extension CasaCentralTests {
    @Test(arguments: [("5035550123", "  "), (" ", "organizer@example.com"), ("", "")])
    func optionalOrganizerContacts(phone: String, email: String) async throws {
        home.client = "Sample homeowner"
        home.phone = "5035550100"
        home.email = "owner@example.com"
        home.address = "412 Oak Lane"
        home.start = "2026-11-18"
        try storage.context.save()
        let options = ReportOptions(
            organizer: "Sample organizer", business: "Organized homes", organizerPhone: phone, organizerEmail: email)
        let file = try await Export.generate(container: storage.container, homeID: home.id, options: options)
        defer { file.remove() }
        let cover = try #require(PDFDocument(url: file.url)?.page(at: 0)?.string)
        #expect(cover.contains("(503) 555-0123") == !phone.trimmed.isEmpty)
        #expect(cover.contains("organizer@example.com") == !email.trimmed.isEmpty)
        #expect(!cover.contains("—"))
    }

    @Test func reportSummariesAndTextOnlyItems() async throws {
        let kitchen = Room("Kitchen", in: home)
        storage.context.insert(kitchen)
        func add(_ name: String, _ room: Room, category: String, cents: Int?, quantity: Int = 1) {
            let item = Belonging(in: room)
            storage.context.insert(item)
            item.name = name
            item.category = category
            item.cents = cents
            item.quantity = quantity
        }
        add("Lamp", room, category: "Lights", cents: 1500, quantity: 2)
        add("Mirror", room, category: "  ", cents: nil)
        add("Rug", room, category: "Decor", cents: 7000)
        add("Pendant", kitchen, category: " lights ", cents: 2500)
        try storage.save(Original(fixture()), room: room, role: .item, item: room.items.first)
        try storage.save(Original(fixture()), room: room, role: .item)
        let file = try await Export.generate(
            container: storage.container, homeID: home.id, options: ReportOptions(photos: false))
        defer { file.remove() }
        let doc = try #require(PDFDocument(url: file.url))
        let cover = try #require(doc.page(at: 0)?.string)
        #expect(cover.contains("4 items") && cover.contains("$125.00"))
        #expect(cover.contains("Summary by room") && cover.contains("Summary by category"))
        #expect(cover.contains("Uncategorized") && cover.contains("Lights") && cover.contains("Decor"))
        #expect(cover.contains("$100.00") && cover.contains("$55.00"))
        #expect(!cover.contains("Photos to Sort"))
        let table = try #require(doc.page(at: 1)?.string)
        #expect(!table.contains("Photo"))
        let details = try #require(doc.page(at: 2)?.string)
        #expect(details.contains("Lamp") && details.contains("Mirror") && details.contains("Rug"))
        #expect(!details.lowercased().contains("photo"))
        #expect(doc.pageCount == 5)
        Attachment.record(try Data(contentsOf: file.url), named: "Text-only.pdf")
    }

    @Test func reportContinuesLargeGalleriesAndSummaries() async throws {
        for number in 1...36 {
            let item = Belonging(in: room)
            storage.context.insert(item)
            item.name = "Fixture \(number)"
            item.category = "Category \(number)"
        }
        for _ in 1...7 {
            try storage.save(Original(fixture("report-landscape.jpg")), room: room, role: .overview)
        }
        let file = try await Export.generate(
            container: storage.container, homeID: home.id, options: ReportOptions(cover: false, photos: false))
        defer { file.remove() }
        let doc = try #require(PDFDocument(url: file.url))
        let continuation = try #require(doc.page(at: 1)?.string)
        #expect(continuation.contains("Summary by category") && continuation.contains("Category 36"))
        #expect(!continuation.contains("Summary by room"))
        #expect(doc.page(at: 2)?.string?.contains("ROOM OVERVIEW") == true)
        let lastOverview = try #require(doc.page(at: 3)?.string)
        #expect(lastOverview.contains("ROOM OVERVIEW") && lastOverview.contains("Fixture 1"))
        Attachment.record(try Data(contentsOf: file.url), named: "Large-gallery.pdf")
    }

    @Test func reportHonorsReceiptOrientationAfterEXIF() async throws {
        let pixels = try #require(UIImage(data: fixture("receipt.png"))?.cgImage)
        let crop = try ViewfinderCrop(region: CGRect(x: 0, y: 0, width: 1, height: 1))
        let original = try crop.original(from: pixels, metadata: [kCGImagePropertyOrientation as String: 6])
        let item = Belonging(in: room)
        storage.context.insert(item)
        let link = try storage.save(original, room: room, role: .receipt, item: item)
        let rotations = ReceiptRotations()
        for saved in [nil, ScanRotation.counterclockwise.rawValue, 0] {
            try storage.write { link.scanQuarterTurns = saved }
            let media = try await Evidence.expand([link], label: "Receipt", owner: item.title, rotations: rotations)
            let receipt = try #require(media.first)
            #expect(receipt.rotation == (saved == 0 ? .upright : .counterclockwise))
            #expect((receipt.ratio < 1) == (saved != 0))
            #expect(link.scanQuarterTurns == saved && link.asset?.originalData == original.data)
        }
        try storage.write { link.scanQuarterTurns = ScanRotation.counterclockwise.rawValue }
        let file = try await Export.generate(
            container: storage.container, homeID: home.id, options: ReportOptions(photos: false))
        defer { file.remove() }
        let doc = try #require(PDFDocument(url: file.url))
        let page = try #require(doc.page(at: 2))
        #expect(page.string?.contains("Receipt 1 of 1") == true)
        let image = page.thumbnail(of: CGSize(width: 1224, height: 1584), for: .mediaBox)
        let scale = CGFloat(try #require(image.cgImage).width) / 612
        let rect = CGRect(x: 48, y: 103, width: 516, height: 387)
            .applying(CGAffineTransform(scaleX: scale, y: scale))
        let area = try #require(image.cgImage?.cropping(to: rect))
        let bytes = try #require(UIImage(cgImage: area).pngData())
        let reading = try await Recognition.scan(bytes, pdf: false)
        #expect(reading.rotation == .upright)
        #expect(reading.text.contains("OAK HOME STORE"))
        Attachment.record(try Data(contentsOf: file.url), named: "Oriented-receipt.pdf")
    }
}

enum TestOutput {
    static func attach(_ url: URL) throws {
        let data = try Data(contentsOf: url)
        Attachment.record(data, named: "Native-report.pdf")
    }
}
