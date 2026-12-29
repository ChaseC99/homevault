// Run from the repository root on macOS. See ios/ReceiptCorpus.md.
import AppKit
import CryptoKit
import PDFKit

struct Source: Decodable {
    let file: String
    let url: URL
    let sha256: String
    let page: Int?
    let leftHalf: Bool?
}

struct PreparationError: LocalizedError {
    let errorDescription: String?
    init(_ description: String) { errorDescription = description }
}

let receipts = URL(fileURLWithPath: "ios/CasaCentralTests/Receipts", isDirectory: true)
let retail = CommandLine.arguments.dropFirst().contains("--retail")
let manifest = receipts.appending(path: "ExpectedValues", directoryHint: .isDirectory)
    .appending(path: retail ? "retail-receipts.json" : "us-receipts.json")
let output = receipts.appending(path: "LocalOriginals", directoryHint: .isDirectory)
let files = FileManager.default

// Some packets contain several purchases. Fetch the packet once per invocation.
let cache = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
try files.createDirectory(at: cache, withIntermediateDirectories: false)
defer { try? files.removeItem(at: cache) }

func download(_ url: URL) throws -> Data {
    let key = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    let saved = cache.appending(path: key)
    if files.fileExists(atPath: saved.path) { return try Data(contentsOf: saved) }
    let temporary = cache.appending(path: "download")
    defer { try? files.removeItem(at: temporary) }
    let curl = Process()
    curl.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
    curl.arguments = [
        "--proto", "=https", "--fail", "--silent", "--show-error", "--location", "--retry", "2",
        "--max-time", "60", "--max-filesize", "24000000", "--output", temporary.path, url.absoluteString,
    ]
    try curl.run()
    curl.waitUntilExit()
    guard curl.terminationStatus == 0 else { throw PreparationError("Download failed") }
    try files.moveItem(at: temporary, to: saved)
    return try Data(contentsOf: saved)
}

func prepare(_ source: Source) throws {
    let destination = output.appending(path: source.file)
    guard source.url.scheme == "https", destination.deletingLastPathComponent().path == output.path else {
        throw PreparationError("Invalid source or filename")
    }
    let data = try download(source.url)
    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    guard digest == source.sha256 else { throw PreparationError("Source changed. Review the document and labels.") }

    // Keep original photos and standalone PDFs intact. For scans in larger public packets, extract just the receipt.
    guard let number = source.page else {
        try data.write(to: destination, options: .atomic)
        return
    }
    guard let document = PDFDocument(data: data), number > 0, number <= document.pageCount,
        let page = document.page(at: number - 1) else { throw PreparationError("Missing source page") }
    if source.file.hasSuffix(".pdf") {
        let single = PDFDocument()
        single.insert(page, at: 0)
        guard let bytes = single.dataRepresentation() else { throw PreparationError("Cannot extract PDF page") }
        try bytes.write(to: destination, options: .atomic)
        return
    }
    if source.leftHalf == true {
        // This page contains two independent transactions, side by side.
        var bounds = page.bounds(for: .mediaBox)
        bounds.size.width /= 2
        page.setBounds(bounds, for: .cropBox)
    }
    let image = page.thumbnail(of: CGSize(width: 2100, height: 2100), for: .cropBox)
    guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
        let png = bitmap.representation(using: .png, properties: [:])
    else { throw PreparationError("Cannot render receipt") }
    try png.write(to: destination, options: .atomic)
}

let sources = try JSONDecoder().decode([Source].self, from: Data(contentsOf: manifest))
try files.createDirectory(at: output, withIntermediateDirectories: true)
var failed = false
for source in sources {
    do {
        try autoreleasepool { try prepare(source) }
        print("Prepared \(source.file)")
    } catch {
        failed = true
        print("\(source.file) — \(error.localizedDescription)")
    }
}
if failed { exit(1) }
