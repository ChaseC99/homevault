import Foundation
import Vision

/// Vision can return an entire column of labels before the corresponding amounts.
/// Reassemble receipt prices and product IDs while we still have both positions.
struct TextLayout {
    struct Fragment {
        let text: String
        let box: CGRect
        let rise: CGFloat
    }

    static func text(_ observations: [RecognizedTextObservation], productLabel: Bool = false) -> String {
        let fragments = observations.compactMap { observation -> Fragment? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return Fragment(
                text: text, box: observation.boundingBox.cgRect,
                rise: observation.topRight.y - observation.topLeft.y)
        }
        return rows(fragments, productLabel: productLabel).joined(separator: "\n")
    }

    static func rows(_ fragments: [Fragment], productLabel: Bool = false) -> [String] {
        // Estimate page tilt from longer lines. Short price boxes often have flat edges.
        let slopes = fragments.filter { $0.box.width >= 0.2 }.map { $0.rise / $0.box.width }.sorted()
        let slope = slopes.isEmpty ? 0 : slopes[slopes.count / 2]
        func baseline(_ part: Fragment) -> CGFloat { part.box.midY - slope * part.box.midX }

        var rows: [[Fragment]] = []
        for part in fragments.sorted(by: { baseline($0) > baseline($1) }) {
            if let first = rows.last?.first,
                baseline(first) - baseline(part) <= min(first.box.height, part.box.height) * 0.5
            {
                rows[rows.count - 1].append(part)
            } else {
                rows.append([part])
            }
        }

        return rows.flatMap { row -> [String] in
            let parts = row.sorted { $0.box.minX < $1.box.minX }.map(\.text)
            // Tabs distinguish separate label boxes from spaces within names and codes.
            if productLabel { return [parts.joined(separator: "\t")] }
            // Keep unrelated header fields (e.g. a logo beside an address) separate.
            if parts.contains(where: { $0.range(of: #"\d[.,]\s*\d{2}\b"#, options: .regularExpression) != nil }) {
                return [parts.joined(separator: " ")]
            }
            return parts
        }
    }
}
