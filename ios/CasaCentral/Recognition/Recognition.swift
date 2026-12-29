import CoreImage
import Foundation
import PDFKit
import Vision

struct ReceiptFields {
    var store: String?
    var date: String?
    var total: Int?

    init(_ text: String) {
        let lines = text.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
        store = Self.merchant(lines)
        date = Self.transactionDate(lines)
        total = Self.purchaseTotal(lines)
    }

    private static func merchant(_ lines: [String]) -> String? {
        if let retailer = retailerName(in: lines) { return retailer }
        for (index, line) in lines.prefix(12).enumerated() {
            // Once the receipt reaches the item table, a plausible name is often a product.
            if line.matches(#"(?i)^(bill(?:ed)? to|ship(?:ped)? to|qty|description|sku|item|sub[\s-]*total|total)\b"#) {
                break
            }
            var name = line.replacingOccurrences(
                of: #"(?i)^(?:(merchant|store|seller|vendor)(?: name)?\s*:|sold by\s*:|welcome to\b|(?:your )?receipt from\b)\s*"#, with: "", options: .regularExpression)
            if index + 1 < lines.count {
                let next = lines[index + 1]
                if (name.hasSuffix("&") && next.matches(#"^\p{L}[\p{L} '&.-]+$"#))
                    || next.matches(#"(?i)^(sdn\.? bhd|llc|inc|ltd)\.?$"#)
                {
                    name += " " + next
                }
            }
            name = name.replacingOccurrences(
                of: #"\s+\(?\d{5,}-[A-Z]\)?$"#, with: "", options: .regularExpression
            ).trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            name = name.replacingOccurrences(
                of: #"(?i)\s+(?:#\s*\d+|[-–—|]\s*(?:sales )?receipt)$"#, with: "", options: .regularExpression)
            guard name.filter(\.isLetter).count >= 2,
                !name.matches(
                    #"""
                    (?ix)^(?:(?:sales?|gift|tax|payment|purchase|digital|customer|retail)\s)?
                    (?:receipt|invoice|copy|date|time|tel|phone|www|https?|thanks?|welcome|customer|cashier|
                    register|transaction|order|sub[\s-]*total|total|tax|amount|visa|mastercard|back|help|from|
                    to|sent|subject|payment|merchant|seller|vendor|store|change|cash|card|delivery|shipping)\b
                    |\b(?:gmail|outlook)\b|^your\s+order\b|[@$:=]|\d[.,]\d{2}\b|\b\d{5}\b
                    """#
                ),
                !name.matches(#"(?i)^\d+(?:[., ]|$).*\b(st|street|rd|road|ave|avenue|dr|drive|blvd|lane|ln|way|ct|jalan)\b"#),
                Self.purchaseDate(name) == nil
            else { continue }
            // Remove stray lowercase OCR fragments without dropping a numeric brand prefix.
            if name.first?.isNumber == false, name.matches("[a-z]"), !name.matches("[A-Z][a-z]{2}") {
                let caps = name.groups(#"\b[A-Z][A-Z0-9'’.-]+(?:\s+(?:&\s+)?[A-Z][A-Z0-9'’.-]+)*"#)
                if caps.count == 1 { name = caps[0][0] }
            }
            return String(name.prefix(180))
        }
        return nil
    }

    /// Prefer merchant letterheads and order senders to the names above a forwarded email.
    /// Match a brand only in a receipt context, never on an arbitrary product or card line.
    private static func retailerName(in lines: [String]) -> String? {
        let header = lines.prefix(20)
        let retailers = [
            "amazon": "Amazon", "costco": "Costco", "homedepot": "The Home Depot",
            "lowes": "Lowe's", "target": "Target", "walmart": "Walmart",
        ]
        let hasHeading = header.first?.matches(#"(?i)\b(receipt|invoice|gmail|outlook)\b|@"#) == true
        for (index, line) in header.enumerated() {
            let text = line.lowercased()
            if text.matches(#"^(?:(?:merchant|store|seller|vendor)(?: name)?|sold by)\s*:"#) { return nil }
            if text.matches(#"^(?:qty|description|sku|item|sub[\s-]*total|total|payment)\b"#) { break }
            if text.matches(#"^(?:from:|subject:|your |thanks? |give us feedback|www\.)|<[^>]+@|^[a-z]+\.com\b"#),
                let domain = text.groups(#"\b([a-z]+)[. ]com\b"#).first?[1], let store = retailers[domain]
            {
                return store
            }
            // A standalone brand below another shop's header could be an item.
            guard index == 0 || (index < 3 && hasHeading) || text.contains("order confirmation") else { continue }
            let logo = text.trimmingCharacters(in: .alphanumerics.inverted)
            if let store = retailers[logo] { return store }
            if logo.matches(#"^(?:the )?home depot(?: order confirmation.*)?$"#) { return "The Home Depot" }
            if logo.matches(#"^lowe['’]s(?: home (?:improvement|centers).*)?$"#) { return "Lowe's" }
            if logo == "o target" || logo == "otarget" { return "Target" }
            if logo == "costco wholesale" { return "Costco" }
        }
        // A graphic logo may not yield any text. Require corroboration for branded cards.
        let top = header.prefix(6).joined(separator: " ")
        if top.matches(#"(?i)\bmore saving\W+more doing\b|\bhow doers get more done\b"#) { return "The Home Depot" }
        if top.matches(#"(?i)\bcos\w{1,2}co\W+_?wholesale\b"#),
            lines.contains(where: { $0.matches(#"(?i)^costco visa\b"#) }) { return "Costco" }
        if lines.suffix(25).contains(where: { $0.matches(#"(?i)^target\.com/|\byour target (run|circle)\b"#) }) {
            return "Target"
        }
        return nil
    }

    private static func transactionDate(_ lines: [String]) -> String? {
        // Keep month-first for ambiguous US dates. Malaysian receipts use day/month/year.
        let dayFirst = lines.contains { $0.matches(#"(?i)\b(?:malaysia|sdn\.?\s+bhd|MYR)\b|\bRM(?=\d|\b)"#) }
        // Shipping and card settlement can happen days after an order. Never substitute
        // those dates for an unreadable purchase date, even during the PDF lookahead.
        let unrelatedDate = #"""
            (?ix)\b(?:
            due\s+date|date\s+due|expir\w*|valid\s+until|return\s+(?:by|date)|shipped|ship\s+date|
            (?:delivery|arrival|print)\s+date|printed|gmail|outlook|card\s+transactions?|card\s+charged|charged\s+on
            )\b
            """#
        var labeled: String?
        var timestamp: String?
        var fallback: String?
        for (index, line) in lines.enumerated() {
            guard !line.matches(unrelatedDate) else { continue }
            let purchase = !line.matches(#"(?i)\bitems? purchased\b"#)
                && line.matches(#"(?i)\b((?:purchase|transaction|receipt|order|invoice|sale) date|date (?:placed|purchased)|order placed|purchased)\b"#)
            if purchase {
                // PDFKit sometimes returns the labels first, then the order ID and date.
                for entry in lines[index...].prefix(4) {
                    if entry.matches(unrelatedDate) || entry.matches(#"(?i)\b(arriv\w*|deliver\w*|ship\w*|due|return)\b"#) {
                        break
                    }
                    if let date = purchaseDate(entry, dayFirst: dayFirst) { return date }
                }
            }
            guard line.matches("[0-9]"), let date = purchaseDate(line, dayFirst: dayFirst) else { continue }
            if labeled == nil && line.matches(#"(?i)\bdate\b"#) { labeled = date }
            if timestamp == nil && line.matches(#"\b\d{1,2}:\d{2}\b"#) { timestamp = date }
            if fallback == nil { fallback = date }
        }
        return labeled ?? timestamp ?? fallback
    }

    private static func purchaseTotal(_ lines: [String]) -> Int? {
        var best: (rank: Int, cents: Int)?
        let standalone = #"(?i)^(?:USD|RM)?\s*\$?\s*[\d,]+\.\s*\d{2}$"#
        // A card approval can corroborate a damaged total, except on split payments.
        // Vision can read a printed U as LI in the amount label.
        let approvals = lines.indices.filter { lines[$0].matches(#"(?i)^approved\W+purchase$"#) }
        let singlePayment = approvals.count == 1
            && !lines.contains { $0.matches(#"(?i)\b(split (payment|tender)|cash back|partial payment)\b"#) }
        for (index, line) in lines.enumerated() {
            let approved = singlePayment && approvals.first == index - 1 && line.matches(#"(?i)^amo(?:u|li)nt\s*:"#)
            guard let rank = approved ? 1 : totalRank(line.lowercased()), rank > (best?.rank ?? 0) else { continue }

            var value = line
            // A two-column PDF summary can place "Order total" and "You saved" above both prices.
            if line.matches(#"(?i)^(?:order|grand) total:?$"#) {
                var rest = lines.dropFirst(index + 1)
                if rest.first?.matches(#"(?i)^includes?\b.*\b(?:fees|tax|taxes)\b"#) == true { rest = rest.dropFirst() }
                if rest.first?.matches(#"(?i)^(?:you saved|savings)\b"#) == true,
                    rest.dropFirst().prefix(while: { $0.matches(standalone) }).count == 2
                {
                    value = rest[rest.startIndex + 1]
                }
            }
            if !line.matches(#"\d[.,]\s*\d"#), index + 1 < lines.count,
                lines[index + 1].matches(standalone)
            {
                // A single detached price can belong to the label. A column of prices is ambiguous.
                if index + 2 < lines.count && lines[index + 2].matches(standalone) { continue }
                value = lines[index + 1]
            }

            // A tax summary can repeat "Total" with several columns. Never pick one at random.
            let amounts = value.groups(#"(?<![\d.,])(?:\d{1,3}(?:,\d{3})+|\d+)\.\s*\d{2}(?![\d.,%])"#)
            guard amounts.count == 1,
                !value.matches(#"(?i)[-−(]\s*(?:\p{Sc}|USD|RM)?\s*\d|\d{2}\s*-$|\d\s+\d{3}\."#)
            else { continue }
            let amount = amounts[0][0].replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "")
            if let cents = try? ItemDraft.cents(amount) { best = (rank, cents) }
        }
        return best?.cents
    }

    private static func totalRank(_ label: String) -> Int? {
        guard label.matches(#"\b(t[o0e]ta[l1i]|amount\s+(paid|due|payable))\b"#),
            !label.matches(#"\b(sub[\s-]*total|saved|savings?|discounts?|qty|quantity|items?|points?|change|refund|excl\w*|before|balance|taxable|tendered)\b"#)
        else { return nil }

        let inclusive = label.matches(#"\binc[l1i]\w*"#)
        if !inclusive && label.matches(#"\b(tax|gst|vat|hst)\b"#) { return nil }
        // A balance due can include prior purchases. Prefer the final price of this sale.
        if label.matches(#"\bdue\b"#) { return 1 }
        if label.contains("amount paid") { return 2 }
        if label.matches(#"\b(grand|rounded|payable|final|nett?)\b"#) { return 5 }
        return inclusive ? 4 : 3
    }

    static func purchaseDate(_ line: String, dayFirst: Bool = false) -> String? {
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
            if m[1].count == 4 {
                if let result = valid(a, b, c) { return result }
            } else if a > 12 || (dayFirst && b <= 12) {
                if let result = valid(c, b, a) { return result }
            } else if let result = valid(c, a, b) { return result }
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
    // Scanners sometimes put a narrow till receipt in a large blank page. Retry once at
    // the scale of the detected text, keeping the original if the retry loses information.
    private static func receiptText(
        _ observations: [RecognizedTextObservation], request: RecognizeTextRequest, image: () -> CIImage?
    ) async throws -> String {
        let original = ReceiptLayout.text(observations)
        let area = observations.reduce(CGRect.null) { $0.union($1.boundingBox.cgRect) }
        guard observations.count >= 5, area.width * area.height < 0.45 else { return original }
        let first = ReceiptFields(original)
        guard first.date == nil || first.total == nil, let image = image() else { return original }

        let bounds = image.extent
        let region = area.insetBy(dx: -0.02, dy: -0.02)
            .applying(CGAffineTransform(scaleX: bounds.width, y: bounds.height))
            .integral.intersection(bounds)
        try Task.checkCancellation()
        guard !region.isEmpty, let retry = try? await request.perform(on: image.cropped(to: region)) else {
            try Task.checkCancellation()
            return original
        }
        let focused = ReceiptLayout.text(retry)
        let second = ReceiptFields(focused)
        guard first.store == nil || first.store?.lowercased() == second.store?.lowercased(),
            first.date == nil || first.date == second.date,
            first.total == nil || first.total == second.total,
            (first.date == nil && second.date != nil) || (first.total == nil && second.total != nil)
        else { return original }
        return focused
    }

    static func read(_ data: Data, pdf: Bool, groupReceiptRows: Bool = true) async throws -> String {
        let task = Task.detached(priority: .userInitiated) {
            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            if !pdf {
                let observations = try await request.perform(on: data)
                if groupReceiptRows {
                    return try await receiptText(observations, request: request) {
                        CIImage(data: data, options: [.applyOrientationProperty: true])
                    }
                }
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
                pages.append(try await receiptText(observations, request: request) { CIImage(cgImage: cgImage) })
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
