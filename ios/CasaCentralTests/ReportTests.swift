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
            options: ReportOptions(organizer: "Sample organizer", business: "Organized homes"))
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
        #expect(!strings[0].contains("flagged") && !strings[0].contains("PARTIAL INVENTORY"))
        #expect(strings[0].contains("1 without a recorded purchase price"))
        #expect(strings[0].contains("11-18-2026"))
        #expect(strings[1].contains("03-14-2024"))
        #expect(strings[2].contains("Photo 1 of 5"))
        #expect(strings[4].contains("Photo 5 of 5"))
        #expect(strings[5].contains("Receipt 2 of 3"))
        #expect(strings[6].contains("Receipt 3 of 3"))
        #expect(strings[10].contains("Shown above"))
        #expect(strings[15].contains("Kitchen item"))
        let bytes = try Data(contentsOf: file.url)
        #expect(bytes.range(of: landscape) != nil)
        try TestOutput.attach(file.url)
    }
}

enum TestOutput {
    static func attach(_ url: URL) throws {
        let data = try Data(contentsOf: url)
        Attachment.record(data, named: "Native-report.pdf")
    }
}
