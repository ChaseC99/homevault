import Foundation
import Testing

@testable import CasaCentral

struct ProductLabelCorpusTests {
    private struct Example: Decodable {
        let file: String
        let split: String
        let serial: String?
        let brand: String?
        let model: String?
    }

    @Test func savedText() async throws {
        for prefix in ["product", "electronics"] {
            let snapshots = try JSONDecoder().decode([String: [String]].self, from: fixture(prefix + "-label-text.json"))
            try await evaluate("Saved text", prefix: prefix) { file in
                try #require(snapshots[file]).joined(separator: "\n")
            }
        }
    }

    // Download locally with scripts/prepare-product-labels.swift before enabling this test.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CASA_LABEL_OCR"] == "1"))
    func originalLabels() async throws {
        for prefix in ["product", "electronics"] {
            try await evaluate("Original photos", prefix: prefix) { file in
                try await Recognition.read(fixture(file), pdf: false, productLabel: true)
            }
        }
    }

    private struct Score {
        var present = 0
        var correct = 0
        var absent = 0
        var spurious = 0

        mutating func record(_ actual: String?, expected: String?, file: String, field: String, known: String?) -> Bool {
            let matches = expected?.lowercased() == actual?.lowercased()
            if expected != nil {
                present += 1
                if matches { correct += 1 }
            } else {
                absent += 1
                if !matches { spurious += 1 }
            }
            // Only tolerate the exact output of a documented miss, never a new wrong value.
            withKnownIssue("Recorded product \(field) recognition error") {
                #expect(actual?.lowercased() == expected?.lowercased(), "\(file) \(field)")
            } when: { known == (actual ?? "") }
            return matches
        }

        var summary: String { "\(correct)/\(present) visible, \(spurious)/\(absent) false suggestions" }
    }

    private func evaluate(_ mode: String, prefix: String, read: (String) async throws -> String) async throws {
        let examples = try JSONDecoder().decode([Example].self, from: fixture(prefix + "-labels.json"))
        let issues = try JSONDecoder().decode([String: [String: String]].self, from: fixture(prefix + "-known-issues.json"))
        #expect(Set(examples.map(\.file)).count == examples.count)
        let splits = prefix == "electronics"
            ? [("development", 40), ("holdout", 10)]
            : [("development", 40), ("held-out", 10), ("validation", 10)]
        let sampleCount = splits.map { $0.1 }.reduce(0, +)
        #expect(examples.count == sampleCount)
        for (split, size) in splits {
            let samples = examples.filter { $0.split == split }
            #expect(samples.count == size)
            var serial = Score(), brand = Score(), model = Score()
            var complete = 0
            for example in samples {
                let file = example.file
                let known = issues[file] ?? [:]
                let scan = ProductFieldsScan(try await read(file))
                let s = serial.record(scan.serial, expected: example.serial, file: file, field: "serial", known: known["serial"])
                let b = brand.record(scan.brand, expected: example.brand, file: file, field: "brand", known: known["brand"])
                let m = model.record(scan.model, expected: example.model, file: file, field: "model", known: known["model"])
                if s && b && m { complete += 1 }
            }
            print("\(prefix) labels \(mode) \(split) — serial \(serial.summary), brand \(brand.summary), model \(model.summary), complete \(complete)/\(samples.count)")
        }
    }
}
