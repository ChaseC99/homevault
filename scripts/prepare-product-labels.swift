// Run from the repository root on macOS. See ios/ProductLabels.md.
import AppKit
import CryptoKit
import Foundation
import zlib

struct Source: Decodable {
    let file: String
    let url: URL
    let sha256: String
    let sourceSHA256: String?
    let offset: Int?
    let length: Int?
    let rgbWidth: Int?
    let rgbHeight: Int?
}

struct Failure: LocalizedError {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { reason }
}

let root = URL(fileURLWithPath: "ios/CasaCentralTests/ProductLabels", isDirectory: true)
let expected = root.appending(path: "ExpectedValues", directoryHint: .isDirectory)
let output = root.appending(path: "LocalOriginals", directoryHint: .isDirectory)
let sources = try ["product-labels.json", "electronics-labels.json"].flatMap { name in
    try JSONDecoder().decode([Source].self, from: Data(contentsOf: expected.appending(path: name)))
}
let files = FileManager.default
try files.createDirectory(at: output, withIntermediateDirectories: true)

func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

var documents: [URL: Data] = [:]
func download(_ url: URL) throws -> Data {
    if let document = documents[url] { return document }
    let temporary = files.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? files.removeItem(at: temporary) }
    let curl = Process()
    curl.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
    curl.arguments = [
        "--proto", "=https", "--fail", "--silent", "--show-error", "--location", "--retry", "2",
        "--max-time", "45", "--max-filesize", "16000000", "--output", temporary.path, url.absoluteString,
    ]
    try curl.run()
    curl.waitUntilExit()
    guard curl.terminationStatus == 0 else { throw Failure("Download failed") }
    return try Data(contentsOf: temporary)
}

/// Some notebook guides store DeviceRGB pixels as a FlateDecode stream.
func png(_ stream: Data, width: Int, height: Int) throws -> Data {
    guard (1...4096).contains(width), (1...4096).contains(height),
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 3,
            hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 3, bitsPerPixel: 24),
        let pixels = image.bitmapData
    else { throw Failure("Invalid RGB image in PDF.") }
    var size = UInt(width * height * 3)
    let result = stream.withUnsafeBytes { bytes in
        uncompress(pixels, &size, bytes.bindMemory(to: UInt8.self).baseAddress, UInt(bytes.count))
    }
    guard result == Z_OK, size == width * height * 3, let png = image.representation(using: .png, properties: [:])
    else { throw Failure("Invalid RGB image in PDF.") }
    return png
}

func prepare(_ source: Source) throws {
    let destination = output.appending(path: source.file)
    guard source.url.scheme == "https", destination.lastPathComponent == source.file,
        destination.deletingLastPathComponent().path == output.path else { throw Failure("Invalid source or filename") }
    if let saved = try? Data(contentsOf: destination), digest(saved) == source.sha256 { return }
    var data = try download(source.url)
    if let expected = source.sourceSHA256 {
        // Use the original image stream from this exact PDF revision. JPEGs need no conversion.
        guard digest(data) == expected, let offset = source.offset, let length = source.length,
            offset >= 0, length > 0, offset <= data.count - length
        else { throw Failure("The source PDF changed. Check the label before updating its manifest.") }
        documents[source.url] = data
        data = data.subdata(in: offset..<(offset + length))
        if let width = source.rgbWidth, let height = source.rgbHeight {
            data = try png(data, width: width, height: height)
        }
    }
    guard digest(data) == source.sha256 else { throw Failure("Image changed. Review the label before updating its digest.") }
    try data.write(to: destination, options: .atomic)
}

var failed = false
for source in sources {
    do {
        try prepare(source)
        print("Verified \(source.file)")
    } catch {
        failed = true
        print("\(source.file) — \(error.localizedDescription)")
    }
}
if failed { exit(1) }
