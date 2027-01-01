import Foundation
import PDFKit
import SwiftData
import Testing

@testable import CasaCentral

/// Synthetic scale regression. Run explicitly with TEST_RUNNER_CASA_SCALE=1.
/// The inputs use full-size but easily compressed fixtures. Hardware limits require varied originals.
@MainActor
struct ScaleTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CASA_SCALE"] == "1"), arguments: [500, 2000])
    func exportWorkload(photos: Int) async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Scale.store")
        let rooms = photos == 500 ? 10 : 25
        let items = photos == 500 ? 150 : 500
        let receipts = photos == 500 ? 25 : 100
        let samples = try [fixture("report-landscape.jpg"), fixture("report-portrait.jpg")]
        let pdf = try fixture("receipt-two-pages.pdf")
        let start = Date()
        let homeID: UUID
        do {
            let storage = try Storage(InventorySchema.open(url: url))
            let home = Home("Scale \(photos)")
            storage.context.insert(home)
            homeID = home.id
            for n in 0..<rooms {
                let room = Room("Bedroom", in: home)
                storage.context.insert(room)
                for index in 0..<(items / rooms) {
                    let item = Belonging(in: room)
                    storage.context.insert(item)
                    item.name = "Test item \(index)"
                    item.cents = 38000
                    item.quantity = 2
                    for p in stride(from: index, to: photos / rooms, by: items / rooms) {
                        try autoreleasepool {
                            _ = try storage.save(Original(samples[p % 2]), room: room, role: .item, item: item)
                        }
                    }
                    if n * (items / rooms) + index < receipts {
                        try storage.save(Original(pdf, allowPDF: true), room: room, role: .receipt, item: item)
                    }
                }
            }
        }
        let reopened = try Storage(InventorySchema.open(url: url))
        let saved = try #require(reopened.context.fetch(FetchDescriptor<Home>()).first)
        #expect(saved.assets?.count == photos + receipts)
        #expect(saved.items.count == items)
        #expect(saved.total == Decimal(760 * items))
        let generated = Date()
        let file = try await Export.generate(
            container: reopened.container, homeID: homeID, options: ReportOptions())
        defer { file.remove() }
        let document = try #require(PDFDocument(url: file.url))
        let size = try file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        #expect(document.pageCount > items)
        print(
            "Scale \(photos): \(document.pageCount) pages, \(size) bytes, save/reopen \(generated.timeIntervalSince(start))s, export \(Date().timeIntervalSince(generated))s"
        )
    }
}
