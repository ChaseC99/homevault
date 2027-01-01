import CoreImage
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

struct ReceiptFields {
    // String.range(.regularExpression) misses some all-caps suffixes on iOS 18.
    private static let merchantSuffix = try? NSRegularExpression(
        pattern: #"^(sdn\.? bhd|llc|inc|ltd|foods|produce|(?:farmers )?markets?)\.?$"#,
        options: .caseInsensitive)

    var store: String?
    var date: String?
    var total: Int?
    var reference: String?

    init(_ text: String) {
        let lines = text.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
        store = Self.merchant(in: lines)
        date = Self.transactionDate(lines)
        total = Self.purchaseTotal(lines)
        for line in lines.prefix(20) {
            if let code = line.groups(
                #"(?i)^(?:receipt|invoice|order)\s*(?:number|no\.?|id)?\s*[:#]?\s*([a-z0-9-]{3,32})\s*$"#
            ).first?.last, code.matches("[0-9]"), Self.purchaseDate(code) == nil {
                reference = code
                break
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
        if let retailer = retailerName(in: lines) { return retailer }
        // A labeled seller beats a plausible logo, payment processor or heading above it.
        let label = #"(?i)^(?:(?:merchant|store|seller|vendor|business|company)(?: name)?\s*[:\-]|sold by\b\s*:?|(?:your )?receipt from\b|welcome to\b|thank you for shopping at\b)\s*"#
        for (index, line) in lines.prefix(24).enumerated() where line.matches(label) {
            let name = line.replacingOccurrences(of: label, with: "", options: .regularExpression)
            if let merchant = cleanMerchant(name.isEmpty && index + 1 < lines.count ? lines[index + 1] : name) {
                return merchant
            }
        }
        // If the logo wasn't read, stop before product names and customer details.
        for (index, line) in lines.prefix(10).enumerated() {
            if line.matches(#"(?i)^(?:bill(?:ed)? to|ship(?:ped)? to|qty|description|sku|item|sub[\s-]*total|total)\b|\d[.,]\d{2}\b"#) {
                break
            }
            var name = line
            if index + 1 < lines.count {
                let next = lines[index + 1]
                if (name.hasSuffix("&") && next.matches(#"^\p{L}[\p{L} '&.-]+$"#))
                    || merchantSuffix?.firstMatch(in: next, range: NSRange(next.startIndex..., in: next)) != nil
                {
                    name += " " + next
                }
            }
            name = name.replacingOccurrences(
                of: #"\s+\(?\d{5,}-[A-Z]\)?$"#, with: "", options: .regularExpression
            ).trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            if let merchant = cleanMerchant(name) { return merchant }
        }
        return nil
    }

    private static func cleanMerchant(_ line: String) -> String? {
        var name = line.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let heading = #"""
            (?ix)^
            (?:(?:your|sales?|gift|tax|payment|purchase|digital|original|duplicate|email|online|order|credit\s card|customer|retail)\s)?
            (?:receipt|invoice|copy|date|time|tel|phone|fax|contact|www|https?|thanks?|back|help|from|to|sent|subject|welcome|customer|cashier|
            register|transaction|order|purchase|payment|subtotal|total|tax|amount|visa|mastercard|amex|debit|
            credit|paid|cash|card|approved|auth|change|return|refund|balance|page|shipping|delivery|billing|address|price|
            quantity|member|loyalty|rewards|clerk|associate|terminal|store|merchant|seller|vendor)\b
            """#
        guard !name.matches(heading), !name.matches(#"(?i)\b(gmail|outlook)\b"#) else { return nil }
        name = name.replacingOccurrences(
            of: #"(?i)(?:\s+|-(?=#))(?:[-–—|]\s*)?(?:(?:store|location|branch)\s*(?:no\.?|number)?\s*\d+|#\s*\d+|(?:sales |tax )?(?:receipt|invoice)(?:\s*#?\s*\d+)?)$"#,
            with: "", options: .regularExpression)
        guard (2...70).contains(name.count), name.filter(\.isLetter).count >= 2,
            !name.matches(#"(?i)^\d+\s.*\b(st|street|rd|road|ave|avenue|dr|drive|blvd|lane|ln|way|ct|jalan)\b|[@$:=]|/(?!B\b)|\b\d{4,}\b|\d[.,]\d{2}\b|\d{3}[-. )]+\d{3}|\.(?:com|net|org)\b|,\s*[a-z]{2}$"#),
            !name.matches(#"(?i)^\d+\s"#) || name.matches(#"^\d{1,3}\s+[A-Z]{3,}\s+[A-Z]{3,}"#),
            purchaseDate(name) == nil
        else { return nil }
        // Recover an all-caps logo surrounded by small, stray OCR fragments.
        let caps = name.groups(#"\b[A-Z][A-Z0-9'’.-]+(?:\s+(?:&\s+)?[A-Z][A-Z0-9'’.-]+)*"#)
        if caps.count == 1, name.matches("[a-z]"), !name.matches("[A-Z][a-z]{2}") {
            name = caps[0][0]
        }
        if name.matches(#"^[A-Z](?:[•·][A-Z])+$"#) {
            name = name.replacingOccurrences(of: "[•·]", with: "-", options: .regularExpression)
        }
        return name
    }

    /// Prefer merchant letterheads and order senders to the names above a forwarded email.
    /// Match a brand only in a receipt context, never on an arbitrary product or card line.
    private static func retailerName(in lines: [String]) -> String? {
        let header = lines.prefix(20)
        let retailers = [
            "amazon": "Amazon", "costco": "Costco", "homedepot": "The Home Depot",
            "stop&shop": "Stop & Shop", "fredmeyer": "Fred Meyer",
            "aldi": "ALDI", "bhphotovideo": "B&H Photo", "bestbuy": "Best Buy",
            "staples": "Staples", "hmart": "H Mart", "samsclub": "Sam's Club",
            "autozonecares": "AutoZone", "wincofoods": "WinCo Foods", "safeway": "Safeway",
            "price rite": "Price Rite", "pricerite": "Price Rite",
            "castrovalleynaturalgrocery": "Castro Valley Natural Grocery",
            "bbqgrilloutlet": "BBQ Grill Outlet", "ikea": "IKEA",
            "lowes": "Lowe's", "target": "Target", "walmart": "Walmart",
        ]
        // PDF text layers sometimes put payment and shipping details before the
        // order header. Look for an issuing domain in an explicit order-number label.
        for line in lines.prefix(40) {
            if line.matches(#"(?i)^(merchant|store|seller|vendor)(?: name)?\s*:"#) { break }
            if let domain = line.lowercased().groups(#"^([a-z]+)\.com order (?:number|#)"#).first?[1],
                let store = retailers[domain] { return store }
        }
        let hasHeading = header.first?.matches(#"(?i)\b(receipt|invoice|gmail|outlook)\b|@"#) == true
        for (index, line) in header.enumerated() {
            let text = line.lowercased()
            if text.matches(#"^(?:(?:merchant|store|seller|vendor)(?: name)?|sold by)\s*:"#) { return nil }
            if text.matches(#"^(?:qty|description|sku|item|sub[\s-]*total|total|payment)\b"#) { break }
            if text.matches(#"^(?:from:|subject:|your |thanks? |give us feedback|www\.)|<[^>]+@|^[\w.+-]+@|^[a-z]+\.com\b"#),
                let domain = text.groups(#"\b([a-z]+)(?:\.us|[. ]com)\b"#).first?[1], let store = retailers[domain]
            {
                return store
            }
            if index < 3, let brand = text.groups(#"^welcome to ([a-z]+)\b"#).first?[1],
                let store = retailers[brand] { return store }
            // A standalone brand below another shop's header could be an item.
            guard index == 0 || (index < 3 && hasHeading) || text.contains("order confirmation") else { continue }
            let logo = text.trimmingCharacters(in: .alphanumerics.inverted)
            if let store = retailers[logo] { return store }
            // Vision can attach a circular logo or a slogan to the brand.
            if logo.hasSuffix("o"), let store = retailers[String(logo.dropLast())] { return store }
            if logo.hasPrefix("fredmeyer"), header.prefix(5).contains(where: { $0.matches(#"(?i)\bjobs\.fred"#) }) {
                return "Fred Meyer"
            }
            if logo.matches(#"^(?:the )?home depot(?: order confirmation.*)?$"#) { return "The Home Depot" }
            if logo.matches(#"^lowe['’]s(?: home (?:improvement|centers).*)?$"#) { return "Lowe's" }
            if logo == "o target" || logo == "otarget" { return "Target" }
            if logo == "costco wholesale" { return "Costco" }
        }
        // A stylized logo may read as a couple of short fragments above the
        // full business name. Require a multiword heading followed by an address.
        if header.count >= 4, lines[0].matches(#"^[^\p{L}\d]\p{L}{2,5}$"#),
            lines[1].matches(#"^\w{1,2}$"#), lines[2].matches(#"^\p{L}+(?: \p{L}+){2,6}$"#),
            lines[3].matches(#"^\d+\s+\p{L}"#) { return lines[2] }
        // An order confirmation printed from a browser often starts with the print date.
        if let first = header.first, let seller = first.groups(
            #"(?i)^\d{1,2}/\d{1,2}/\d{2,4}\s+([\p{L} &'’.-]{2,60}) (?:order )?confirmation$"#
        ).first?[1] { return seller }
        for line in lines.suffix(15) where line.hasPrefix("www.") {
            if let domain = line.lowercased().groups(#"^www\.([a-z]+)\.com(?:/|$)"#).first?[1],
                let store = retailers[domain] { return store }
        }
        // A graphic logo may not yield any text. Require corroboration for branded cards.
        let top = header.prefix(6).joined(separator: " ")
        if top.matches(#"(?i)\bmore saving\W+more doing\b|\bhow doers get more done\b"#) { return "The Home Depot" }
        if top.matches(#"(?i)\bcos\w{1,2}co\W+_?wholesale\b"#),
            lines.contains(where: { $0.matches(#"(?i)^costco visa\b"#) }) { return "Costco" }
        if lines.suffix(25).contains(where: { $0.matches(#"(?i)^target circle$|^target\.com/|\btarget\.com/circle\b|\byour target (run|circle)\b"#) }) {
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
            (?:delivery|arrival|print)\s+date|printed|gmail|outlook|order\s+details(?=\s*[-–])|card\s+transactions?|card\s+charged|charged\s+on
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
        let multiplePayments = approvals.count > 1 || lines.contains {
            $0.matches(#"(?i)\b(split (payment|tender)|cash back|partial payment|refund)\b"#)
        }
        for (index, line) in lines.enumerated() {
            // A register's starred BALANCE is the amount for the whole basket.
            // A card reference below it may cover only the remaining portion.
            let registerBalance = line.matches(#"(?i)^\*{2,}\s*bal[a-z]nce\s+\$?\s*\d"#)
            let approved = !multiplePayments && approvals.first == index - 1 && line.matches(#"(?i)^amo(?:u|li)nt\s*:"#)
            let rank: Int
            if registerBalance {
                rank = 4
            } else if approved {
                rank = 1
            } else if let priority = totalRank(line.lowercased()) {
                rank = priority
            } else {
                continue
            }
            guard rank > (best?.rank ?? 0) else { continue }

            var value = line
            // In a shifted two-row summary Vision can put the tax beside
            // BALANCE and leave the basket amount alone on the next line.
            if registerBalance, index > 0, lines[index - 1].lowercased() == "tax",
                index + 1 < lines.count, lines[index + 1].matches(standalone),
                index + 2 == lines.count || !lines[index + 2].matches(standalone)
            {
                value = lines[index + 1]
            }
            // Some PDF text layers emit a stack of labels followed by a stack
            // of prices. Accept the final amount only when the arithmetic checks out.
            if line.matches(#"(?i)^total(?: amt\.?)?:?$"#), index >= 3,
                lines[index - 3].matches(#"(?i)^(?:subtotal|sale amt\.?)$"#),
                lines[index - 2].matches(#"(?i)^(?:shipping|freight)$"#),
                lines[index - 1].matches(#"(?i)^(?:sales )?tax$"#)
            {
                if let total = summaryTotal(lines.dropFirst(index + 1)) { best = (rank, total) }
                continue
            }
            if line.matches(#"(?i)^order total:?$"#), index >= 2,
                lines[index - 2].lowercased() == "subtotal", lines[index - 1].matches(#"(?i)^(sales )?tax\b"#),
                let total = settledInvoiceTotal(lines.dropFirst(index + 1))
            {
                best = (rank, total)
                continue
            }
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
        if let best { return best.cents }
        return multiplePayments ? nil : confirmedPayment(lines)
    }

    // A damaged total label can still have a readable price. Require the same amount
    // on the nearby card row. A payment alone could be a deposit or a partial charge.
    private static func confirmedPayment(_ lines: [String]) -> Int? {
        let price = #"(?<![\d.,])(?:\d{1,3}(?:,\d{3})+|\d+)\.\d{2}(?![\d.,%])"#
        for (index, line) in lines.enumerated() {
            guard line.matches(#"(?i)^(?:debit|credit|visa|mastercard|amex)\b"#),
                !line.matches(#"(?i)[(-]|refund|cash\s*back|balance|change"#)
            else { continue }
            let amounts = line.groups(price)
            guard amounts.count == 1, let amount = amounts.first?.first else { continue }
            let nearby = lines[..<index].suffix(4)
            if nearby.contains(where: {
                let detachedTotal = $0.matches(#"(?i)^USD\s+\$?\d"#) && nearby.contains { $0.lowercased() == "total" }
                return (detachedTotal || $0.matches(#"(?i)^(?:invoice\b|tax:\s*total:)"#))
                    && !$0.matches(#"(?i)[(-]|refund|subtotal"#) && $0.groups(price) == [[amount]]
            }) {
                return try? ItemDraft.cents(amount.replacingOccurrences(of: ",", with: ""))
            }
        }
        return nil
    }

    private static func summaryTotal(_ lines: ArraySlice<String>) -> Int? {
        let hasPaid = lines.first?.lowercased() == "paid"
        let amounts = lines.dropFirst(hasPaid ? 1 : 0).prefix(6).prefix(while: { $0.matches(#"^\$?[\d,]+\.\d{2}$"#) })
        guard amounts.count == (hasPaid ? 5 : 4) else { return nil }
        let cents = amounts.prefix(4).compactMap(summaryCents)
        guard cents.count == 4, cents.allSatisfy({ $0 <= Int.max / 3 }),
            cents[0] + cents[1] + cents[2] == cents[3] else { return nil }
        return cents[3]
    }

    // In some PDF invoices the entire price column follows the payment terms.
    // Require the last five prices to reconcile both the sale and the payment.
    private static func settledInvoiceTotal(_ lines: ArraySlice<String>) -> Int? {
        let labels = lines.prefix(5).prefix(while: { !$0.matches(#"^\$?\d"#) })
        guard labels.first?.lowercased() == "payments",
            labels.contains(where: { $0.lowercased() == "balance due" })
        else { return nil }
        var prices: [Int] = []
        for line in lines.dropFirst(labels.count) {
            guard let cents = summaryCents(line) else { break }
            prices.append(cents)
        }
        let cents = Array(prices.suffix(5))
        guard cents.count == 5, cents[0] <= Int.max - cents[1], cents[0] + cents[1] == cents[2],
            cents[2] == cents[3], cents[4] == 0 else { return nil }
        return cents[2]
    }

    private static func summaryCents(_ line: String) -> Int? {
        guard let price = line.groups(#"^\$?((?:\d{1,3}(?:,\d{3})+|\d+)\s*\.\d{2})$"#).first?[1] else { return nil }
        return try? ItemDraft.cents(price.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: ""))
    }

    private static func totalRank(_ label: String) -> Int? {
        guard label.matches(#"\b(t[o0e]ta[l1i]|amount\s+(paid|due|payable))\b"#),
            !label.matches(#"\b(sub[\s-]*total|saved|savings?|discounts?|promotions?|coupons?|qty|quantity|items?|points?|change|refund|excl\w*|before|balance|taxable|tendered)\b"#)
        else { return nil }

        let inclusive = label.matches(#"\binc[l1i]\w*"#)
        if !inclusive && label.matches(#"\b(tax|gst|vat|hst)\b"#) { return nil }
        // A balance due can include prior purchases. Prefer the final price of this sale.
        if label.matches(#"\bdue\b"#) { return 1 }
        if label.contains("amount paid") { return 2 }
        if label.matches(#"\b(grand|rounded|payable|final|order)\b"#) { return 5 }
        if label.matches(#"^\W*total\b"#) || inclusive { return 4 }
        if label.matches(#"\bnett?\b"#) { return 2 }
        return 3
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
        ProductFieldsScan(text).serial
    }
}

extension String {
    func matches(_ pattern: String) -> Bool { range(of: pattern, options: .regularExpression) != nil }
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
    ) async throws -> ScanReading {
        let original = TextLayout.scan(observations)
        let area = observations.reduce(CGRect.null) { $0.union($1.boundingBox.cgRect) }
        guard observations.count >= 5, area.width * area.height < 0.45 else { return original }
        let first = ReceiptFields(original.text)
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
        let focused = TextLayout.scan(retry)
        let second = ReceiptFields(focused.text)
        guard first.store == nil || first.store?.lowercased() == second.store?.lowercased(),
            first.date == nil || first.date == second.date,
            first.total == nil || first.total == second.total,
            (first.date == nil && second.date != nil) || (first.total == nil && second.total != nil)
        else { return original }
        return focused
    }

    // Passing large WebP buffers directly to Vision can drop most of the page.
    // Decode at a bounded size with ImageIO. Keep other image and serial scans unchanged.
    private static func webPFrame(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetType(source) as String? == UTType.webP.identifier
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1800,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // Use the same bounded render for small labels and focused retries.
    private static func scaledLabel(_ image: CIImage) -> CGImage? {
        let long = max(image.extent.width, image.extent.height)
        guard long > 0 else { return nil }
        let frame = image.applyingFilter("CILanczosScaleTransform", parameters: [
            "inputScale": min(4, 1800 / long), "inputAspectRatio": 1,
        ])
        return CIContext().createCGImage(frame, from: frame.extent)
    }

    // When a label occupies a small part of a large photo, Vision can miss
    // fine print. Retry once around the text only for an incomplete reading.
    private static func productText(_ data: Data, request: RecognizeTextRequest) async throws -> ScanReading {
        let input = CIImage(data: data, options: [.applyOrientationProperty: true])
        if let input {
            let short = min(input.extent.width, input.extent.height)
            let long = max(input.extent.width, input.extent.height)
            if short > 0, long < 1800, long <= 800 || long / short >= 3, let frame = scaledLabel(input) {
                return TextLayout.scan(try await request.perform(on: frame), productLabel: true)
            }
        }
        let observations = try await request.perform(on: data)
        let original = TextLayout.scan(observations, productLabel: true)
        let area = observations.reduce(CGRect.null) { $0.union($1.boundingBox.cgRect) }
        guard observations.count >= 3, area.width * area.height < 0.6, let input else { return original }
        let sideways = original.rotation == .clockwise || original.rotation == .counterclockwise
        guard sideways || max(input.extent.width, input.extent.height) > 1800 else { return original }
        let first = ProductFieldsScan(original.text)
        guard first.brand != nil ? first.serial == nil || first.model == nil : sideways else { return original }
        let bounds = input.extent
        let region = area.insetBy(dx: -0.04, dy: -0.04)
            .applying(CGAffineTransform(scaleX: bounds.width, y: bounds.height))
            .integral.intersection(bounds)
        try Task.checkCancellation()
        guard !region.isEmpty else { return original }
        var focused = request
        focused.minimumTextHeightFraction = 0.005
        var crop = input.cropped(to: region)
        if sideways {
            crop = crop.oriented(original.rotation == .clockwise ? .right : .left)
        }
        guard let cg = scaledLabel(crop),
            let retry = try? await focused.perform(on: cg)
        else {
            try Task.checkCancellation()
            return original
        }
        let candidate = TextLayout.scan(retry, productLabel: true)
        let second = ProductFieldsScan(candidate.text)
        guard second.brand != nil, first.brand == nil || second.brand == first.brand,
            second.model != nil, let serial = second.serial,
            first.model == nil || first.model == second.model
        else { return original }
        if let prior = first.serial, prior != serial {
            // Only accept a changed suffix when the upright pass also finds the
            // brand and confirms the entire model and all preceding characters.
            guard first.brand == nil, first.model != nil, second.brand == "GE",
                serial.matches(#"^[A-Z]{2}\d{6}[A-Z]$"#), prior.last?.isNumber == true,
                prior.dropLast() == serial.dropLast() else { return original }
        }
        let rotation = sideways ? original.rotation : candidate.rotation
        return ScanReading(text: candidate.text, rotation: rotation)
    }

    static func read(_ data: Data, pdf: Bool, productLabel: Bool = false) async throws -> String {
        try await scan(data, pdf: pdf, productLabel: productLabel).text
    }

    static func scan(_ data: Data, pdf: Bool, productLabel: Bool = false) async throws -> ScanReading {
        let task = Task.detached(priority: .userInitiated) {
            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            if !pdf {
                if productLabel { return try await productText(data, request: request) }
                if let frame = webPFrame(data) {
                    let observations = try await request.perform(on: frame)
                    return try await receiptText(observations, request: request) { CIImage(cgImage: frame) }
                }
                let observations = try await request.perform(on: data)
                return try await receiptText(observations, request: request) {
                    CIImage(data: data, options: [.applyOrientationProperty: true])
                }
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
                let reading = try await receiptText(observations, request: request) { CIImage(cgImage: cgImage) }
                pages.append(reading.text)
            }
            // PDFKit handles each page's own rotation in the viewer.
            return ScanReading(text: pages.joined(separator: "\n").trimmed, rotation: .upright)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
