import Foundation
import AppKit
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers

enum ConversionError: LocalizedError {
    case cannotReadImage
    case cannotCreateDestination
    case writeFailed
    case resizeFailed
    case unsupportedFormat

    var errorDescription: String? {
        switch self {
        case .cannotReadImage: return "Could not read image"
        case .cannotCreateDestination: return "Could not create output file"
        case .writeFailed: return "Write failed"
        case .resizeFailed: return "Resize failed"
        case .unsupportedFormat: return "Format not supported on this Mac"
        }
    }
}

struct ImageConversionEngine {
    /// Convert a single image into `outputURL` using `settings`.
    func convert(sourceURL: URL, outputURL: URL, settings: ConversionSettings) throws {
        guard settings.outputFormat.isEncodable else {
            throw ConversionError.unsupportedFormat
        }

        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
        ]
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, options as CFDictionary),
              CGImageSourceGetCount(source) > 0
        else {
            throw ConversionError.cannotReadImage
        }

        guard var image = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary) else {
            throw ConversionError.cannotReadImage
        }

        // Apply resize if requested
        if settings.resizeMode != .none {
            image = try resize(image, settings: settings)
        }

        // Ensure parent directory exists
        let parent = outputURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        // Overwrite if present
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        // JPEG with explicit chroma subsampling uses our encoder (ImageIO has no public control).
        if settings.outputFormat == .jpeg,
           settings.jpegChromaSubsampling != .automatic {
            try JPEGEncoder.write(
                image: image,
                to: outputURL,
                quality: settings.quality,
                subsampling: settings.jpegChromaSubsampling
            )
            return
        }

        // WebP via libwebp (ImageIO cannot encode WebP on current macOS).
        if settings.outputFormat == .webp {
            try WebPEncoder.write(
                image: image,
                to: outputURL,
                quality: settings.quality,
                lossless: settings.webpLossless
            )
            return
        }

        // Build destination options (ImageIO path)
        var imageProps: [CFString: Any] = [:]

        if settings.outputFormat.supportsQuality {
            let q = max(0.05, min(1.0, settings.quality))
            imageProps[kCGImageDestinationLossyCompressionQuality] = q
        }

        // Preserve orientation metadata unless stripping
        if !settings.stripMetadata,
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            if let exif = props[kCGImagePropertyExifDictionary] {
                imageProps[kCGImagePropertyExifDictionary] = exif
            }
            if let tiff = props[kCGImagePropertyTIFFDictionary] {
                imageProps[kCGImagePropertyTIFFDictionary] = tiff
            }
            if let iptc = props[kCGImagePropertyIPTCDictionary] {
                imageProps[kCGImagePropertyIPTCDictionary] = iptc
            }
            if let gps = props[kCGImagePropertyGPSDictionary] {
                imageProps[kCGImagePropertyGPSDictionary] = gps
            }
            if let orient = props[kCGImagePropertyOrientation] {
                imageProps[kCGImagePropertyOrientation] = orient
            }
        }

        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            settings.outputFormat.typeIdentifier,
            1,
            nil
        ) else {
            throw ConversionError.cannotCreateDestination
        }

        CGImageDestinationAddImage(destination, image, imageProps as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ConversionError.writeFailed
        }
    }

    private func resize(_ image: CGImage, settings: ConversionSettings) throws -> CGImage {
        let srcW = CGFloat(image.width)
        let srcH = CGFloat(image.height)
        guard srcW > 0, srcH > 0 else { throw ConversionError.resizeFailed }

        var dstW = srcW
        var dstH = srcH

        switch settings.resizeMode {
        case .none:
            return image
        case .maxDimension:
            let maxDim = CGFloat(max(1, settings.maxDimension))
            let longest = max(srcW, srcH)
            if longest <= maxDim { return image }
            let scale = maxDim / longest
            dstW = (srcW * scale).rounded()
            dstH = (srcH * scale).rounded()
        case .exactWidth:
            let width = CGFloat(max(1, settings.exactWidth))
            if abs(width - srcW) < 0.5 { return image }
            let scale = width / srcW
            dstW = width
            dstH = (srcH * scale).rounded()
        case .scalePercent:
            let percent = CGFloat(max(1, min(400, settings.scalePercent)))
            if percent == 100 { return image }
            let scale = percent / 100
            dstW = (srcW * scale).rounded()
            dstH = (srcH * scale).rounded()
        }

        dstW = max(1, dstW)
        dstH = max(1, dstH)

        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo: UInt32
        if image.alphaInfo == .none || image.alphaInfo == .noneSkipLast || image.alphaInfo == .noneSkipFirst {
            bitmapInfo = CGImageAlphaInfo.noneSkipLast.rawValue
        } else {
            bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        }

        guard let ctx = CGContext(
            data: nil,
            width: Int(dstW),
            height: Int(dstH),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw ConversionError.resizeFailed
        }

        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        guard let resized = ctx.makeImage() else {
            throw ConversionError.resizeFailed
        }
        return resized
    }
}
