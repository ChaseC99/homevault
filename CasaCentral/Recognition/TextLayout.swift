import Foundation
import Vision

struct ScanReading: Sendable {
    let text: String
    let rotation: ScanRotation
}

/// Vision reports corners in the image's EXIF-corrected, bottom-left coordinate system.
enum ScanRotation: Int, Sendable {
    case upright, clockwise, upsideDown, counterclockwise

    static func correction(for observations: [RecognizedTextObservation]) -> Self {
        var votes: [Self: Int] = [:]
        for line in observations {
            guard let candidate = line.topCandidates(1).first, candidate.confidence >= 0.5 else { continue }
            let count = candidate.string.filter { $0.isLetter || $0.isNumber }.count
            guard count >= 3 else { continue }
            let dx = line.topRight.x - line.topLeft.x
            let dy = line.topRight.y - line.topLeft.y
            let turn: Self
            if abs(dx) > 2 * abs(dy) {
                turn = dx > 0 ? .upright : .upsideDown
            } else if abs(dy) > 2 * abs(dx) {
                turn = dy > 0 ? .clockwise : .counterclockwise
            } else {
                continue
            }
            votes[turn, default: 0] += count
        }
        // Leave ambiguous labels with mixed text directions as photographed.
        guard let best = votes.max(by: { $0.value < $1.value }),
            best.value * 3 >= votes.values.reduce(0, +) * 2
        else { return .upright }
        return best.key
    }

    var transform: CGAffineTransform {
        switch self {
        case .upright: .identity
        case .clockwise: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1)
        case .upsideDown: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1, ty: 1)
        case .counterclockwise: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1, ty: 0)
        }
    }
}

/// Vision can return an entire column of labels before the corresponding amounts.
/// Reassemble receipt prices and product IDs while we still have both positions.
struct TextLayout {
    struct Fragment {
        let text: String
        let box: CGRect
        let rise: CGFloat
    }

    static func scan(_ observations: [RecognizedTextObservation], productLabel: Bool = false) -> ScanReading {
        let rotation = ScanRotation.correction(for: observations)
        let transform = rotation.transform
        let fragments = observations.compactMap { observation -> Fragment? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            let dx = observation.topRight.x - observation.topLeft.x
            let dy = observation.topRight.y - observation.topLeft.y
            return Fragment(
                text: text, box: observation.boundingBox.cgRect.applying(transform),
                rise: transform.b * dx + transform.d * dy)
        }
        return ScanReading(text: rows(fragments, productLabel: productLabel).joined(separator: "\n"),
                           rotation: rotation)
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
