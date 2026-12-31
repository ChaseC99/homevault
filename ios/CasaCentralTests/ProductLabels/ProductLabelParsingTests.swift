import Foundation
import Testing

@testable import CasaCentral

struct ProductLabelParsingTests {
    @Test func keepLabelAndValueOnTheSameRow() {
        func part(_ text: String, x: CGFloat, y: CGFloat) -> TextLayout.Fragment {
            .init(text: text, box: CGRect(x: x, y: y, width: 0.24, height: 0.04), rise: 0.01)
        }
        let rows = TextLayout.rows([
            part("M/N", x: 0, y: 0.8), part("SER.", x: 0, y: 0.7),
            part("P-600", x: 0.5, y: 0.82), part("01472", x: 0.5, y: 0.72),
        ], productLabel: true)
        let scan = ProductFieldsScan(rows.joined(separator: "\n"))
        #expect(scan.model == "P-600")
        #expect(scan.serial == "01472")
    }

    @Test func parallelHeadings() {
        let scan = ProductFieldsScan("MODEL NO.\tSERIAL NO.\nRE-400\tA01572")
        #expect(scan.model == "RE-400")
        #expect(scan.serial == "A01572")
        #expect(scan.brand == nil)
    }

    @Test func applianceColumnsPreserveGroupedIdentifiers() {
        let oven = ProductFieldsScan("""
            GENERAL ELECTRIC CO.
            MODEL NO.\tSERIAL NO.\tMANUFACTURED
            HVM1540SN2SS\tDT 900097B\tFEBRUARY - 2010
            """)
        #expect(oven.brand == "GE")
        #expect(oven.model == "HVM1540SN2SS")
        #expect(oven.serial == "DT900097B")

        let range = ProductFieldsScan("""
            LISTED\tge.com or 800 - GE -CARES
            MENTION THIS MODEL NO. SERIAL NO.\tHOUSEHOLD ELECTRIC RANGE
            MODEL NO.\tJ BS55S M3SS\tKW\t7.9
            SERIAL NO.\tGT2 48974Q\t120/240V
            """)
        #expect(range.brand == "GE")
        #expect(range.model == "JBS55SM3SS")
        #expect(range.serial == "GT248974Q")
    }

    @Test func punctuationAndPrefixes() {
        let scan = ProductFieldsScan("Whirlpool®\nMOD. NO. Q5 - 6R\t120 V AC\nSER: ZX 07156A3\t60 Hz")
        #expect(scan.brand == "Whirlpool")
        #expect(scan.model == "Q5-6R")
        #expect(scan.serial == "ZX07156A3")
        let split = ProductFieldsScan("MDL:\n100.6345\nS/N:\n009B-875.2")
        #expect(split.model == "100.6345")
        #expect(split.serial == "009B-875.2")
    }

    @Test func modelNameAndExplicitBrand() {
        let scan = ProductFieldsScan("Brand: Sunset Labs\nModel Name: Dawn Pro 2\nP/N: 081224")
        #expect(scan.brand == "Sunset Labs")
        #expect(scan.model == "Dawn Pro 2")
        #expect(scan.serial == nil)
    }

    @Test func separatedSerialFragments() {
        #expect(ProductFieldsScan("Serial No. XBR 01 0248").serial == "XBR010248")
        #expect(ProductFieldsScan("SERIALNUMBER 02.10-123456 March").serial == "02.10-123456")
        #expect(ProductFieldsScan("SERIAL NUMBER\nAB. CD-007821").serial == "AB.CD-007821")
        #expect(ProductFieldsScan("SERIAL NO.\n1-PH").serial == nil)
        #expect(ProductFieldsScan("Model: BX-35\n12AA000341881\n0 88888 55555 2").serial == "12AA000341881")
    }

    @Test func groupedDigitsAndStaggeredCaptions() {
        let scan = ProductFieldsScan("Model Number\nTC-123\tQR987654\nSerial Number")
        #expect(scan.model == "TC-123")
        #expect(scan.serial == "QR987654")
        #expect(ProductFieldsScan("TC-123\tQR987654\nSerial Number").serial == nil)
        #expect(ProductFieldsScan("SERIAL NO. 1234 A0002 6789\tINDOOR USE").serial == "1234A00026789")
    }

    @Test func independentValues() {
        let scan = ProductFieldsScan("LG\nMDL: WX-209\nSN: 0004501\nS/N: 0091254")
        #expect(scan.brand == "LG")
        #expect(scan.model == "WX-209")
        #expect(scan.serial == nil)
        let tools = ProductFieldsScan("DEWALT\nDCF200\nTYPE 1\n000253\nN338312")
        #expect(tools.brand == "DeWalt")
        #expect(tools.model == "DCF200")
        #expect(tools.serial == "000253")
    }

    @Test(arguments: [
        "", "SKU 50452\nPART NO. A99922", "Date code: 202041\nIntertek\n8712345",
        "MODEL:\t120 V 60 Hz\nSERIAL NO.\nP/N: 9998887", "MFG 01/2025\n1/3 HP",
        "IMEI: 123456789012345", "120VAC", "LOT-12345", "AB-1234\nA00381", "SN: 2024-07-09",
    ])
    func unrelatedNumbers(_ text: String) {
        let scan = ProductFieldsScan(text)
        #expect(scan.serial == nil)
        #expect(scan.model == nil)
        #expect(scan.brand == nil)
    }
}
