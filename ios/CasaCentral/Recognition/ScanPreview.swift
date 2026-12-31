import PDFKit
import SwiftUI
import UniformTypeIdentifiers

extension Assignment {
    var previewRotation: ScanRotation {
        ScanRotation(rawValue: scanQuarterTurns ?? 0) ?? .upright
    }
}

extension ScanRotation {
    /// Compose with the file's existing orientation without rasterizing another full-size image.
    func applying(to image: UIImage) -> UIImage {
        guard self != .upright, let pixels = image.cgImage else { return image }
        let cycle: [UIImage.Orientation]
        switch image.imageOrientation {
        case .upMirrored, .rightMirrored, .downMirrored, .leftMirrored:
            cycle = [.upMirrored, .rightMirrored, .downMirrored, .leftMirrored]
        default:
            cycle = [.up, .right, .down, .left]
        }
        guard let index = cycle.firstIndex(of: image.imageOrientation) else { return image }
        return UIImage(cgImage: pixels, scale: image.scale, orientation: cycle[(index + rawValue) % 4])
    }
}

struct ScanPreview: View {
    @Environment(Storage.self) private var storage
    @Environment(\.dismiss) private var dismiss
    let link: Assignment
    @State private var scale: CGFloat = 1
    @State private var document: PDFDocument?
    @State private var fields = ReceiptFields("")
    @State private var file: ExportFile?
    @State private var sharing = false
    @State private var preparing = false
    @State private var error: String?

    private var serial: Bool { link.role == .serial }
    private var pdf: Bool { link.asset?.type == UTType.pdf.identifier }
    private var title: String {
        serial ? String(localized: "Label Scan") : fields.title(customName: link.receiptName, pdf: pdf)
    }
    private var rotateImage: (() throws -> Void)? {
        guard !pdf else { return nil }
        return {
            try storage.write { link.scanQuarterTurns = (link.previewRotation.rawValue + 1) % 4 }
            scale = 1
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                if let document {
                    PDFPreview(document: document)
                } else if !pdf, let asset = link.asset {
                    ZoomablePhoto(asset: asset, scale: $scale, rotation: link.previewRotation)
                        .background(.black)
                } else {
                    ContentUnavailableView("Original unavailable", systemImage: "doc")
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    DeleteMediaMenu(name: serial ? "Label Scan" : "Receipt", rotate: rotateImage, action: remove)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Share Original", systemImage: "square.and.arrow.up") { preparing = true }
                        .labelStyle(.iconOnly)
                        .disabled(preparing || link.asset?.originalData == nil)
                    Button("Done") { dismiss() }
                }
            }
        }
        // Keep the photo's dark appearance local so Item Details doesn't switch themes as the sheet opens.
        .transformEnvironment(\.colorScheme) { scheme in
            if !pdf { scheme = .dark }
        }
        .onChange(of: link.asset?.id, initial: true) {
            // Keep the current page and zoom when the share sheet opens and closes.
            if pdf, let data = link.asset?.originalData { document = PDFDocument(data: data) }
        }
        .onChange(of: link.recognizedText, initial: true) {
            if !serial { fields = ReceiptFields(link.recognizedText) }
        }
        .task(id: preparing) {
            if preparing { await prepareShare() }
        }
        .sheet(isPresented: $sharing, onDismiss: {
            file?.remove()
            file = nil
        }) {
            if let file { ShareFile(url: file.url) }
        }
        .problem($error)
    }

    private func remove() throws {
        try storage.remove([link])
        dismiss()
    }

    private func prepareShare() async {
        defer { preparing = false }
        guard let asset = link.asset, let bytes = asset.originalData else { return }
        let type = asset.type
        let name = link.receiptName ?? "\(link.role == .serial ? "Label" : "Receipt")-\(link.sequence + 1)"
        do {
            let original = try await Task.detached(priority: .userInitiated) {
                try ExportFile.original(bytes, type: type, name: name)
            }.value
            guard !Task.isCancelled else { original.remove(); return }
            file = original
            sharing = true
        } catch { self.error = error.localizedDescription }
    }
}

extension ExportFile {
    static func original(_ data: Data, type: String, name: String) throws -> Self {
        let ext = UTType(type)?.preferredFilenameExtension ?? "bin"
        let clean = name.components(separatedBy: CharacterSet(charactersIn: "/:\n\r")).joined(separator: "-").trimmed
        let base = String(clean.prefix(54))
        let filename = base.lowercased().hasSuffix(".\(ext)") ? base : "\(base).\(ext)"
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = Self(url: folder.appending(component: filename))
        do {
            try data.write(to: file.url, options: .atomic)
            return file
        } catch {
            file.remove()
            throw error
        }
    }
}
