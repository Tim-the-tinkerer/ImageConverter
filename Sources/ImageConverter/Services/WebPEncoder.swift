import Foundation
import CoreGraphics
import libwebp

/// WebP encode via Google libwebp (ImageIO cannot create WebP on current macOS).
enum WebPEncoder {

    enum EncodeError: LocalizedError {
        case cannotReadPixels
        case emptyImage
        case encodeFailed

        var errorDescription: String? {
            switch self {
            case .cannotReadPixels: return "Could not read image pixels for WebP encode"
            case .emptyImage: return "Image has no pixels"
            case .encodeFailed: return "WebP encode failed"
            }
        }
    }

    /// Write WebP to `url`.
    /// - Parameters:
    ///   - quality: 0…1 (lossy). Ignored when `lossless` is true.
    ///   - lossless: Use lossless WebP (preserves pixels; larger files).
    static func write(
        image: CGImage,
        to url: URL,
        quality: Double,
        lossless: Bool
    ) throws {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { throw EncodeError.emptyImage }

        let (rgba, hasAlpha) = try extractRGBA(from: image)
        let stride = width * 4

        var output: UnsafeMutablePointer<UInt8>?
        let size: Int

        if lossless {
            size = rgba.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return 0 }
                if hasAlpha {
                    return WebPEncodeLosslessRGBA(base, Int32(width), Int32(height), Int32(stride), &output)
                } else {
                    // RGB path: pack without alpha for slightly better compression
                    return encodeLosslessRGB(fromRGBA: base, width: width, height: height, output: &output)
                }
            }
        } else {
            let q = Float(max(0.0, min(100.0, quality * 100.0)))
            size = rgba.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return 0 }
                if hasAlpha {
                    return WebPEncodeRGBA(base, Int32(width), Int32(height), Int32(stride), q, &output)
                } else {
                    return encodeLossyRGB(fromRGBA: base, width: width, height: height, quality: q, output: &output)
                }
            }
        }

        guard size > 0, let output else {
            throw EncodeError.encodeFailed
        }
        defer { WebPFree(output) }

        let data = Data(bytes: output, count: size)
        try data.write(to: url, options: .atomic)
    }

    // MARK: - RGB helpers (drop opaque alpha)

    private static func encodeLossyRGB(
        fromRGBA rgba: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        quality: Float,
        output: inout UnsafeMutablePointer<UInt8>?
    ) -> Int {
        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for i in 0..<(width * height) {
            rgb[i * 3] = rgba[i * 4]
            rgb[i * 3 + 1] = rgba[i * 4 + 1]
            rgb[i * 3 + 2] = rgba[i * 4 + 2]
        }
        return rgb.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return 0 }
            return WebPEncodeRGB(base, Int32(width), Int32(height), Int32(width * 3), quality, &output)
        }
    }

    private static func encodeLosslessRGB(
        fromRGBA rgba: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        output: inout UnsafeMutablePointer<UInt8>?
    ) -> Int {
        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        for i in 0..<(width * height) {
            rgb[i * 3] = rgba[i * 4]
            rgb[i * 3 + 1] = rgba[i * 4 + 1]
            rgb[i * 3 + 2] = rgba[i * 4 + 2]
        }
        return rgb.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return 0 }
            return WebPEncodeLosslessRGB(base, Int32(width), Int32(height), Int32(width * 3), &output)
        }
    }

    // MARK: - Pixels

    /// Returns RGBA bytes (unpremultiplied) and whether any pixel has alpha < 255.
    private static func extractRGBA(from image: CGImage) throws -> (pixels: [UInt8], hasAlpha: Bool) {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw EncodeError.cannotReadPixels
        }
        // Composite onto white so fully transparent pixels become white when stripped later
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var hasAlpha = false
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = pixels[i + 3]
            if a < 255 { hasAlpha = true }
            if a == 0 {
                pixels[i] = 255
                pixels[i + 1] = 255
                pixels[i + 2] = 255
            } else if a < 255 {
                let fa = Float(a)
                pixels[i] = UInt8(min(255, Int((Float(pixels[i]) * 255 / fa).rounded())))
                pixels[i + 1] = UInt8(min(255, Int((Float(pixels[i + 1]) * 255 / fa).rounded())))
                pixels[i + 2] = UInt8(min(255, Int((Float(pixels[i + 2]) * 255 / fa).rounded())))
            }
        }
        // If the source had no alpha channel, treat as opaque
        if image.alphaInfo == .none
            || image.alphaInfo == .noneSkipLast
            || image.alphaInfo == .noneSkipFirst {
            hasAlpha = false
        }
        return (pixels, hasAlpha)
    }
}
