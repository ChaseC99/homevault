import Foundation
import PDFKit
import Vision

struct ReceiptFields {
    var store: String?
    var date: String?
    var total: Int?
    var reference: String?

    init(_ text: String) {
        let lines = text.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
        let preferred = lines.filter {
            $0.matches(#"(?i)\b(date|purchased|transaction)\b"#)
                && !$0.matches(#"(?i)\b(due|return|delivery|expiration|ship|print)\b"#)
        }
        date = (preferred + lines).lazy.compactMap(Self.purchaseDate).first
        store = Self.merchant(in: lines)
        for line in lines.prefix(20) {
            if let code = line.groups(
                #"(?i)^(?:receipt|invoice|order)\s*(?:number|no\.?|id)?\s*[:#]?\s*([a-z0-9-]{3,32})\s*$"#
            ).first?.last, code.matches("[0-9]"), Self.purchaseDate(code) == nil {
                reference = code
                break
            }
        }
        for (index, line) in lines.enumerated()
        where line.matches(#"(?i)\b(total|amount paid|amount due)\b"#)
            && !line.matches(#"(?i)sub[\s-]*total|tax|savings|discount|items|quantity|change|refund"#)
        {
            // Vision sometimes reads the right-aligned amount as its own observation.
            var value = line
            if index + 1 < lines.count, !line.matches(#"\d"#),
                lines[index + 1].matches(#"(?i)^(?:USD\s*)?\$?\s*\d[\d,]*\.\d{2}$"#) {
                value = lines[index + 1]
            }
            if total != nil && line.matches(#"(?i)\bamount due\b"#) { continue }
            if let amount = value.groups(#"\b\d[\d,]*\.\d{2}\b"#).last?.first {
                total = try? ItemDraft.cents(amount.replacingOccurrences(of: ",", with: ""))
            }
        }
    }

    func title(customName: String?, pdf: Bool) -> String {
        if let name = customName?.trimmed, !name.isEmpty { return name }
        if let store { return store }
        if let reference { return String(localized: "Receipt #\(reference)") }
        return pdf ? String(localized: "PDF receipt") : String(localized: "Photo receipt")
    }

    private static func merchant(in lines: [String]) -> String? {
        // A labeled seller beats a plausible logo, payment processor or heading above it.
        let label = #"(?i)^(?:(?:merchant|store|seller|vendor|business|company)(?: name)?\s*[:\-]|sold by\b\s*:?|(?:your )?receipt from\b|welcome to\b|thank you for shopping at\b)\s*"#
        for (index, line) in lines.prefix(24).enumerated() where line.matches(label) {
            let name = line.replacingOccurrences(of: label, with: "", options: .regularExpression)
            if let merchant = cleanMerchant(name.isEmpty && index + 1 < lines.count ? lines[index + 1] : name) {
                return merchant
            }
        }
        // If the logo wasn't read, stop before product names and customer details.
        for line in lines.prefix(10) {
            if line.matches(#"(?i)^(?:bill(?:ed)? to|ship(?:ped)? to|qty|description|sku|item|sub[\s-]*total|total)\b|\d[.,]\d{2}\b"#) {
                break
            }
            if let name = cleanMerchant(line) { return name }
        }
        return nil
    }

    private static func cleanMerchant(_ line: String) -> String? {
        var name = line.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let heading = #"""
            (?ix)^
            (?:(?:your|sales?|gift|tax|payment|purchase|digital|original|duplicate|email|online|order|credit\s card|customer|retail)\s)?
            (?:receipt|invoice|copy|date|time|tel|phone|fax|contact|www|https?|thank|welcome|customer|cashier|
            register|transaction|order|purchase|payment|subtotal|total|tax|amount|visa|mastercard|amex|debit|
            credit|cash|card|approved|auth|change|return|refund|balance|page|shipping|billing|address|price|
            quantity|member|loyalty|rewards|clerk|associate|terminal|store|merchant|seller|vendor)\b
            """#
        guard !name.matches(heading) else { return nil }
        name = name.replacingOccurrences(
            of: #"(?i)\s+(?:[-–—|]\s*)?(?:(?:store|location|branch)\s*(?:no\.?|number)?\s*\d+|#\s*\d+|(?:sales |tax )?(?:receipt|invoice)(?:\s*#?\s*\d+)?)$"#,
            with: "", options: .regularExpression)
        guard (2...70).contains(name.count), name.filter(\.isLetter).count >= 2,
            !name.matches(#"(?i)^\d+\s|[@$:=/]|\b\d{4,}\b|\d[.,]\d{2}\b|\d{3}[-. )]+\d{3}|\.(?:com|net|org)\b|,\s*[a-z]{2}$"#),
            purchaseDate(name) == nil
        else { return nil }
        // Recover an all-caps logo surrounded by small, stray OCR fragments.
        let caps = name.groups(#"\b[A-Z][A-Z0-9'’.-]+(?:\s+(?:&\s+)?[A-Z][A-Z0-9'’.-]+)*"#)
        if caps.count == 1, name.matches("[a-z]"), !name.matches("[A-Z][a-z]{2}") {
            name = caps[0][0]
        }
        return name
    }

    static func purchaseDate(_ line: String) -> String? {
        func valid(_ year: Int, _ month: Int, _ day: Int) -> String? {
            let y = year < 100 ? 2000 + year : year
            let components = DateComponents(
                calendar: Calendar(identifier: .gregorian), year: y, month: month, day: day)
            guard (1900...2100).contains(y), components.isValidDate else { return nil }
            return String(format: "%04d-%02d-%02d", y, month, day)
        }
        let clean = line.replacingOccurrences(of: "O", with: "0").replacingOccurrences(of: "I", with: "1")
            .replacingOccurrences(of: "l", with: "1")
        for m in clean.groups(#"\b(\d{4}|\d{1,2})\s*[-/.]\s*(\d{1,2})\s*[-/.]\s*(\d{4}|\d{2})\b"#) {
            guard let a = Int(m[1]), let b = Int(m[2]), let c = Int(m[3]) else { continue }
            if let result = m[1].count == 4 ? valid(a, b, c) : valid(c, a, b) { return result }
        }
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        for m in line.lowercased().groups(
            #"\b([a-z]{3,9}|\d{1,2})\.?[\s/-]+([a-z]{3,9}|\d{1,2})(?:st|nd|rd|th)?\.?[,\s/-]+(\d{4}|\d{2})\b"#)
        {
            let name = Int(m[1]) == nil ? m[1] : m[2]
            if let month = months.firstIndex(of: String(name.prefix(3))), let day = Int(m[1]) ?? Int(m[2]),
                let year = Int(m[3])
            {
                return valid(year, month + 1, day)
            }
        }
        return nil
    }

    static func serial(_ text: String) -> String? {
        if let code = text.groups(
            #"(?i)\b(?:serial(?:\s*(?:number|no\.?))?|s\s*/\s*n|sn)\s*[:#-]?\s*([A-Z0-9][A-Z0-9._/-]{2,})"#
        ).first?.last, code.matches("[0-9]") {
            return code
        }
        guard !text.matches(#"(?i)\b(?:model|m/n|sku|part|brand|manufacturer)\b"#) else { return nil }
        let candidates = text.components(separatedBy: .whitespacesAndNewlines)
            .filter { $0.matches("(?i)^[A-Z0-9][A-Z0-9_-]{4,}$") && $0.matches("[0-9]") }
        return candidates.count == 1 ? candidates.first : nil
    }
}

extension String {
    fileprivate func matches(_ pattern: String) -> Bool { range(of: pattern, options: .regularExpression) != nil }
    fileprivate func groups(_ pattern: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: self, range: NSRange(startIndex..., in: self)).map { match in
            (0..<match.numberOfRanges).map { (self as NSString).substring(with: match.range(at: $0)) }
        }
    }
}

enum Recognition {
    static func read(_ data: Data, pdf: Bool) async throws -> String {
        let task = Task.detached(priority: .userInitiated) {
            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            if !pdf {
                let observations = try await request.perform(on: data)
                return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            }
            guard let document = PDFDocument(data: data), !document.isLocked else {
                throw InventoryError("Unable to read this PDF. Replace the attachment or retry.")
            }
            var pages: [String] = []
            for index in 0..<document.pageCount {
                try Task.checkCancellation()
                guard let page = document.page(at: index) else {
                    throw InventoryError("Missing receipt page \(index + 1).")
                }
                if let text = page.string?.trimmed, !text.isEmpty {
                    pages.append(text)
                    continue
                }
                let image = page.thumbnail(of: CGSize(width: 1600, height: 2100), for: .mediaBox)
                guard let cgImage = image.cgImage else { continue }
                let observations = try await request.perform(on: cgImage)
                pages.append(observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n"))
            }
            return pages.joined(separator: "\n").trimmed
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}

/// Only offer labeled product details. A model code alone isn't a serial number.
struct ProductFieldsScan {
    let serial: String?
    let model: String?
    let brand: String?

    init(_ text: String) {
        let fields = text.groups(
            #"(?i)\b(brand|manufacturer|make|model(?:\s+(?:name|number|no\.?))?|m\/n|serial(?:\s+(?:number|no\.?))?|s\s*/\s*n|sn|sku|part\s*(?:no\.?|number))\s*[:#-]?\s*(.+?)(?=[\r\n]|\s+(?:brand|manufacturer|make|model|m/n|serial|s\s*/\s*n|sn|sku|part|made in)\b|$)"#
        )
        func value(_ labels: String) -> String? {
            guard let match = fields.first(where: { $0[1].matches(labels) }) else { return nil }
            let value = match[2].trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ",;|")))
            guard (2...80).contains(value.count), value.matches("[a-zA-Z0-9]") else { return nil }
            return value
        }
        model = value(#"(?i)^(model|m/n)"#)
        brand = value(#"(?i)^(brand|manufacturer|make)"#)
        serial = ReceiptFields.serial(text)
    }
}
