import Foundation
import PDFKit
import Vision

struct ReceiptFields {
    var store: String?
    var date: String?
    var total: Int?

    init(_ text: String) {
        let lines = text.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }
        let preferred = lines.filter { $0.matches(#"(?i)\b(date|purchased|transaction)\b"#) }
        date = (preferred + lines).lazy.compactMap(Self.purchaseDate).first
        for line in lines.prefix(12) {
            var name = line.replacingOccurrences(
                of: #"(?i)^(merchant|store)\s*:\s*"#, with: "", options: .regularExpression
            )
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            let caps = name.groups(#"\b[A-Z][A-Z0-9'’.-]+(?:\s+(?:&\s+)?[A-Z][A-Z0-9'’.-]+)*"#)
            if caps.count == 1, !name.matches("[A-Z][a-z]{2}") { name = caps[0][0] }
            guard name.matches("[A-Za-z]{3}"),
                !name.matches(
                    #"(?i)^(receipt|invoice|date|tel|phone|www|https|thank|welcome|customer|cashier|register|transaction|order|sub\s*total|total|tax|amount|visa|mastercard)\b|^\d|\$|\d[.,]\d{2}\b|\b\d{5}\b"#
                ),
                Self.purchaseDate(name) == nil
            else { continue }
            store = String(name.prefix(180))
            break
        }
        for line in lines
        where line.matches(#"(?i)\b(total|amount paid|amount due)\b"#)
            && !line.matches(#"(?i)sub\s*total|tax|savings|discount"#)
        {
            if let amount = line.groups(#"(\d[\d,]*\.\d{2})\b"#).last?.first {
                total = try? ItemDraft.cents(amount.replacingOccurrences(of: ",", with: ""))
            }
        }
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
