import Foundation
import AppKit
import ImageIO

enum JobStatus: Equatable {
    case pending
    case converting
    case succeeded
    case failed(String)
    case cancelled

    var label: String {
        switch self {
        case .pending: return "Ready"
        case .converting: return "Converting…"
        case .succeeded: return "Done"
        case .failed(let msg): return "Failed: \(msg)"
        case .cancelled: return "Cancelled"
        }
    }

    var isFinished: Bool {
        switch self {
        case .succeeded, .failed, .cancelled: return true
        default: return false
        }
    }
}

@MainActor
final class ConversionJob: Identifiable, ObservableObject {
    let id = UUID()
    let sourceURL: URL
    @Published var status: JobStatus = .pending
    @Published var progress: Double = 0
    @Published var outputURL: URL?
    @Published var pixelWidth: Int?
    @Published var pixelHeight: Int?
    @Published var fileSizeBytes: Int64?

    var fileName: String { sourceURL.lastPathComponent }

    var dimensionsLabel: String {
        guard let w = pixelWidth, let h = pixelHeight else { return "—" }
        return "\(w) × \(h)"
    }

    var fileSizeLabel: String {
        guard let bytes = fileSizeBytes else { return "—" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    init(sourceURL: URL) {
        self.sourceURL = sourceURL
        loadMetadata()
    }

    private func loadMetadata() {
        if let values = try? sourceURL.resourceValues(forKeys: [.fileSizeKey]),
           let size = values.fileSize {
            fileSizeBytes = Int64(size)
        }

        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return }

        if let w = props[kCGImagePropertyPixelWidth] as? Int {
            pixelWidth = w
        }
        if let h = props[kCGImagePropertyPixelHeight] as? Int {
            pixelHeight = h
        }
    }
}
