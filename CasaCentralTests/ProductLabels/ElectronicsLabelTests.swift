import Testing

@testable import CasaCentral

struct ElectronicsLabelTests {
    @Test func notebookIDs() {
        let laptop = ProductFieldsScan("Dell System Name: Latitude 5400\nAsset Tag: IT-67890\nService Tag: 0A34CZ8\nExpress Service Code: 999999")
        #expect(laptop.brand == "Dell")
        #expect(laptop.model == "Latitude 5400")
        #expect(laptop.serial == "0A34CZ8")
        let thinkPad = ProductFieldsScan("ThinkPad\nTYPE 42AB-37G S/N 08-GH501 09/12")
        #expect(thinkPad.brand == "Lenovo")
        #expect(thinkPad.model == "42AB-37G")
        #expect(thinkPad.serial == "08-GH501")
        #expect(ProductFieldsScan("HP EliteBook 845 G7\nS/N XXXXXXX").serial == nil)
    }

    @Test func labelsInTwoLanguages() {
        let tv = ProductFieldsScan("Samsung\nModel / Modèle No.: TX-R100\nSerial No./No. de Série: 12345A\nManufactured: June 2006")
        #expect(tv.model == "TX-R100")
        #expect(tv.serial == "12345A")
        let columns = ProductFieldsScan("Model No. Serial No.\n27B85\tJULY 2007\n0011A2345 E")
        #expect(columns.model == "27B85")
        #expect(columns.serial == "0011A2345")
        #expect(ProductFieldsScan("Sega\nMODEL NO. 1201-05").model == "1201-05")
    }

    @Test func spacedAndUnlabeledConsoleIDs() {
        let console = ProductFieldsScan("SONY\nPlayStation 2\nMODEL NO. SCPH-12345\nSERIAL AB 0 0 7 0 8 56")
        #expect(console.model == "SCPH-12345")
        #expect(console.serial == "AB0070856")
        let handheld = ProductFieldsScan("Nintendo GAME BOY\nMODEL NO. CGB-001 AC01234567")
        #expect(handheld.model == "CGB-001")
        #expect(handheld.serial == "AC01234567")
        #expect(ProductFieldsScan("Serial number: A3\t0123456").serial == "A30123456")
    }

    @Test func certificationAndBarcodeNumbersAreNotSerials() {
        let tv = ProductFieldsScan("MODEL / SERIAL NO.\n25C97\tAPRIL 2008\nE12345 CAT. M300\nAB012345678 A")
        #expect(tv.model == "25C97")
        #expect(tv.serial == "AB012345678")
        let console = ProductFieldsScan("SERIAL\tZ B 12 34 0 2 1\n20-8888888-1234021")
        #expect(console.serial == "ZB1234021")
        #expect(ProductFieldsScan("MODEL NO.\nAC 120V 60Hz").model == nil)
    }

    @Test func powerRatingsAndIdentifiers() {
        #expect(ProductFieldsScan("Serial No. AC01234567").serial == "AC01234567")
        #expect(ProductFieldsScan("FUJIFILM\nModel: DC1234").model == "DC1234")
        #expect(ProductFieldsScan("FUJIFILM\nS/N 00980123").brand == "Fujifilm")
        #expect(ProductFieldsScan("MODEL\nDC8.5V").model == nil)
        #expect(ProductFieldsScan("S/N\nAC100-240V").serial == nil)
    }

    @Test func cameraPlate() {
        let camera = ProductFieldsScan("Canon DS123456\nDC 8.1V\nNo. 0012345600")
        #expect(camera.model == "DS123456")
        #expect(camera.serial == "0012345600")
        #expect(ProductFieldsScan("Nikon D200\n0012456\n0022589").serial == nil)
        #expect(ProductFieldsScan("Canon DS123456\n0012345600\nS/N: 3456789").serial == "3456789")
    }

    @Test(arguments: [
        "Asset Tag: A783193\nExpress Service Code: 98765432",
        "Dell Latitude 5280\nService Tag: XXXXXXX\nAsset tag: DE64009",
        "Model: CFI-9200\nJAN 2022\nPart: 0928320", "Canon\n0012345678",
        "Canon DS123456\nSKU\t12345678", "Sega\nMODEL NO. 1200-02\nUPC\t007154826",
        "Nintendo Game Boy\nModel No. CGB-001\nPart Number: AB12345678",
    ])
    func avoidsOtherIdentifiers(_ text: String) {
        #expect(ProductFieldsScan(text).serial == nil)
    }
}
