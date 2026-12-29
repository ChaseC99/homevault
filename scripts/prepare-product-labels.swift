// Run from the repository root on macOS. See ios/ProductLabels.md.
import CryptoKit
import Foundation

struct Source: Decodable {
    let file: String
    let url: URL
    let sha256: String
    let sourceSHA256: String?
    let offset: Int?
    let length: Int?
}

struct Failure: LocalizedError {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { reason }
}

let root = URL(fileURLWithPath: "ios/CasaCentralTests/ProductLabels", isDirectory: true)
let manifest = root.appending(path: "ExpectedValues/product-labels.json")
let output = root.appending(path: "LocalOriginals", directoryHint: .isDirectory)
let sources = try JSONDecoder().decode([Source].self, from: Data(contentsOf: manifest))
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

func prepare(_ source: Source) throws {
    let destination = output.appending(path: source.file)
    guard source.url.scheme == "https", destination.lastPathComponent == source.file,
        destination.deletingLastPathComponent().path == output.path else { throw Failure("Invalid source or filename") }
    if let saved = try? Data(contentsOf: destination), digest(saved) == source.sha256 { return }
    var data = try download(source.url)
    if let expected = source.sourceSHA256 {
        // Use the original JPEG bytes embedded in a PDF. The offsets only apply to this specific document.
        guard digest(data) == expected, let offset = source.offset, let length = source.length,
            offset >= 0, length > 0, offset <= data.count - length
        else { throw Failure("The source PDF changed. Check the label before updating its manifest.") }
        documents[source.url] = data
        data = data.subdata(in: offset..<(offset + length))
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
