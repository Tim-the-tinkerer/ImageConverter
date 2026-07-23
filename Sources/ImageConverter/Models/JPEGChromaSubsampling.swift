import Foundation

/// JPEG chroma (color) subsampling mode.
///
/// Lower chroma resolution shrinks files; full 4:4:4 keeps the sharpest color edges
/// (text, graphics, saturated boundaries).
enum JPEGChromaSubsampling: String, CaseIterable, Identifiable, Codable {
    /// Let ImageIO choose (typically tied to quality).
    case automatic
    /// Full chroma resolution — best color detail, larger files.
    case yuv444
    /// Horizontal chroma half-resolution — good balance.
    case yuv422
    /// Horizontal and vertical chroma half-resolution — smallest files (common default).
    case yuv420

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .automatic: return "Automatic"
        case .yuv444: return "4:4:4 (best color)"
        case .yuv422: return "4:2:2"
        case .yuv420: return "4:2:0 (smallest)"
        }
    }

    var detail: String {
        switch self {
        case .automatic:
            return "ImageIO picks sampling from quality"
        case .yuv444:
            return "No chroma downsampling"
        case .yuv422:
            return "Half horizontal chroma"
        case .yuv420:
            return "Half horizontal & vertical chroma"
        }
    }

    /// Horizontal / vertical sampling factors for Y, Cb, Cr (JPEG SOF style).
    var samplingFactors: (yH: Int, yV: Int, cH: Int, cV: Int) {
        switch self {
        case .automatic, .yuv444:
            return (1, 1, 1, 1)
        case .yuv422:
            return (2, 1, 1, 1)
        case .yuv420:
            return (2, 2, 1, 1)
        }
    }
}
