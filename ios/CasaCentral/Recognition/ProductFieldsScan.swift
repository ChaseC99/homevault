import Foundation

/// Product nameplates often put a label and its value in separate Vision boxes.
/// Keep the row boundaries so we can stop at the next label or specification.
struct ProductFieldsScan {
    let serial: String?
    let model: String?
    let brand: String?

    private enum Field: Int {
        case serial = 1, model, brand, other
    }

    private static let heading = try? NSRegularExpression(pattern: #"""
        (?ix)
        (?:(?<![\p{L}\d])|(?=mod\.\s*no\.))
        (?:
          (serial(?:\s*\(série\)|number|no\b)?|ser|s\s*/\s*n|sn|service\s+tag(?:\s*\(ST\s+or\s+S/N\))?)
        | (model(?:[eè]|number|no\b|\s*\(modèle\)|\s*/\s*mod[eè]le)?|mod|mdl|m\s*/\s*n)
        | (brand|manufacturer|make)
        | (part|p\s*/\s*n|sku|upc|imei|item|mfg|date|type|made\sin|rev|volts?|voltage|amps|hz|spec)
        )
        (?![\p{L}\d])\.?
        (?:\s*(?:number\b|no\b\.?|name\b(?:\s*\([^\)]{1,14}\))?))?
        (?:\s*/\s*no\.?\s*(?:de\s+)?(?:s[eé]rie|mod[eè]le))?
        [\s:\x23=.-]*
        """#)

    init(_ text: String) {
        let rows = text.replacingOccurrences(of: "[‐‑–—]", with: "-", options: .regularExpression)
            .split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let cells = rows.map(Self.split)
        var found: [Field: Set<String>] = [:]
        var adjacent: [Field: Set<String>] = [:]
        for (index, row) in cells.enumerated() {
            for (field, value) in row where field != .other {
                if let direct = Self.value(value, for: field) {
                    found[field, default: []].insert(direct)
                } else if !value.matches(#"(?i)^\s*(?:[A-Z]-[A-Z]{2,}|code\b|[a-z0-9-]*x{4,})"#),
                    let nearby = Self.neighbor(for: field, at: index, rows: rows, cells: cells) {
                    adjacent[field, default: []].insert(nearby)
                }
            }
        }

        // Explicit values outrank nearby text. A second caption under a
        // barcode should not displace a serial paired with its own label.
        found.merge(adjacent) { direct, _ in direct }
        let logo = Self.logo(in: rows)
        if let company = found[.brand]?.only, let logo,
            company.lowercased().hasPrefix(logo.lowercased() + " ") {
            brand = logo
        } else {
            brand = found[.brand] == nil ? logo : found[.brand]?.only
        }
        var plate = Self.toolPlate(brand: brand, rows: rows)
        let electronics = ElectronicsLabel(rows, brand: brand, model: found[.model]?.only)
        if let code = electronics.model { plate[.model] = [code] }
        model = (found[.model] ?? plate[.model])?.only
        if let code = electronics.serial { plate[.serial] = [code] }
        // Some plates print the individual ID between a labeled model and a grouped UPC.
        if found[.serial] == nil, let model, rows.count >= 3 {
            for i in 1..<(rows.count - 1) where rows[i - 1].contains(model) {
                if rows[i].matches(#"^(?=.*[A-Z])(?=.*\d)[A-Z0-9]{12,24}$"#),
                    rows[i + 1].matches(#"^\d\s+\d{5}\s+\d{5}\s+\d$"#)
                {
                    found[.serial, default: []].insert(rows[i])
                }
            }
        }
        let candidates = found[.serial] ?? plate[.serial]
        serial = candidates == nil ? Self.standaloneID(rows) : candidates?.only
    }

    private static func standaloneID(_ rows: [String]) -> String? {
        let codes = rows.filter { !$0.matches(#"(?i)^made in [a-z ]+$"#) }
        guard codes.count == 1, let token = codes.first,
            token.matches(#"^(?=.*[A-Za-z])(?=.*\d)[a-zA-Z0-9_-]{5,40}$"#),
            !token.matches(#"(?i)^(?:sku|model|part|upc|imei|date|lot)"#)
        else { return nil }
        return value(token, for: .serial)
    }

    private static func toolPlate(brand: String?, rows: [String]) -> [Field: Set<String>] {
        let parts = rows.flatMap { $0.components(separatedBy: "\t") }
        var found: [Field: Set<String>] = [:]
        // Some tool and engine plates use a consistent layout instead of field names.
        if brand == "DeWalt", let tool = parts.first(where: { $0.matches(#"^D(?:W|C[A-Z])\d{3,4}[A-Z]*$"#) }) {
            found[.model] = [tool]
            let numbers = parts.filter { $0.matches(#"^\d{6}$"#) }
            found[.serial] = Set(numbers)
        }
        if brand == "Kawasaki" {
            for part in parts {
                if let code = part.match(#"^CODE\s+([A-Z0-9]+(?:\s*-\s*[A-Z0-9]+)+)$"#) {
                    found[.model, default: []].insert(code.replacingOccurrences(of: " ", with: ""))
                }
                if let code = part.match(#"^E/NO\s*([A-Z0-9]{6,})$"#) {
                    found[.serial, default: []].insert(code)
                }
            }
        }
        if brand == "Echo" {
            for row in rows {
                if let code = row.match(#"^([A-Z]{2,4} *- *\d{3,4}[A-Z]*)$"#) {
                    found[.model, default: []].insert(code.replacingOccurrences(of: " ", with: ""))
                }
                if row.matches(#"^[A-Z]\d{11}$"#) { found[.serial, default: []].insert(row) }
            }
        }
        if brand == "Toro" {
            for row in rows {
                let pair = row.components(separatedBy: CharacterSet(charactersIn: " \t-")).filter { !$0.isEmpty }
                if pair.count == 2, pair[0].matches(#"^\d{5}$"#), pair[1].matches(#"^\d{9}$"#) {
                    found[.model, default: []].insert(pair[0])
                    found[.serial, default: []].insert(pair[1])
                }
            }
        }
        return found
    }

    private typealias Cell = (Field, String)
    private static func split(_ line: String) -> [Cell] {
        let source = line as NSString
        guard let heading else { return [] }
        let matches = heading.matches(in: line, range: NSRange(location: 0, length: source.length))
        return matches.enumerated().compactMap { i, match in
            guard let group = (1..<match.numberOfRanges).first(where: { match.range(at: $0).location != NSNotFound }),
                let field = Field(rawValue: group) else { return nil }
            let start = NSMaxRange(match.range)
            let end = i + 1 < matches.count ? matches[i + 1].range.location : source.length
            return (field, source.substring(with: NSRange(location: start, length: end - start)))
        }
    }

    private static func value(_ raw: String, for field: Field) -> String? {
        let value = raw.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ",;|")))
        guard !value.isEmpty else { return nil }
        if field == .brand {
            let name = value.components(separatedBy: "\t")[0]
            guard (2...60).contains(name.count), name.contains(where: \.isLetter) else { return nil }
            return name
        }
        guard !value.matches(#"(?i)^(?:n/?a|unknown|none|not available)\b"#),
            !value.matches(#"(?i)^[a-z0-9-]*x{4,}[a-z0-9-]*\b"#),
            !value.matches(#"(?i)^(?:AC|DC)\s*\d{1,4}(?:\.\d+)?(?:\s*[-~]\s*\d{1,4})?\s*V(?:\b|[~\d])|^E\d{4,7}\s+CAT\b"#),
            !value.matches(#"(?i)^\d{1,4}(?:[./]\d+)?[ -]*(?:v|volts?|hz|w|a|amps?|vac|vdc|ph|phase|psi|btu)\b"#)
        else { return nil }
        let clean = value.replacingOccurrences(of: #" *- *"#, with: "-", options: .regularExpression)
            .replacingOccurrences(of: #"(?<=[A-Za-z])\. +(?=[A-Za-z]{1,4}-\d)"#, with: ".", options: .regularExpression)
        // Some appliance plates space out the model and serial within one box.
        // Stop at the tab before the adjacent electrical ratings.
        if field == .model,
            let grouped = clean.match(#"^([A-Z] +[A-Z]{1,4}\d{2,4}[A-Z]? +[A-Z]\d[A-Z]{1,3})(?=$|\t)"#) {
            return grouped.replacingOccurrences(of: " ", with: "")
        }
        if field == .serial, let grouped = clean.match(#"^([A-Z]{2}\d +\d{5}[A-Z0-9])(?=$|\t)"#) {
            return grouped.replacingOccurrences(of: " ", with: "")
        }
        if field == .serial, let grouped = clean.match(#"^([A-Z0-9]{5} +\d{5})(?=$|\t)"#),
            grouped.contains(where: \.isLetter), grouped.first?.isNumber == true {
            return grouped.replacingOccurrences(of: " ", with: "")
        }
        // Keep gaps inside a widely spaced serial, without joining the next column.
        if field == .serial, let spaced = clean.match(#"^([A-Z](?: *[A-Z]){0,2} +(?:\d{1,2} +){2,}\d{1,2})(?=$|\t)"#) {
            let code = spaced.replacingOccurrences(of: " ", with: "")
            if (7...24).contains(code.count) { return code }
        }
        if field == .serial, let split = clean.match(#"^([A-Z]\d\t\d{6,10})$"#) {
            return split.replacingOccurrences(of: "\t", with: "")
        }
        // Some serials are printed in groups. Require digits in each group and
        // keep tab-separated specification columns outside the identifier.
        if field == .serial,
            let grouped = clean.match(#"^(\d{3,5} +[A-Z]\d{3,5} +\d{3,5})(?=$|\t)"#)
        {
            return grouped.replacingOccurrences(of: " ", with: "")
        }
        // A short alphabetic prefix is sometimes printed apart from the serial digits.
        if field == .serial, let spaced = clean.match(#"^([A-Z]{1,4} +(?:\d{1,4} +)?\d[A-Z0-9]{3,})\b"#) {
            let compact = spaced.replacingOccurrences(of: " ", with: "")
            if compact.count >= 7 { return compact }
        }
        guard let code = clean.match(#"^([a-zA-Z0-9]+(?:[._/-][a-zA-Z0-9]+)*)(?=$|[\s,;|])"#),
            (2...48).contains(code.count) else { return nil }
        if field == .model, !code.contains(where: \.isNumber) {
            if let name = clean.match(#"^([a-zA-Z][a-zA-Z0-9-]*(?: +[a-zA-Z0-9-]+){1,4})$"#),
                name.contains(where: \.isNumber) || name.contains(where: \.isLowercase) { return name }
            guard !code.contains("MODEL"), clean.matches(#"^[A-Z]{2,12}$"#),
                !["UL", "CSA", "CE", "NO", "NA", "N/A", "UNKNOWN", "NONE"].contains(code)
            else { return nil }
            return code
        }
        guard code.contains(where: \.isNumber), field == .model || code.count >= 3,
            !code.matches(#"^(?:\d{1,4}/\d{1,3}|\d{1,4}[/-]\d{1,2}[/-]\d{2,4})$"#),
            !code.matches(#"^(?:(?:19|20)\d{2}|\d{1,2})-\d{1,2}$"#)
        else { return nil }
        return code
    }

    private static func neighbor(for field: Field, at index: Int, rows: [String], cells: [[Cell]]) -> String? {
        let headings = cells[index].map(\.0).filter { $0 != .other }
        // Two adjacent headings with their values directly underneath.
        if headings.count == 2, Set(headings) == [.model, .serial], index + 1 < rows.count {
            // Match the actual columns, preserving spaces inside a code and ignoring
            // other columns such as the date of manufacture.
            let labels = rows[index].components(separatedBy: "\t")
            let values = rows[index + 1].components(separatedBy: "\t")
            if labels.count == values.count, labels.count >= 2,
                let column = labels.firstIndex(where: { split($0).first?.0 == field }),
                values[column].contains(where: \.isNumber) {
                return value(values[column], for: field)
            }
            let columns = rows[index + 1].split(whereSeparator: \.isWhitespace)
            if index + 2 < rows.count, columns.count == 3,
                rows[index + 1].matches(#"(?i)\b[A-Z]{3,9} +\d{4}\b"#),
                cells[index + 2].isEmpty {
                // A manufacture date may occupy the second column. The other
                // identifier then sits below it, sometimes after a UL listing.
                if headings.first == field { return value(String(columns[0]), for: field) }
                let next = rows[index + 2].matches(#"(?i)^E\d{4,7}\s+CAT\b"#) ? index + 3 : index + 2
                guard rows.indices.contains(next), cells[next].isEmpty,
                    rows[next].matches(#"^[A-Z0-9-]{5,}(?: [A-Z])?$"#) else { return nil }
                return value(rows[next], for: field)
            }
            guard columns.count == 2, columns.allSatisfy({ $0.contains(where: \.isNumber) }) else { return nil }
            return value(String(columns[headings.first == field ? 0 : 1]), for: field)
        }
        guard Set(headings).count == 1 else { return nil }
        // A barcode can push one caption above the codes and the other below.
        // Use both headings to resolve the pair. A single heading is ambiguous.
        if field == .model || field == .serial {
            let other: Field = field == .model ? .serial : .model
            let direction = field == .model ? 1 : -1
            let middle = index + direction
            let opposite = middle + direction
            if rows.indices.contains(opposite), cells[middle].isEmpty,
                cells[opposite].map(\.0) == [other],
                let caption = cells[opposite].first?.1,
                caption.isEmpty || caption.matches(#"^\([^0-9]*\)$"#)
            {
                let pair = rows[middle].components(separatedBy: "\t")
                if pair.count == 2, let model = value(pair[0], for: .model), let serial = value(pair[1], for: .serial) {
                    return field == .model ? model : serial
                }
            }
        }
        let columns = rows[index].components(separatedBy: "\t")
        if field == .serial, cells[index].count == 1, columns.count > 1,
            let last = columns.last, last.matches(#"^[A-Z]{1,4}\d{6,}$"#),
            split(columns[0]).first?.0 == .serial { return last }
        if field != .brand, columns.count == 2, split(columns[0]).isEmpty, let code = value(columns[0], for: field) {
            return code
        }
        if index > 0, field == .serial,
            rows[index - 1].matches(#"^[A-Z]{1,4} +\d[A-Z0-9]{5,}\b"#) {
            return value(rows[index - 1], for: field)
        }
        // Skip intervening logo text, but stop as soon as a new labeled field starts.
        for next in rows.indices.dropFirst(index + 1).prefix(2) {
            guard cells[next].isEmpty else { break }
            let parts = rows[next].components(separatedBy: "\t")
            if field == .brand { return value(parts[0], for: field) }
            let candidates = parts.compactMap { value($0, for: field) }.filter { $0.contains(where: \.isNumber) }
            if !candidates.isEmpty { return Set(candidates).only }
        }
        // A tall value can sit slightly above a small caption.
        if field != .brand, index > 0 {
            let previous = rows[index - 1]
            let parts = previous.components(separatedBy: "\t")
            let first = parts[0]
            guard !parts.dropFirst().contains(where: { value($0, for: field) != nil }) else { return nil }
            if cells[index - 1].isEmpty, !first.contains(where: \.isWhitespace),
                first.contains(where: \.isNumber) { return value(first, for: field) }
        }
        return nil
    }

    private static let brands = Dictionary(uniqueKeysWithValues: [
        "Acer", "Amana", "Apple", "ASUS", "Atari", "Bosch", "Brother", "Canon", "Carrier",
        "Daikin", "Dell", "DeWalt", "Dyson", "Echo", "Electrolux", "Epson", "Evcon", "Frigidaire",
        "Fujifilm", "Fujitsu", "GE", "Haier", "Hisense", "Honda", "Honeywell", "HP", "Husqvarna", "Hustler", "Kawasaki", "Kenmore",
        "KitchenAid", "Kohler", "Lenovo", "Lennox", "LG", "Makita", "Maytag", "Microsoft",
        "Midea", "Milwaukee", "Mitsubishi", "Navien", "Nikon", "Nintendo", "Olympus", "Panasonic",
        "Philips", "Rheem", "Rinnai", "Ryobi", "Samsung", "Seagate", "Sega",
        "Sharp", "Sony", "Stihl", "Toro", "Toshiba", "Trane", "Vizio",
        "Westinghouse", "Whirlpool", "York",
    ].map { ($0.lowercased(), $0) })

    private static func logo(in rows: [String]) -> String? {
        for row in rows {
            if row.matches(#"(?i)\b(?:general\s+electric|(?:www\.)?ge\.com)\b"#) { return "GE" }
            for part in row.components(separatedBy: "\t") {
                let words = part.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { $0.lowercased() }
                guard let first = words.first else { continue }
                if first == "wd", words.count == 1 { return "Western Digital" }
                if words.starts(with: ["american", "honda"]) { return "Honda" }
                if words.contains("toro"), words.contains(where: { $0.hasPrefix("co") }) { return "Toro" }
                if first == "yamabiko", rows.contains(where: { $0.uppercased().contains("ECHO") }) { return "Echo" }
                // Horsepower in a motor specification is not a logo.
                if words.contains("hp"), words.contains(where: { ["probook", "elitebook", "pavilion"].contains($0) }) { return "HP" }
                if first == "hp", row.contains(where: \.isNumber) { continue }
                if words.contains("ideapad") || words.contains("thinkpad") || words.contains("thinkbook") { return "Lenovo" }
                if words.contains("finepix") || words.starts(with: ["fuji", "photo", "film"]) { return "Fujifilm" }
                if words.contains("nintendo"), words.contains("patents") || part.contains("©") { return "Nintendo" }
                if ["glg", "olg"].contains(first), row.uppercased().contains("OLED") { return "LG" }
                if let name = brands[first] { return name }
                if words.starts(with: ["western", "digital"]) { return "Western Digital" }
                if words.starts(with: ["a", "o", "smith"]) { return "A. O. Smith" }
                // Vision sometimes reads a vertical logo border as an extra I.
                if words.count == 1, first.count >= 7, first.hasPrefix("i"),
                    let name = brands[String(first.dropFirst())] { return name }
            }
        }
        return nil
    }
}

private extension Set where Element == String {
    var only: String? { count == 1 ? first : nil }
}

extension String {
    func match(_ pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let result = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self))
        else { return nil }
        return (self as NSString).substring(with: result.range(at: 1))
    }
}
