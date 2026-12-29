import Foundation
import Testing

@testable import CasaCentral

struct ReceiptParsingTests {
    @Test func labelAndPriceColumns() {
        func fragment(_ text: String, x: CGFloat, y: CGFloat) -> ReceiptLayout.Fragment {
            .init(text: text, box: CGRect(x: x, y: y, width: 0.3, height: 0.04), rise: 0.018)
        }
        let lines = ReceiptLayout.rows([
            fragment("Tax", x: 0.1, y: 0.65),
            fragment("Total", x: 0.1, y: 0.60),
            fragment("Cash", x: 0.1, y: 0.55),
            fragment("$1.20", x: 0.6, y: 0.68),
            fragment("$13.20", x: 0.6, y: 0.63),
            fragment("$20.00", x: 0.6, y: 0.58),
        ])
        #expect(lines == ["Tax $1.20", "Total $13.20", "Cash $20.00"])
    }

    @Test(arguments: [
        "Subtotal 24.00\nTOTAL TAX $1.75\nTOTAL $25.75\nGST Summary\nTOTAL 24.00 1.75",
        "SUB-TOTAL 24.00\nGrand Total\n$25.75\nCash $30.00\nChange 4.25",
        "Total before tax $24.00\nTotal including tax $25.75\nTotal savings $2.00",
        "TOTAL\nUSD $25.75",
        "Amount Paid 25.75\nAmount due 0.00",
        "Total 25.75\nPrevious balance 10.00\nTotal due 35.75",
        "Total Qty: 1.00\nTotal Excl. GST 24.00\nTotal Incl. GST 25.74\nRounded Total RM25.75",
    ])
    func purchaseAmount(_ text: String) { #expect(ReceiptFields(text).total == 2575) }

    @Test(arguments: [
        "SUBTOTAL $10.00", "SUB-TOTAL 12.00", "Total items: 2.00", "Total GST 7.00",
        "Total savings $5.00", "Total\nCash 40.00", "Total\n1.00\n2.00", "TOTAL TAX 1.75",
        "Total $-10.00", "Total ($10.00)", "Total 1,2.34", "TOTAL 1.999", "TOTAL 12.00 1.50",
        "Total 99999999999999999999999.99", "Change Due $5.00", "TOTAL\n\n",
    ])
    func skipUnsafePrices(_ text: String) { #expect(ReceiptFields(text).total == nil) }

    @Test func disambiguateDates() {
        #expect(ReceiptFields("12/05/2024").date == "2024-12-05")
        #expect(ReceiptFields("12/05/2024\nTOTAL RM 13.50").date == "2024-05-12")
        #expect(ReceiptFields("29-02-24").date == "2024-02-29")
        #expect(ReceiptFields("31-04-2024").date == nil)
        #expect(ReceiptFields("Expires 12/31/26\nDue date 11/21/26").date == nil)
        #expect(ReceiptFields("01/03/2025\nOrder date 12/19/24\nShip date 12/23/24").date == "2024-12-19")
    }

    @Test func merchantHeaders() {
        #expect(ReceiptFields("Receipt\n123 Main Street\nMerchant: 7-Eleven").store == "7-Eleven")
        #expect(ReceiptFields("From: Sales\nSubject: Receipt\nThe Wood Shop").store == "The Wood Shop")
        #expect(ReceiptFields("Sales receipt\nStore: H&M").store == "H&M")
        #expect(ReceiptFields("Welcome to Cedar Market\nCashier 18").store == "Cedar Market")
        #expect(ReceiptFields("Receipt #451\nSKU\nFloor Lamp\nTOTAL 32.00").store == nil)
        #expect(ReceiptFields("Tools &\nHardware\n100 Main Ave.").store == "Tools & Hardware")
        #expect(ReceiptFields("Invoice\nDate: 02/29/2024\nTOTAL 70.00").store == nil)
    }
}
