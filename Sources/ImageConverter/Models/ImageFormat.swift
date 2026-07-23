import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageFormat: String, CaseIterable, Identifiable, Codable {
    case jpeg
    case png
    case heic
    case tiff
    case webp
    case gif
    case bmp

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .heic: return "HEIC"
        case .tiff: return "TIFF"
        case .webp: return "WebP"
        case .gif: return "GIF"
        case .bmp: return "BMP"
        }
    }

    var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        case .heic: return "heic"
        case .tiff: return "tiff"
        case .webp: return "webp"
        case .gif: return "gif"
        case .bmp: return "bmp"
        }
    }

    var utType: UTType {
        switch self {
        case .jpeg: return .jpeg
        case .png: return .png
        case .heic: return .heic
        case .tiff: return .tiff
        case .webp: return UTType(filenameExtension: "webp") ?? .png
        case .gif: return .gif
        case .bmp: return .bmp
        }
    }

    /// ImageIO type identifier string.
    var typeIdentifier: CFString {
        utType.identifier as CFString
    }

    /// Whether quality settings apply (lossy formats).
    var supportsQuality: Bool {
        switch self {
        case .jpeg, .heic, .webp: return true
        case .png, .tiff, .gif, .bmp: return false
        }
    }

    /// Whether JPEG chroma subsampling can be chosen.
    var supportsJPEGChromaSubsampling: Bool {
        self == .jpeg
    }

    /// Whether this format is available for encoding on this Mac.
    var isEncodable: Bool {
        // WebP is always available via bundled libwebp (ImageIO cannot encode it).
        if self == .webp { return true }
        guard let types = CGImageDestinationCopyTypeIdentifiers() as? [String] else {
            return true
        }
        return types.contains(utType.identifier)
    }

    static var encodableFormats: [ImageFormat] {
        allCases.filter(\.isEncodable)
    }
}

enum ImageInputSupport {
    static let extensions: Set<String> = [
        "jpg", "jpeg", "jpe", "jfif",
        "png",
        "heic", "heif", "hif",
        "tif", "tiff",
        "webp",
        "gif",
        "bmp", "dib",
        "ico",
        "jp2", "j2k", "jpf",
        "raw", "cr2", "cr3", "nef", "arw", "orf", "rw2", "dng", "raf",
        "psd",
        "icns",
        "svg", // will fail encode if not rasterized; still listed for attempt
    ]

    static func isSupported(url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if extensions.contains(ext) { return true }
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType {
            return type.conforms(to: .image)
        }
        return false
    }
}
