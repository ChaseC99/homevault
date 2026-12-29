import Foundation
import Testing

@testable import CasaCentral

struct ReceiptCorpusTests {
    private struct Example: Decodable {
        let file: String
        let store: String
        let date: String
        let total: Int
        let split: String?
    }

    @Test func savedText() async throws {
        try await evaluateSnapshots("Saved text", prefix: "")
    }

    @Test func savedUSText() async throws {
        try await evaluateSnapshots("US saved text", prefix: "us-")
    }

    @Test func savedRetailText() async throws {
        try await evaluateSnapshots("Retail saved text", prefix: "retail-")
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

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CASA_RETAIL_OCR"] == "1"))
    func retailDocuments() async throws {
        try await evaluate("Retail originals", prefix: "retail-", read: recognize)
    }

    private func recognize(_ file: String) async throws -> String {
        try await Recognition.read(fixture(file), pdf: file.hasSuffix(".pdf"))
    }

    private func evaluate(_ mode: String, prefix: String, read: (String) async throws -> String) async throws {
        let examples = try JSONDecoder().decode([Example].self, from: fixture(prefix + "receipts.json"))
        try #require(!examples.isEmpty)
        #expect(Set(examples.map(\.file)).count == examples.count)

        if prefix == "retail-" {
            let development = examples.filter { $0.split == "development" }
            let holdout = examples.filter { $0.split == "holdout" }
            #expect(development.count == 40 && holdout.count == 10 && examples.count == 50)
            #expect(Set(development.map(\.store)).isDisjoint(with: Set(holdout.map(\.store))))
            try await score(mode + " development", examples: development, read: read)
            try await score(mode + " holdout", examples: holdout, read: read)
        } else {
            try await score(mode, examples: examples, read: read)
        }
    }

    private func score(_ mode: String, examples: [Example], read: (String) async throws -> String) async throws {
        let issues = try JSONDecoder().decode([String: [String: String]].self, from: fixture("receipt-known-issues.json"))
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

            // Scores always use the printed values. Only a previously observed
            // failure for this exact file and field is allowed. "" means absent.
            let known = issues[file] ?? [:]
            withKnownIssue("Recorded merchant recognition error") {
                #expect(fields.store?.lowercased() == example.store.lowercased(), "\(file)")
            } when: { known["store"] == (fields.store ?? "") }
            withKnownIssue("Recorded purchase date error") {
                #expect(fields.date == example.date, "\(file)")
            } when: { known["date"] == (fields.date ?? "") }
            withKnownIssue("Recorded total error") {
                #expect(fields.total == example.total, "\(file)")
            } when: { known["total"] == (fields.total.map(String.init) ?? "") }
        }
        let n = examples.count
        print("\(mode) — stores \(stores)/\(n), dates \(dates)/\(n), totals \(totals)/\(n), complete \(complete)/\(n)")
    }
}
