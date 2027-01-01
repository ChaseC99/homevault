import Foundation
import ImageIO
import SwiftData
import Testing
import UIKit

@testable import CasaCentral

extension CasaCentralTests {
    @Test func viewfinderCropKeepsSourceResolutionAndOrientation() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 800, height: 600)
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.green.setFill()
            context.fill(CGRect(x: 0, y: 120, width: 800, height: 360))
        }
        let image = try #require(picture.cgImage)
        let crop = try ViewfinderCrop(region: CGRect(x: 0, y: 0.2, width: 1, height: 0.6))
        for orientation in [1, 3, 6, 8] {
            let photo = try crop.original(from: image, metadata: [kCGImagePropertyOrientation as String: orientation])
            #expect(photo.width == (orientation >= 5 ? 360 : 800))
            #expect(photo.height == (orientation >= 5 ? 800 : 360))
            let source = try #require(CGImageSourceCreateWithData(photo.data as CFData, nil))
            let info = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
            #expect(info[kCGImagePropertyOrientation as String] as? Int == orientation)
            let framed = try #require(Original.thumbnail(photo.data, size: 80))
            let pixels = try #require(CGContext(
                data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            pixels.draw(framed, in: CGRect(x: 0, y: 0, width: 8, height: 8))
            let rgb = try #require(pixels.data).assumingMemoryBound(to: UInt8.self)
            for index in stride(from: 0, to: 256, by: 4) {
                #expect(rgb[index] < 12 && rgb[index + 1] > 240)
            }
        }
        #expect(throws: InventoryError.self) { try ViewfinderCrop(region: .zero) }
    }

    @Test func framedCameraPhotoReopensWithSameBytes() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "store")
        let image = try #require(UIImage(data: fixture("report-landscape.jpg"))?.cgImage)
        let frame = try ViewfinderCrop(region: CGRect(x: 0.125, y: 0, width: 0.75, height: 1))
        let shot = try frame.original(from: image)
        do {
            let writer = try Storage(InventorySchema.open(url: url))
            let home = Home("Property")
            writer.context.insert(home)
            let room = Room("Living Room", in: home)
            writer.context.insert(room)
            try writer.save(shot, room: room, role: .item)
        }
        let reader = try Storage(InventorySchema.open(url: url))
        let saved = try #require(reader.context.fetch(FetchDescriptor<MediaAsset>()).first)
        #expect(saved.width == 2400 && saved.height == 2400)
        #expect(saved.originalData == shot.data)
        #expect(saved.type == "public.jpeg")
    }

    @Test func virtualCameraZoomUsesDisplayedLensFactors() {
        let triple = CameraZoom(minimum: 1, maximum: 30, multiplier: 0.5)
        #expect(triple.clamped(0.1) == 0.5)
        #expect(triple.clamped(1) / triple.multiplier == 2)
        #expect(triple.clamped(2.35) == 2.35)
        #expect(triple.clamped(30) == 8)
        let limited = CameraZoom(minimum: 1, maximum: 1.5)
        #expect(limited.clamped(0.75) == 1)
        #expect(limited.clamped(2) == 1.5)
    }

    @Test func filmstripUsesCaptureOrderAndOnlyTheActiveDestination() throws {
        let image = try fixture()
        let first = try storage.save(Original(image), room: room, role: .overview)
        let second = try storage.save(Original(image), room: room, role: .overview)
        let item = Belonging(in: room)
        try storage.write {
            storage.context.insert(item)
            room.coverID = second.asset?.id
        }
        let assigned = try storage.save(Original(image), room: room, role: .item, item: item)
        let receipt = try storage.save(Original(image), room: room, role: .receipt, item: item)
        let pdf = try Original(fixture("receipt-two-pages.pdf"), allowPDF: true)
        try storage.save(pdf, room: room, role: .receipt, item: item)
        let pending = try storage.save(Original(image), room: room, role: .item)
        #expect(room.overviews.first?.id == second.id)
        #expect(CaptureRoll(room: room, role: .overview, item: nil).photos == [first, second])
        #expect(CaptureRoll(room: room, role: .item, item: nil).photos == [pending])
        #expect(CaptureRoll(room: room, role: .item, item: item).photos == [assigned])
        #expect(CaptureRoll(room: room, role: .receipt, item: item).photos == [receipt])
    }
}
