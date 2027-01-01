import Foundation
import Testing

@testable import CasaCentral

struct RecognitionTests {
    @Test(arguments: [
        ("CUSTOMER COPY\nSales Receipt\nOAK HOME STORE #1203\n123 Pine St", "OAK HOME STORE"),
        ("Payment Center\nInvoice #881\nSold by: Oak & Pine, LLC\nBill to: Morgan", "Oak & Pine, LLC"),
        ("Tax Invoice\nMerchant Name:\nMacy's\nPortland, OR 97201", "Macy's"),
        ("WELCOME TO THE HOME DEPOT\nStore #0123", "THE HOME DEPOT"),
        ("Order Confirmation\nYour receipt from Maison Arlo", "Maison Arlo"),
        ("*** 7-Eleven #13241 ***\nCashier 99", "7-Eleven"),
        ("Store: H&M\n01/01/2025", "H&M"),
        ("www.example.com\n123 Main Street\nPortland, OR 97201\n(503) 555-0111\nWest Elm", "West Elm"),
        ("Luna Studio — Sales Receipt\nOrder 125", "Luna Studio"),
    ])
    func merchantHeaders(text: String, merchant: String) {
        #expect(ReceiptFields(text).store == merchant)
    }

    @Test func noMerchantAndManualTitles() {
        let fields = ReceiptFields("Customer Copy\nInvoice #A-1234\nQty   Description\nOak desk\nTOTAL\n$1,185.99")
        #expect(fields.store == nil)
        #expect(fields.title(customName: nil, pdf: true) == "Receipt #A-1234")
        #expect(fields.total == 118599)
        #expect(ReceiptFields("PAYMENT RECEIPT\nBill to\nJane Smith\nTotal $22.00").store == nil)
        let named = ReceiptFields("Store: Cedar Co\nTOTAL $102.40\nAmount Due $0.00")
        #expect(named.title(customName: "Desk invoice", pdf: false) == "Desk invoice")
        #expect(named.title(customName: nil, pdf: false) == "Cedar Co")
        #expect(named.total == 10240)
        #expect(ReceiptFields("Sales receipt\nTOTAL\nTax 7.00").total == nil)
    }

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
        let fields = ReceiptFields(text)
        #expect(fields.store == "OAK HOME STORE")
        #expect(fields.total == 76000)
        #expect(fields.date == "2026-11-21")
    }

    @Test func readPages() async throws {
        let original = try Original(fixture("receipt-two-pages.pdf"), allowPDF: true)
        #expect(original.type == "com.adobe.pdf")
        let text = try await Recognition.read(original.data, pdf: true)
        #expect(!text.isEmpty)
    }
}

extension RecognitionTests {
    @Test func productLabelsProvideIndependentSuggestions() {
        let all = ProductFieldsScan("Brand: Oak Home\nModel No. AH-203\nS/N: SN87543")
        #expect(all.brand == "Oak Home")
        #expect(all.model == "AH-203")
        #expect(all.serial == "SN87543")
        let line = ProductFieldsScan("Manufacturer: North Light Model X1000 Serial Number: AB-2026-001")
        #expect(line.brand == "North Light")
        #expect(line.model == "X1000")
        #expect(line.serial == "AB-2026-001")
        let onlyModel = ProductFieldsScan("MODEL: W123456")
        #expect(onlyModel.model == "W123456")
        #expect(onlyModel.serial == nil && onlyModel.brand == nil)
        let noLabel = ProductFieldsScan("MADE IN USA\nA0990X")
        #expect(noLabel.serial == "A0990X")
        #expect(noLabel.brand == nil && noLabel.model == nil)
    }
}
