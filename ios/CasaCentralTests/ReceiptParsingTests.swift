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
        "Order total\nIncludes fees and taxes\nYou saved a total of\n$25.75\n$9.00",
        "You saved a total of $9.00\nOrder total $25.75",
        "APPROVED - Purchase\nAMOUNT: $25.75",
        "APPROVED - Purchase\nAMOUNT: $3.00\nGrand total: $25.75",
        "Amount Paid 25.75\nAmount due 0.00",
        "Total 25.75\nPrevious balance 10.00\nTotal due 35.75",
        "Total Qty: 1.00\nTotal Excl. GST 24.00\nTotal Incl. GST 25.74\nRounded Total RM25.75",
    ])
    func purchaseAmount(_ text: String) { #expect(ReceiptFields(text).total == 2575) }

    @Test(arguments: [
        "SUBTOTAL $10.00", "SUB-TOTAL 12.00", "Total items: 2.00", "Total GST 7.00",
        "Total savings $5.00", "Total\nCash 40.00", "Total\n1.00\n2.00", "TOTAL TAX 1.75",
        "You saved a total of $9.00", "Order total\nSavings\n$5.00", "Grand Total\nSavings\n$4.00\n$5.00\n$6.00",
        "Amount: 12.30", "Not approved - Purchase\nAmount: 12.30", "Approved - Refund\nAmount: 12.30",
        "Split tender\nAPPROVED - Purchase\nAmount: 12.30", "TOTAL 12.30 -",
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

    @Test func orderDates() {
        #expect(ReceiptFields("05/17/26 Gmail - Order\nOrder Date:\nA9876\nMar 4, 2026\nArrival Date: 03/07/26").date == "2026-03-04")
        #expect(ReceiptFields("Sent: 1/25/25\nOrder Placed\nMembership Number\n123456\nJan 20, 2025").date == "2025-01-20")
        #expect(ReceiptFields("Order date:\nPrinted on April 1, 2025").date == nil)
        #expect(ReceiptFields("Order date:\nShipped on April 1, 2025").date == nil)
        let incomplete = "Order placed: May 12, 202\nShipped on May 13, 2025\nCredit Card transactions Visa: May 13, 2025"
        #expect(ReceiptFields(incomplete).date == nil)
        #expect(ReceiptFields("06/24/24\n04/03/23 17:15:23\nReturn by 05/03/23").date == "2023-04-03")
    }

    @Test func orderSenders() {
        #expect(ReceiptFields("amazon.com\nOrder placed: May 1, 2025\nSold by: North Shop").store == "Amazon")
        #expect(ReceiptFields("Corner Store\nAmazon\nGift Card $25.00").store == "Corner Store")
        #expect(ReceiptFields("Customer Name\nSubject: Fwd: Your Costco.com Order").store == "Costco")
        #expect(ReceiptFields("Gmail\nFrom: Orders <orders@news.lowes.com>").store == "Lowe's")
        #expect(ReceiptFields("Tools Plus\nSKU\nAmazon\nTarget Gift Card\nCostco Visa 5.00").store == "Tools Plus")
        #expect(ReceiptFields("Merchant: Corner Store\nTarget.com/Circle").store == "Corner Store")
        #expect(ReceiptFields("Corner Store\nMilk 4.50\nCostco Visa").store == "Corner Store")
    }
}
