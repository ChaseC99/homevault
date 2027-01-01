import CoreText
import PDFKit
import SwiftData

struct ReportOptions: Equatable, Sendable {
    var cover = true
    var overviews = true
    var photos = true
    var receipts = true
    var organizer = ""
    var business = ""
    var organizerPhone = ""
    var organizerEmail = ""
}

struct ExportFile: Identifiable, Sendable {
    let url: URL
    var id: URL { url }

    func remove() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}

// Reuse text direction for older receipts across preview changes, without editing the inventory.
actor ReceiptRotations {
    private var detected: [UUID: ScanRotation] = [:]

    func rotation(for id: UUID, data: Data) async throws -> ScanRotation {
        if let rotation = detected[id] { return rotation }
        let scan = try? await Recognition.scan(data, pdf: false)
        try Task.checkCancellation()
        guard let scan else { return .upright }
        detected[id] = scan.rotation
        return scan.rotation
    }
}

enum Export {
    static func generate(
        container: ModelContainer, homeID: UUID, options: ReportOptions, rotations: ReceiptRotations = ReceiptRotations()
    ) async throws -> ExportFile {
        let worker = Task.detached(priority: .userInitiated) {
            let reader = ModelContext(container)
            let query = FetchDescriptor<Home>(predicate: #Predicate { $0.id == homeID })
            guard let home = try reader.fetch(query).first else { throw InventoryError("Property unavailable.") }
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let title = home.name.components(separatedBy: CharacterSet(charactersIn: "/:\n")).joined(
                separator: "-")
            let file = ExportFile(url: folder.appending(path: "\(title.prefix(54)) Inventory.pdf"))
            do {
                let writer = try ReportWriter(home: home, options: options)
                try await writer.layout(rotations: rotations)
                try writer.render(to: file.url)
                try Task.checkCancellation()
                return file
            } catch {
                file.remove()
                throw error
            }
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }
}

struct ReportPage {
    let footer: String
    var draw: [(CGContext) throws -> Void] = []
}

struct Evidence {
    let asset: MediaAsset
    let owner: String
    let page: Int?
    let ratio: CGFloat
    let receipt: Bool
    let rotation: ScanRotation
    var caption = ""
    var portrait: Bool { receipt || ratio < 1 }

    init(
        _ asset: MediaAsset, owner: String, receipt: Bool = false, page: Int? = nil, size: CGSize? = nil,
        rotation: ScanRotation = .upright
    ) {
        self.asset = asset
        self.owner = owner
        self.page = page
        self.receipt = receipt
        self.rotation = rotation
        var dimensions = size ?? CGSize(width: asset.width, height: asset.height)
        if rotation == .clockwise || rotation == .counterclockwise {
            dimensions = CGSize(width: dimensions.height, height: dimensions.width)
        }
        ratio = max(1, dimensions.width) / max(1, dimensions.height)
    }

    static func expand(
        _ links: [Assignment], label: String, owner: String, rotations: ReceiptRotations? = nil
    ) async throws -> [Evidence] {
        var media: [Evidence] = []
        for link in links {
            try Task.checkCancellation()
            guard let asset = link.asset else { throw InventoryError("Missing \(label) for \(owner).") }
            if asset.type == "com.adobe.pdf" {
                guard let data = asset.originalData, let pdf = PDFDocument(data: data), !pdf.isLocked,
                    pdf.pageCount > 0
                else {
                    throw InventoryError("Unreadable receipt for \(owner). Replace it or exclude receipts.")
                }
                for index in 0..<pdf.pageCount {
                    try Task.checkCancellation()
                    guard let page = pdf.page(at: index) else {
                        throw InventoryError("Missing receipt page for \(owner).")
                    }
                    var size = page.bounds(for: .mediaBox).size
                    if page.rotation % 180 != 0 { size = CGSize(width: size.height, height: size.width) }
                    media.append(Evidence(asset, owner: owner, receipt: true, page: index, size: size))
                }
            } else if link.role == .receipt {
                var rotation = link.previewRotation
                if link.scanQuarterTurns == nil, let rotations, let bytes = asset.originalData {
                    rotation = try await rotations.rotation(for: asset.id, data: bytes)
                }
                media.append(Evidence(asset, owner: owner, receipt: true, rotation: rotation))
            } else {
                media.append(Evidence(asset, owner: owner))
            }
        }
        for index in media.indices { media[index].caption = "\(label) \(index + 1) of \(media.count)" }
        return media
    }
}

/// Keep references to the layout and fetch full-resolution bytes only as each page is drawn.
private final class MediaDrawing {
    var remaining: [UUID: Int] = [:]
    var cached: [UUID: UIImage] = [:]

    func draw(_ evidence: Evidence, in rect: CGRect, context: CGContext) throws {
        try Task.checkCancellation()
        let asset = evidence.asset
        if let index = evidence.page {
            guard let data = asset.originalData, let document = PDFDocument(data: data),
                let page = document.page(at: index)
            else { throw InventoryError("Replace the unreadable receipt for \(evidence.owner) or exclude receipts.") }
            context.saveGState()
            defer { context.restoreGState() }
            context.clip(to: rect)
            context.translateBy(x: rect.minX, y: rect.maxY)
            context.scaleBy(
                x: rect.width
                    / (page.rotation % 180 == 0
                        ? page.bounds(for: .mediaBox).width : page.bounds(for: .mediaBox).height),
                y: -rect.height
                    / (page.rotation % 180 == 0
                        ? page.bounds(for: .mediaBox).height : page.bounds(for: .mediaBox).width))
            page.draw(with: .mediaBox, to: context)
            return
        }
        let id = asset.id
        let image: UIImage
        if let hit = cached[id] {
            image = hit
        } else {
            guard let bytes = asset.originalData, let original = UIImage(data: bytes) else {
                throw InventoryError(
                    "Original missing for \(evidence.owner). Check the inventory before exporting.")
            }
            if asset.type == "public.jpeg", let source = CGDataProvider(data: bytes as CFData),
                let cg = CGImage(
                    jpegDataProviderSource: source, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            {
                image = UIImage(cgImage: cg, scale: 1, orientation: original.imageOrientation)
            } else {
                image = original
            }
        }
        // Cache only the original. Two assignments can use the same pixels at different rotations.
        evidence.rotation.applying(to: image).draw(in: rect)
        remaining[id, default: 1] -= 1
        if remaining[id, default: 0] > 0 { cached[id] = image } else { cached[id] = nil }
    }
}

final class ReportWriter {
    let home: Home
    let options: ReportOptions
    var pages: [ReportPage] = []
    var y: CGFloat = 40
    private let media = MediaDrawing()
    let regular: UIFont
    let bold: UIFont
    let heading: UIFont
    let ink = UIColor(red: 27 / 255, green: 26 / 255, blue: 23 / 255, alpha: 1)
    let muted = UIColor(red: 95 / 255, green: 91 / 255, blue: 83 / 255, alpha: 1)
    let line = UIColor(red: 227 / 255, green: 223 / 255, blue: 214 / 255, alpha: 1)
    let mat = UIColor(red: 245 / 255, green: 243 / 255, blue: 238 / 255, alpha: 1)

    init(home: Home, options: ReportOptions) throws {
        self.home = home
        self.options = options
        func font(_ name: String) throws -> UIFont {
            guard let url = Bundle.main.url(forResource: "report-" + name, withExtension: "ttf"),
                let provider = CGDataProvider(url: url as CFURL), let font = CGFont(provider)
            else {
                throw InventoryError("Missing report font.")
            }
            // Contextual dash variants in Inter map to private Unicode when a PDF is searched or copied.
            let attributes: [CFString: Any] = [
                kCTFontFeatureSettingsAttribute: [
                    [kCTFontOpenTypeFeatureTag: "calt", kCTFontOpenTypeFeatureValue: 0]
                ]
            ]
            let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
            return CTFontCreateWithGraphicsFont(font, 10, nil, descriptor) as UIFont
        }
        regular = try font("regular")
        bold = try font("semibold")
        heading = try font("heading")
    }

    func render(to url: URL) throws {
        let author = [options.organizer, options.business].map(\.trimmed).filter { !$0.isEmpty }.joined(
            separator: ", ")
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "\(home.name) — Personal property inventory",
            kCGPDFContextAuthor as String: options.cover && !author.isEmpty ? author : "Casa Central",
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792), format: format)
        var failure: Error?
        try renderer.writePDF(to: url) { renderer in
            do {
                for (index, page) in pages.enumerated() {
                    try Task.checkCancellation()
                    try autoreleasepool {
                        renderer.beginPage()
                        for draw in page.draw { try draw(renderer.cgContext) }
                        line.setFill()
                        renderer.cgContext.fill(CGRect(x: 48, y: 734, width: 516, height: 1))
                        Self.drawText(page.footer, 48, 742, 435, regular.withSize(9), muted, false)
                        Self.drawText(
                            "Page \(index + 1) of \(pages.count)", 488, 742, 76, regular.withSize(9), muted, true)
                    }
                }
            } catch { failure = error }
        }
        if let failure { throw failure }
        guard let pdf = PDFDocument(url: url), pdf.pageCount == pages.count,
            pdf.page(at: pages.count - 1) != nil
        else { throw InventoryError("The PDF could not be verified. Check free space and try again.") }
    }

    func page(_ footer: String) {
        pages.append(ReportPage(footer: footer))
        y = 40
    }

    func rule(_ top: CGFloat, _ x: CGFloat = 48, _ width: CGFloat = 516, dark: Bool = false) {
        let color = dark ? ink : line
        pages[pages.count - 1].draw.append { context in
            color.setFill()
            context.fill(CGRect(x: x, y: top, width: width, height: dark ? 1.5 : 0.8))
        }
    }

    static func drawText(
        _ value: String, _ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ font: UIFont, _ color: UIColor,
        _ right: Bool
    ) {
        let value = value.replacingOccurrences(of: "\n", with: " ") as NSString
        let length = value.size(withAttributes: [.font: font]).width
        let fitted = length <= width ? font : font.withSize(font.pointSize * width / length)
        let left = right ? x + width - value.size(withAttributes: [.font: fitted]).width : x
        value.draw(at: CGPoint(x: left, y: top), withAttributes: [.font: fitted, .foregroundColor: color])
    }

    func text(
        _ value: String, _ x: CGFloat, _ top: CGFloat, _ width: CGFloat = 516, _ size: CGFloat = 10,
        _ font: UIFont? = nil, dim: Bool = false, right: Bool = false
    ) {
        let type = (font ?? regular).withSize(size)
        let color = dim ? muted : ink
        pages[pages.count - 1].draw.append { _ in
            Self.drawText(value, x, top, width, type, color, right)
        }
    }

    func wrap(_ string: String, width: CGFloat, font: UIFont? = nil) -> [String] {
        let value = string.isEmpty ? "—" : string
        let style = NSAttributedString(string: value, attributes: [.font: font ?? regular])
        let typesetter = CTTypesetterCreateWithAttributedString(style)
        var offset = 0
        var lines: [String] = []
        while offset < style.length {
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, offset, width))
            lines.append(style.attributedSubstring(from: NSRange(location: offset, length: count)).string.trimmed)
            offset += count
        }
        return lines
    }

    func slot(
        _ images: [Evidence], x: CGFloat = 48, top: CGFloat, width: CGFloat = 516, height: CGFloat,
        captions: Bool = true
    ) {
        guard !images.isEmpty else { return }
        let bounds = CGRect(x: x, y: top, width: width, height: height)
        for image in images { media.remaining[image.asset.id, default: 0] += 1 }
        pages[pages.count - 1].draw.append { [media, mat] context in
            mat.setFill()
            UIBezierPath(roundedRect: bounds, cornerRadius: 4).fill()
            let gap: CGFloat = images.count > 1 ? 8 : 0
            let ratios = images.reduce(CGFloat(0)) { $0 + $1.ratio }
            guard ratios > 0 else { return }
            let h = min(height - 14, (width - 14 - gap) / ratios)
            var left = x + (width - ratios * h - gap) / 2
            for image in images {
                let rect = CGRect(x: left, y: top + (height - h) / 2, width: h * image.ratio, height: h)
                try media.draw(image, in: rect, context: context)
                left = rect.maxX + gap
            }
        }
        if captions {
            text(images.map(\.caption).joined(separator: " · "), x, top + height + 3, width, 8.5, dim: true)
        }
    }
}
