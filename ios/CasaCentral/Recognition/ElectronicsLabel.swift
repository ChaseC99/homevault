import Foundation

/// Some cameras and consoles print only the ID on a small separate sticker.
/// Require the product family and an unambiguous format before suggesting it.
struct ElectronicsLabel {
    let model: String?
    let serial: String?

    init(_ rows: [String], brand: String?, model printed: String?) {
        let text = rows.joined(separator: "\n")
        // A part number or asset tag may have exactly the same shape as a
        // serial. Exclude the entire labeled row before checking loose codes.
        let parts = rows.filter {
            !$0.matches(#"(?i)\b(?:sku|upc|imei|part\s+(?:no|number)|p/n|asset\s+tag|express\s+service\s+code)\b"#)
        }.flatMap { $0.components(separatedBy: "\t") }
        func unique(_ pattern: String) -> String? {
            let values = Set(parts.compactMap { $0.match(pattern) })
            return values.count == 1 ? values.first : nil
        }

        var product: String?
        var id: String?
        switch brand {
        case "Canon":
            product = unique(#"\b(DS\d{6}|PC\d{4})\b"#)
            if product != nil || text.matches(#"(?i)\b(IXUS|EOS|PowerShot|DIGITAL CAMERA)\b"#) {
                id = unique(#"(?i)^(?:NO\.?\s*)?(\d{6,12})$"#)
            }
        case "Nikon":
            product = unique(#"\b(D\d{3,4}[A-Z]?)\b"#)
            if product != nil { id = unique(#"^(\d{7,8})$"#) }
        case "Fujifilm":
            product = unique(#"(?i)\b(FinePix +[A-Z]\d{3,4})\b"#)
            if product != nil { id = unique(#"(?i)\bNo\.?\s*(\d[A-Z0-9]{7})\b"#) }
        case "Olympus" where text.localizedCaseInsensitiveContains("digital camera"):
            id = unique(#"^([A-Z]{3,4}\d{5,6})$"#)
        case "Panasonic":
            product = unique(#"\b((?:DMC|DC|HC|CT)[-:][A-Z0-9]{3,12})\b"#)?
                .replacingOccurrences(of: ":", with: "-")
            if product?.hasPrefix("DMC-") == true {
                id = unique(#"^([A-Z]{2}-[A-Z]{2}\d{5,8})$"#)
            } else if printed?.hasPrefix("CT-") == true {
                id = unique(#"^([A-Z]{2}\d{8})(?: [A-Z])?$"#)
            }
        case "Sony" where text.localizedCaseInsensitiveContains("PlayStation"):
            product = unique(#"\b(SCPH-\d{4,5})\b"#)
            if product != nil { id = unique(#"^([A-Z]{1,2}\d{7})(?:\s+C[€E].*)?$"#) }
        case "Nintendo" where text.localizedCaseInsensitiveContains("game boy")
            || text.localizedCaseInsensitiveContains("battery")
            || printed?.matches(#"^(?:DMG|MGB|CGB|AGB|AGS|OXY)-\d{2,3}$"#) == true:
            product = unique(#"\b([A-Z]{3}-\d{3})\b"#)
            id = unique(#"(?:^|\s)([A-Z]{1,3}\d{8,9})$"#)
        case "Sega" where printed != nil:
            id = unique(#"^(\d{9})$"#)
        case "LG":
            // TV product headings can omit the regional suffix shown on the plate.
            product = unique(#"^(OLED\d{2}[A-Z0-9]{2,8}-[A-Z0-9]+)$"#)
                ?? unique(#"^(OLED\d{2}[A-Z0-9]{2,8})$"#)
        case "Toshiba":
            product = unique(#"(?i)^(?:Toshiba\s+)?((?:TECRA|PORTEGE|Satellite)\s+[A-Z0-9-]*\d[A-Z0-9-]*)\b"#)
        case "Lenovo":
            product = unique(#"(?i)^TYPE\s+([A-Z0-9]{4}-[A-Z0-9]{3})\s+S/N\b"#)
        case "HP":
            product = unique(#"(?i)\bHP\s+((?:ProBook|EliteBook)\s+\d{3,4}[A-Z]?(?:\s+G\d{1,2})?)\b"#)
        case "Dell":
            product = unique(#"(?i)^Dell\s+(?:System Name:\s*)?((?:Latitude|Precision|Inspiron|XPS)\s+[\d-]+)\b"#)
        default:
            break
        }
        if id == nil, printed != nil, text.localizedCaseInsensitiveContains("check number"),
            text.localizedCaseInsensitiveContains("warranty") {
            id = unique(#"^(?=.*[A-Z])(?=.*\d)([A-Z0-9]{14,18})$"#)
        }
        model = product
        serial = id
    }
}
