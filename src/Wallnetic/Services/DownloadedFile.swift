import Foundation

/// Turns a finished download into the video to import (#369): the download
/// itself, the video inside a ZIP, or a decrypted `.mlw` file. The in-app
/// browser and Discover both use it, so they decide and fail the same way.
///
/// Names inside an archive are data. They are compared, and never choose
/// where anything is written.
enum DownloadedFile {
    /// What a ZIP holds, as far as importing it goes.
    enum ArchiveContent: Equatable {
        /// A mylivewallpapers `.mlw` file.
        case mlw(ZIPReader.Entry)
        /// A video file, imported as it is.
        case video(ZIPReader.Entry)
        /// A Wallpaper Engine scene, web page or application.
        case wallpaperEngineItem
        case noVideo
    }

    enum ImportError: LocalizedError, Equatable {
        case wallpaperEngineItem
        case noVideoInArchive
        case unreadableArchive

        var errorDescription: String? {
            switch self {
            case .wallpaperEngineItem:
                return String(localized: "This download is a Wallpaper Engine item that is not a video, such as a scene or a web wallpaper. Wallnetic plays video wallpapers.")
            case .noVideoInArchive:
                return String(localized: "This ZIP archive has no video that Wallnetic can play.")
            case .unreadableArchive:
                return String(localized: "The video in this ZIP archive could not be read.")
            }
        }
    }

    /// The video formats taken out of an archive. The library plays these.
    static let archiveVideoExtensions: Set<String> = ["mp4", "mov", "m4v"]
    /// `project.json` of a Wallpaper Engine item is small; a larger one is not read.
    static let maximumProjectFileSize = 1024 * 1024
    private static let wallpaperEngineTypes: Set<String> = ["scene", "web", "application", "video", "preset"]

    /// The file to import for a download saved at `localURL`: that file when
    /// it is a video already, otherwise a new temporary file with the video
    /// it holds.
    static func importableVideo(at localURL: URL) throws -> URL {
        let header = Self.header(of: localURL)
        let pathExtension = localURL.pathExtension.lowercased()
        if header.starts(with: [0x50, 0x4b, 0x03, 0x04]) || pathExtension == "zip" {
            // Mapped, so a large archive is not copied into memory to be listed.
            let archive = try Data(contentsOf: localURL, options: .mappedIfSafe)
            let video = try video(inArchive: archive)
            return try write(video.data, pathExtension: video.pathExtension)
        }
        if header.starts(with: Data("MLW.VIDEO".utf8)) || header.starts(with: Data("MLW.DEPTH".utf8))
            || pathExtension == "mlw" {
            return try write(MLWDecryptor.decrypt(data: Data(contentsOf: localURL)), pathExtension: "mp4")
        }
        return localURL
    }

    /// The video of a ZIP and the extension to save it with.
    static func video(inArchive archive: Data) throws -> (data: Data, pathExtension: String) {
        switch content(ofArchive: archive) {
        case .mlw(let entry):
            guard let container = ZIPReader.extract(entry, from: archive) else { throw ImportError.unreadableArchive }
            return (try MLWDecryptor.decrypt(data: container), "mp4")
        case .video(let entry):
            guard let video = ZIPReader.extract(entry, from: archive) else { throw ImportError.unreadableArchive }
            return (video, pathExtension(of: entry.name))
        case .wallpaperEngineItem:
            throw ImportError.wallpaperEngineItem
        case .noVideo:
            throw ImportError.noVideoInArchive
        }
    }

    static func content(ofArchive archive: Data) -> ArchiveContent {
        // Folders, and the resource forks macOS adds beside every file.
        let files = ZIPReader.entries(in: archive).filter { entry in
            !entry.name.hasSuffix("/") && !entry.name.hasPrefix("__MACOSX/") && !lastComponent(of: entry.name).hasPrefix("._")
        }
        if let mlw = files.first(where: { pathExtension(of: $0.name) == "mlw" }) { return .mlw(mlw) }

        let videos = files.filter { archiveVideoExtensions.contains(pathExtension(of: $0.name)) }
        if let project = files.first(where: { lastComponent(of: $0.name).lowercased() == "project.json" }) {
            switch wallpaperEngineProject(project, in: archive) {
            case .video(let file):
                // The item's own video, beside its project file. Its preview
                // clip is not the wallpaper.
                let folder = String(project.name.dropLast(lastComponent(of: project.name).count))
                if let video = videos.first(where: { $0.name == folder + file }) { return .video(video) }
                return .noVideo
            case .other:
                return .wallpaperEngineItem
            case .notAnItem:
                break
            }
        }
        if files.contains(where: { lastComponent(of: $0.name).lowercased() == "scene.pkg" }) { return .wallpaperEngineItem }

        // The largest video is the wallpaper; a smaller one beside it is a preview.
        if let video = videos.max(by: { $0.uncompressedSize < $1.uncompressedSize }) { return .video(video) }
        return .noVideo
    }

    private enum Project {
        case video(file: String)
        case other
        case notAnItem
    }

    /// What a `project.json` says, when it is a Wallpaper Engine item's.
    private static func wallpaperEngineProject(_ entry: ZIPReader.Entry, in archive: Data) -> Project {
        guard entry.uncompressedSize <= maximumProjectFileSize,
              let data = ZIPReader.extract(entry, from: archive),
              let project = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = (project["type"] as? String)?.lowercased(),
              wallpaperEngineTypes.contains(type) else { return .notAnItem }
        // A video item that does not name its file is read like any other ZIP.
        if type == "video" { return (project["file"] as? String).map { .video(file: $0) } ?? .notAnItem }
        return .other
    }

    private static func lastComponent(of name: String) -> Substring {
        name.split(separator: "/", omittingEmptySubsequences: true).last ?? ""
    }

    private static func pathExtension(of name: String) -> String {
        let component = lastComponent(of: name)
        guard let dot = component.lastIndex(of: "."), dot != component.startIndex else { return "" }
        return component[component.index(after: dot)...].lowercased()
    }

    private static func header(of url: URL) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? handle.close() }
        return handle.readData(ofLength: 16)
    }

    /// A new temporary file. Its name is ours; `pathExtension` is "mp4" or
    /// one of `archiveVideoExtensions`.
    private static func write(_ data: Data, pathExtension: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(pathExtension)
        try data.write(to: url)
        return url
    }
}
