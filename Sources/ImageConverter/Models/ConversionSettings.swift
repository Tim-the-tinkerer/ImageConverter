import Foundation

enum ResizeMode: String, CaseIterable, Identifiable {
    case none
    case maxDimension
    case exactWidth
    case scalePercent

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "Original size"
        case .maxDimension: return "Fit longest edge"
        case .exactWidth: return "Width"
        case .scalePercent: return "Scale %"
        }
    }
}

/// Where the dated archive folder for *original* (pre-conversion) files is created.
enum ArchiveLocationMode: String, CaseIterable, Identifiable {
    case besideSources
    case desktop
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .besideSources: return "Next to source files"
        case .desktop: return "Desktop"
        case .custom: return "Choose folder…"
        }
    }
}

struct ConversionSettings: Equatable {
    var outputFormat: ImageFormat = .jpeg
    /// 0…1 for lossy formats (JPEG/HEIC/WebP).
    var quality: Double = 0.85
    /// JPEG chroma subsampling (ignored for non-JPEG output).
    var jpegChromaSubsampling: JPEGChromaSubsampling = .yuv420
    /// WebP lossless (ignores quality when true).
    var webpLossless: Bool = false
    var resizeMode: ResizeMode = .none
    var maxDimension: Int = 2048
    var exactWidth: Int = 1920
    var scalePercent: Int = 100
    /// Where to put the folder that holds the old originals.
    var archiveLocation: ArchiveLocationMode = .besideSources
    var customArchiveFolder: URL?
    /// Strip EXIF/GPS and other metadata from the new converted files.
    var stripMetadata: Bool = false
    /// Preserve original filename on the new file (change extension only).
    var keepOriginalName: Bool = true
    /// After a successful convert, move the original into the dated archive folder.
    var archiveOriginals: Bool = true

    /// Folder name for originals: "Converted on 2026-07-22 at 17-45-30"
    static func convertedFolderName(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH-mm-ss"
        return "Converted on \(formatter.string(from: date))"
    }
}
