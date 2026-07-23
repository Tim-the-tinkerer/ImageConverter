import Foundation
import AppKit
import Combine

@MainActor
final class ConverterModel: ObservableObject {
    @Published var jobs: [ConversionJob] = []
    @Published var settings = ConversionSettings()
    @Published var isConverting = false
    @Published var statusMessage = "Drop images or folders to convert"
    /// Last archive folder that received original (old) files.
    @Published var lastArchiveFolder: URL?
    @Published var overallProgress: Double = 0

    private let engine = ImageConversionEngine()
    private var convertTask: Task<Void, Never>?

    // MARK: - Queue

    func addURLs(_ urls: [URL]) {
        var seen = Set(jobs.map { $0.sourceURL.standardizedFileURL.path })
        var added = 0

        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                addDirectory(url, seen: &seen, added: &added)
                continue
            }
            let standardized = url.standardizedFileURL
            guard seen.insert(standardized.path).inserted else { continue }
            guard ImageInputSupport.isSupported(url: standardized) else { continue }
            jobs.append(ConversionJob(sourceURL: standardized))
            added += 1
        }

        if added > 0 {
            statusMessage = "Added \(added) image\(added == 1 ? "" : "s")"
        }
    }

    private func addDirectory(_ dir: URL, seen: inout Set<String>, added: inout Int) {
        guard let enumerator = FileManager.default.enumerator(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var urls: [URL] = []
        for case let fileURL as URL in enumerator {
            if ImageInputSupport.isSupported(url: fileURL) {
                urls.append(fileURL)
            }
        }
        urls.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }

        for url in urls {
            let standardized = url.standardizedFileURL
            guard seen.insert(standardized.path).inserted else { continue }
            jobs.append(ConversionJob(sourceURL: standardized))
            added += 1
        }
    }

    func openFilePanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        panel.message = "Choose images or folders to convert"
        panel.prompt = "Add"
        if panel.runModal() == .OK {
            addURLs(panel.urls)
        }
    }

    func chooseCustomArchiveFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.message = "Choose where to create the folder for original files"
        panel.prompt = "Select"
        if panel.runModal() == .OK, let url = panel.url {
            settings.customArchiveFolder = url
            settings.archiveLocation = .custom
        }
    }

    func removeJobs(ids: Set<UUID>) {
        guard !isConverting else { return }
        jobs.removeAll { ids.contains($0.id) }
    }

    func removeAll() {
        guard !isConverting else { return }
        jobs.removeAll()
        statusMessage = "Queue cleared"
        lastArchiveFolder = nil
        overallProgress = 0
    }

    func clearFinished() {
        jobs.removeAll { $0.status.isFinished }
    }

    // MARK: - Convert

    func startConversion() {
        guard !isConverting, !jobs.isEmpty else { return }

        let pending = jobs.filter {
            switch $0.status {
            case .pending, .failed, .cancelled: return true
            default: return false
            }
        }
        guard !pending.isEmpty else {
            statusMessage = "Nothing left to convert"
            return
        }

        isConverting = true
        overallProgress = 0
        statusMessage = "Converting…"

        let snapshot = settings
        let jobsToRun = pending
        let archiveFolderName = ConversionSettings.convertedFolderName()
        // Cache of base path → created archive folder (one timestamped folder per base).
        var archiveFolders: [String: URL] = [:]

        convertTask = Task { @MainActor in
            defer {
                isConverting = false
                convertTask = nil
            }

            var succeeded = 0
            var failed = 0
            var archived = 0
            let total = jobsToRun.count
            var firstArchive: URL?

            for (index, job) in jobsToRun.enumerated() {
                if Task.isCancelled {
                    job.status = .cancelled
                    continue
                }

                job.status = .converting
                job.progress = 0.1
                statusMessage = "Converting \(index + 1) of \(total)…"

                let source = job.sourceURL
                let parent = source.deletingLastPathComponent()
                let destName = outputFileName(for: job, settings: snapshot)
                // New converted file stays next to the original (may collide with source if same extension).
                let destURL = uniqueURL(in: parent, preferredName: destName, excluding: source)
                let collidesWithSource = source.standardizedFileURL.path == destURL.standardizedFileURL.path

                do {
                    // Resolve archive folder first when we need to move the original aside
                    // before writing the new file onto the same path.
                    var archiveFolder: URL?
                    if snapshot.archiveOriginals {
                        let archiveBase = try resolveArchiveBase(
                            settings: snapshot,
                            sourceParent: parent,
                            jobs: jobsToRun
                        )
                        let archiveKey = archiveBase.standardizedFileURL.path
                        if let existing = archiveFolders[archiveKey] {
                            archiveFolder = existing
                        } else {
                            let created = try createArchiveFolder(named: archiveFolderName, in: archiveBase)
                            archiveFolders[archiveKey] = created
                            archiveFolder = created
                            if firstArchive == nil { firstArchive = created }
                        }
                    }

                    let engine = self.engine
                    let wroteURL = try await Task.detached(priority: .userInitiated) {
                        try Self.writeConverted(
                            engine: engine,
                            source: source,
                            destURL: destURL,
                            collidesWithSource: collidesWithSource,
                            archiveFolder: archiveFolder,
                            settings: snapshot
                        )
                    }.value

                    if snapshot.archiveOriginals { archived += 1 }

                    job.progress = 1
                    job.outputURL = wroteURL
                    job.status = .succeeded
                    succeeded += 1
                } catch {
                    job.status = .failed(error.localizedDescription)
                    failed += 1
                }

                overallProgress = Double(index + 1) / Double(total)
            }

            lastArchiveFolder = firstArchive ?? archiveFolders.values.first

            if Task.isCancelled {
                statusMessage = "Cancelled — \(succeeded) converted"
            } else if failed == 0 {
                if snapshot.archiveOriginals, archived > 0 {
                    let folderLabel = lastArchiveFolder?.lastPathComponent ?? "archive"
                    statusMessage = "Done — \(succeeded) converted; originals → \(folderLabel)"
                } else {
                    statusMessage = "Done — \(succeeded) image\(succeeded == 1 ? "" : "s") converted"
                }
            } else {
                statusMessage = "Finished — \(succeeded) ok, \(failed) failed"
            }
        }
    }

    /// Write the new converted image next to the source, then archive the original when requested.
    nonisolated private static func writeConverted(
        engine: ImageConversionEngine,
        source: URL,
        destURL: URL,
        collidesWithSource: Bool,
        archiveFolder: URL?,
        settings: ConversionSettings
    ) throws -> URL {
        let fm = FileManager.default

        if collidesWithSource {
            // Same path (e.g. JPEG → JPEG): write temp, archive original, move temp into place.
            let temp = source.deletingLastPathComponent()
                .appendingPathComponent(".\(UUID().uuidString).\(settings.outputFormat.fileExtension)")
            try engine.convert(sourceURL: source, outputURL: temp, settings: settings)

            if let archiveFolder {
                let archivedURL = Self.uniqueURLStatic(
                    in: archiveFolder,
                    preferredName: source.lastPathComponent
                )
                try fm.moveItem(at: source, to: archivedURL)
            } else if fm.fileExists(atPath: source.path) {
                try fm.removeItem(at: source)
            }

            try fm.moveItem(at: temp, to: destURL)
            return destURL
        }

        // Different extension/name: write new file, then move original into archive.
        try engine.convert(sourceURL: source, outputURL: destURL, settings: settings)

        if let archiveFolder, fm.fileExists(atPath: source.path) {
            let archivedURL = Self.uniqueURLStatic(
                in: archiveFolder,
                preferredName: source.lastPathComponent
            )
            try fm.moveItem(at: source, to: archivedURL)
        }

        return destURL
    }

    nonisolated private static func uniqueURLStatic(in folder: URL, preferredName: String) -> URL {
        let preferred = folder.appendingPathComponent(preferredName)
        if !FileManager.default.fileExists(atPath: preferred.path) {
            return preferred
        }
        let name = (preferredName as NSString).deletingPathExtension
        let ext = (preferredName as NSString).pathExtension
        var n = 2
        while true {
            let candidate = ext.isEmpty ? "\(name) (\(n))" : "\(name) (\(n)).\(ext)"
            let url = folder.appendingPathComponent(candidate)
            if !FileManager.default.fileExists(atPath: url.path) {
                return url
            }
            n += 1
        }
    }

    func cancelConversion() {
        convertTask?.cancel()
        statusMessage = "Cancelling…"
    }

    func revealLastArchiveFolder() {
        guard let folder = lastArchiveFolder else { return }
        NSWorkspace.shared.open(folder)
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Archive folder for originals

    /// Creates a folder named like "Converted on 2026-07-22 at 17-45-30"
    private func createArchiveFolder(named name: String, in base: URL) throws -> URL {
        var folder = base.appendingPathComponent(name, isDirectory: true)
        var suffix = 2
        while FileManager.default.fileExists(atPath: folder.path) {
            // Reuse existing folder from this same batch if we already created it
            // (create is only called once per base via cache). Collision = prior run.
            folder = base.appendingPathComponent("\(name) (\(suffix))", isDirectory: true)
            suffix += 1
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func resolveArchiveBase(
        settings: ConversionSettings,
        sourceParent: URL,
        jobs: [ConversionJob]
    ) throws -> URL {
        switch settings.archiveLocation {
        case .desktop:
            return FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Desktop", isDirectory: true)
        case .custom:
            if let custom = settings.customArchiveFolder {
                return custom
            }
            fallthrough
        case .besideSources:
            // Keep originals archived next to where they lived.
            return sourceParent
        }
    }

    private func outputFileName(for job: ConversionJob, settings: ConversionSettings) -> String {
        let base: String
        if settings.keepOriginalName {
            base = job.sourceURL.deletingPathExtension().lastPathComponent
        } else {
            base = job.sourceURL.deletingPathExtension().lastPathComponent + "_converted"
        }
        return "\(base).\(settings.outputFormat.fileExtension)"
    }

    /// Prefer `preferredName` in `folder`, skipping `excluding` (e.g. the source file itself).
    private func uniqueURL(in folder: URL, preferredName: String, excluding: URL?) -> URL {
        let excludePath = excluding?.standardizedFileURL.path
        func isUsable(_ url: URL) -> Bool {
            let path = url.standardizedFileURL.path
            if let excludePath, path == excludePath { return true } // allowed: same as source when overwriting
            return !FileManager.default.fileExists(atPath: path)
        }

        let preferred = folder.appendingPathComponent(preferredName)
        if isUsable(preferred) { return preferred }

        let name = (preferredName as NSString).deletingPathExtension
        let ext = (preferredName as NSString).pathExtension
        var n = 2
        while true {
            let candidate = ext.isEmpty ? "\(name) (\(n))" : "\(name) (\(n)).\(ext)"
            let url = folder.appendingPathComponent(candidate)
            if isUsable(url) { return url }
            n += 1
        }
    }
}
