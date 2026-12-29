import Foundation
import Testing

@testable import CasaCentral

struct ReceiptCorpusTests {
    private struct Example: Decodable {
        let file: String
        let store: String
        let date: String
        let total: Int
    }

    @Test func savedText() async throws {
        try await evaluateSnapshots("Saved text", prefix: "")
    }

    @Test func savedUSText() async throws {
        try await evaluateSnapshots("US saved text", prefix: "us-")
    }

    private func evaluateSnapshots(_ mode: String, prefix: String) async throws {
        let snapshots = try JSONDecoder().decode([String: [String]].self, from: fixture(prefix + "receipt-text.json"))
        try await evaluate(mode, prefix: prefix) { file in
            try #require(snapshots[file]).joined(separator: "\n")
        }
    }

    // Vision's output can change across OS releases. Opt in to measure the complete pipeline.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CASA_RECEIPT_OCR"] == "1"))
    func originalDocuments() async throws {
        try await evaluate("Originals", prefix: "", read: recognize)
    }

    // Prepare these locally with scripts/prepare-us-receipts.swift. No test downloads documents.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CASA_US_RECEIPT_OCR"] == "1"))
    func usDocuments() async throws {
        try await evaluate("US originals", prefix: "us-", read: recognize)
    }

    private func recognize(_ file: String) async throws -> String {
        try await Recognition.read(fixture(file), pdf: file.hasSuffix(".pdf"))
    }

    private func evaluate(_ mode: String, prefix: String, read: (String) async throws -> String) async throws {
        let examples = try JSONDecoder().decode([Example].self, from: fixture(prefix + "receipts.json"))
        try #require(!examples.isEmpty)
        #expect(Set(examples.map(\.file)).count == examples.count)

        var stores = 0, dates = 0, totals = 0, complete = 0
        for example in examples {
            let file = example.file
            let fields = ReceiptFields(try await read(file))
            let storeMatches = fields.store?.lowercased() == example.store.lowercased()
            let dateMatches = fields.date == example.date
            let totalMatches = fields.total == example.total
            if storeMatches { stores += 1 }
            if dateMatches { dates += 1 }
            if totalMatches { totals += 1 }
            if storeMatches && dateMatches && totalMatches { complete += 1 }

            // Keep the printed values as ground truth. Only the recorded OCR substitutions
            // are known issues. Missing fields and any new substitutions must still fail.
            withKnownIssue("Stamp overlaps the merchant name") {
                #expect(fields.store?.lowercased() == example.store.lowercased(), "\(file)")
            } when: {
                (file == "X51005361883.jpg" && fields.store == "TED HENG STATIƠNERY E BOUKS")
                    || (file == "X51005361950.jpg" && fields.store == "99 SPEED HART S73")
            }
            withKnownIssue("Vision reads 27/07/17 as 21/07/17") {
                #expect(fields.date == example.date, "\(file)")
            } when: {
                file == "X51005568913.jpg" && fields.date == "2017-07-21"
            }
            #expect(fields.total == example.total, "\(file)")
        }
        let n = examples.count
        print("\(mode) — stores \(stores)/\(n), dates \(dates)/\(n), totals \(totals)/\(n), complete \(complete)/\(n)")
    }
}
