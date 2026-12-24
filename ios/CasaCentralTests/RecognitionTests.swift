import Foundation
import Testing

@testable import CasaCentral

struct RecognitionTests {
    @Test func suggestions() {
        let result = ReceiptFields("HOME GOODS\n11/21/2026\nSUBTOTAL 70.00\nTAX 5.00\nTOTAL $75.00")
        #expect(result.total == 7500)
        #expect(result.store == "HOME GOODS")
        #expect(result.date == "2026-11-21")
        #expect(ReceiptFields("SHOP\nSUBTOTAL $4.00").total == nil)
        #expect(ReceiptFields("02/29/2025").date == nil)
        #expect(ReceiptFields("02/29/2024").date == "2024-02-29")
        #expect(ReceiptFields("Bed Bath & Beyond").store == "Bed Bath & Beyond")
        #expect(ReceiptFields("& i | - NAME nr em— a\n11/21/2026").store == "NAME")
        #expect(ReceiptFields.serial("MODEL X1000\nS/N: AB-2026-001") == "AB-2026-001")
        #expect(ReceiptFields.serial("MODEL X1000\nSKU 938472") == nil)
    }
    @Test(arguments: [
        "11 . 21 . 2026", "PURCHASE DATE: 11 / 2I / 2O26", "November 21, 2026", "21-Nov-26", "2026-11-21",
    ])
    func dates(text: String) { #expect(ReceiptFields(text).date == "2026-11-21") }

    @Test func receiptImage() async throws {
        let bytes = try fixture("receipt.png")
        let text = try await Recognition.read(bytes, pdf: false)
        #expect(text.localizedCaseInsensitiveContains("OAK HOME STORE"))
        #expect(text.contains("760.00"))
    }

    @Test func readPages() async throws {
        let original = try Original(fixture("receipt-two-pages.pdf"), allowPDF: true)
        #expect(original.type == "com.adobe.pdf")
        let text = try await Recognition.read(original.data, pdf: true)
        #expect(!text.isEmpty)
    }
}
