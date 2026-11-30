// Adapted from the local Redo project collection workflow.
import Foundation
import UIKit
import ImageIO

enum RedoCollectionLocalFiles {
    static var directory: URL { FileManager.default.temporaryDirectory.appendingPathComponent("PaperClipRedoCollection", isDirectory: true) }
    static func save(_ image: UIImage) -> String? {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".jpg", url = directory.appendingPathComponent(name)
        guard let data = image.jpegData(compressionQuality: 0.88), (try? data.write(to: url)) != nil else { return nil }
        return name
    }
    static func saveOffMain(_ image: UIImage) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: save(image))
            }
        }
    }
    static func downsampledImageOffMain(from url: URL, maxPixelSize: Int = 2400) async -> UIImage? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: downsampledImage(from: url, maxPixelSize: maxPixelSize))
            }
        }
    }
    static func cropOffMain(_ image: UIImage, rect: CGRect) async -> UIImage? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: crop(image, rect: rect))
            }
        }
    }
    static func normalized(_ image: UIImage) -> UIImage {
        ImageRenderSupport.normalizedOpaqueImage(image, maximumDimension: 2400)
    }
    static func normalizedOffMain(_ image: UIImage) async -> UIImage {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: normalized(image))
            }
        }
    }
    static func downsampledImage(from data: Data, maxPixelSize: Int = 2400) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return downsampledImage(from: source, maxPixelSize: maxPixelSize)
    }
    static func downsampledImage(from url: URL, maxPixelSize: Int = 2400) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return downsampledImage(from: source, maxPixelSize: maxPixelSize)
    }
    private static func downsampledImage(from source: CGImageSource, maxPixelSize: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            // Apply the source image's EXIF orientation before any crop coordinates are computed.
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: thumbnail, scale: 1, orientation: .up)
    }
    static func image(_ name: String?) -> UIImage? {
        guard let name, name == URL(fileURLWithPath: name).lastPathComponent else { return nil }
        return UIImage(contentsOfFile: directory.appendingPathComponent(name).path)
    }
    static func remove(_ name: String?) { guard let name, name == URL(fileURLWithPath: name).lastPathComponent else { return }; try? FileManager.default.removeItem(at: directory.appendingPathComponent(name)) }
    static func crop(_ image: UIImage, rect: CGRect) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let sx = CGFloat(cg.width) / image.size.width, sy = CGFloat(cg.height) / image.size.height
        let pixelRect = CGRect(x: rect.minX * sx, y: rect.minY * sy, width: rect.width * sx, height: rect.height * sy).integral.intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard let cropped = cg.cropping(to: pixelRect) else { return nil }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }
    static func coordinateGuide(_ image: UIImage) -> UIImage {
        let scale=max(1,900/max(image.size.width,image.size.height))
        let size=CGSize(width:image.size.width*scale,height:image.size.height*scale)
        return UIGraphicsImageRenderer(size:size).image { context in
            image.draw(in:CGRect(origin:.zero,size:size))
            let c=context.cgContext;c.setStrokeColor(UIColor.systemBlue.withAlphaComponent(0.45).cgColor);c.setLineWidth(0.7)
            for n in stride(from:100,through:900,by:100) {
                let x=size.width*CGFloat(n)/1000,y=size.height*CGFloat(n)/1000
                c.move(to:CGPoint(x:x,y:0));c.addLine(to:CGPoint(x:x,y:size.height))
                c.move(to:CGPoint(x:0,y:y));c.addLine(to:CGPoint(x:size.width,y:y));c.strokePath()
                let attrs:[NSAttributedString.Key:Any]=[.font:UIFont.systemFont(ofSize:12),.foregroundColor:UIColor.systemBlue,.backgroundColor:UIColor.white.withAlphaComponent(0.85)]
                ("x\(n)" as NSString).draw(at:CGPoint(x:x+2,y:0),withAttributes:attrs)
                ("y\(n)" as NSString).draw(at:CGPoint(x:0,y:y+2),withAttributes:attrs)
            }
        }
    }
    static func masking(_ image: UIImage, rect: CGRect) -> UIImage {
        masking(image, rects: [rect])
    }
    static func masking(_ image: UIImage, rects: [CGRect]) -> UIImage {
        guard !rects.isEmpty else { return image }
        return UIGraphicsImageRenderer(size: image.size).image { context in
            image.draw(in: CGRect(origin: .zero, size: image.size))
            UIColor.white.setFill()
            for rect in rects {
                let clipped = rect.intersection(CGRect(origin: .zero, size: image.size))
                if !clipped.isNull && !clipped.isEmpty { context.fill(clipped) }
            }
        }
    }
}

enum RedoCollectionWhiteboardImage {
    static func cleanedJPEG(_ image: UIImage, rect: CGRect) async -> Data? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let data = RedoCollectionLocalFiles.crop(image, rect: rect)
                    .flatMap { process($0).jpegData(compressionQuality: 0.94) }
                continuation.resume(returning: data)
            }
        }
    }

    static func process(_ image: UIImage) -> UIImage {
        let factor = min(1, 1800 / max(image.size.width, image.size.height))
        let width = max(1, Int(image.size.width * factor)), height = max(1, Int(image.size.height * factor))
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let resized = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
            UIColor.white.setFill(); UIRectFill(CGRect(x: 0, y: 0, width: width, height: height))
            image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        guard let cg = resized.cgImage else { return image }
        var pixels = [UInt8](repeating: 0, count: width * height)
        let space = CGColorSpaceCreateDeviceGray()
        let rendered = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let ctx = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height)); return true
        }
        guard rendered else { return image }
        var histogram = [Int](repeating: 0, count: 256)
        for p in pixels { histogram[Int(p)] += 1 }
        var count = 0, median = 255
        for i in 0...255 { count += histogram[i]; if count >= pixels.count / 2 { median = i; break } }
        if median < 100 { pixels = pixels.map { 255 - $0 } }
        // Estimate slow-changing illumination with a neighborhood mean.
        let stride = width + 1
        var integral = [Int64](repeating: 0, count: stride * (height + 1))
        for y in 0..<height {
            var row: Int64 = 0
            for x in 0..<width { row += Int64(pixels[y * width + x]); integral[(y + 1) * stride + x + 1] = integral[y * stride + x + 1] + row }
        }
        let radius = max(12, min(width, height) / 12)
        for y in 0..<height {
            let top = max(0, y - radius), bottom = min(height, y + radius + 1)
            for x in 0..<width {
                let left = max(0, x - radius), right = min(width, x + radius + 1)
                let sum = integral[bottom * stride + right] - integral[top * stride + right] - integral[bottom * stride + left] + integral[top * stride + left]
                let mean = Double(sum) / Double((bottom - top) * (right - left))
                let background = max(1, mean)
                let normalized = Double(pixels[y * width + x]) / background
                pixels[y * width + x] = UInt8(min(255, max(0, (normalized - 0.12) / 0.86 * 255)))
            }
        }
        let data = Data(pixels)
        guard let provider = CGDataProvider(data: data as CFData), let output = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: space, bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return image }
        return UIImage(cgImage: output)
    }
}
