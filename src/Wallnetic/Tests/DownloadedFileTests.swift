import XCTest
@testable import Wallnetic

/// What a downloaded ZIP becomes (#369). Every archive is built here.
final class DownloadedFileTests: XCTestCase {
    private let wallpaper = Data(repeating: 0x57, count: 4096)
    private let preview = Data(repeating: 0x50, count: 64)

    // MARK: - What the archive holds

    func testAVideoInAZIPIsImportedWithItsOwnExtension() throws {
        let archive = zip([("clips/Sunset.MOV", wallpaper)])
        let video = try DownloadedFile.video(inArchive: archive)
        XCTAssertEqual(video.data, wallpaper)
        XCTAssertEqual(video.pathExtension, "mov")
    }

    func testTheLargestVideoIsTheWallpaperAndTheSmallOneItsPreview() throws {
        let archive = zip([("preview.mp4", preview), ("wallpaper.mp4", wallpaper), ("readme.txt", Data("hello".utf8))])
        XCTAssertEqual(try DownloadedFile.video(inArchive: archive).data, wallpaper)
    }

    func testAWallpaperEngineSceneIsNamedAndItsPreviewIsNotImported() {
        let project = Data(#"{"file": "scene.json", "type": "Scene", "title": "Peeking"}"#.utf8)
        let archive = zip([("scene.pkg", wallpaper), ("project.json", project), ("preview.mp4", preview),
                           ("thumbnail.jpg", Data([0xff, 0xd8]))])
        XCTAssertEqual(DownloadedFile.content(ofArchive: archive), .wallpaperEngineItem)
        XCTAssertThrowsError(try DownloadedFile.video(inArchive: archive)) { error in
            XCTAssertEqual(error as? DownloadedFile.ImportError, .wallpaperEngineItem)
        }
    }

    func testWebAndApplicationItemsAndAScenePackageWithoutAProjectFileAreNamedToo() {
        for type in ["web", "application", "preset"] {
            let project = Data(#"{"type": "\#(type)", "file": "index.html"}"#.utf8)
            XCTAssertEqual(DownloadedFile.content(ofArchive: zip([("item/project.json", project), ("item/index.html", preview)])),
                           .wallpaperEngineItem, type)
        }
        XCTAssertEqual(DownloadedFile.content(ofArchive: zip([("scene.pkg", wallpaper), ("preview.mp4", preview)])),
                       .wallpaperEngineItem)
    }

    func testAWallpaperEngineVideoItemImportsItsVideoNotItsPreview() throws {
        let project = Data(#"{"type": "video", "file": "loop.mp4"}"#.utf8)
        // The preview is the larger file here: the project file decides.
        let archive = zip([("item/project.json", project), ("item/preview.mp4", wallpaper + wallpaper),
                           ("item/loop.mp4", wallpaper)])
        XCTAssertEqual(try DownloadedFile.video(inArchive: archive).data, wallpaper)
    }

    func testAVideoItemWhoseVideoCannotBePlayedHasNoVideo() {
        let project = Data(#"{"type": "video", "file": "loop.webm"}"#.utf8)
        let archive = zip([("project.json", project), ("loop.webm", wallpaper), ("preview.mp4", preview)])
        XCTAssertEqual(DownloadedFile.content(ofArchive: archive), .noVideo)
    }

    func testAProjectFileOfSomethingElseDoesNotMakeAWallpaperEngineItem() throws {
        let unrelated = Data(#"{"name": "site", "type": "module"}"#.utf8)
        let unreadable = Data("not json".utf8)
        for project in [unrelated, unreadable] {
            let archive = zip([("project.json", project), ("video.m4v", wallpaper)])
            XCTAssertEqual(try DownloadedFile.video(inArchive: archive).data, wallpaper)
        }
    }

    func testAZIPWithoutAVideoSaysSo() {
        for archive in [zip([("notes.txt", Data("hello".utf8)), ("clip.webm", wallpaper)]), zip([]), Data(),
                        Data([0x50, 0x4b, 0x03, 0x04, 0x00])] {
            XCTAssertThrowsError(try DownloadedFile.video(inArchive: archive)) { error in
                XCTAssertEqual(error as? DownloadedFile.ImportError, .noVideoInArchive)
            }
        }
    }

    func testFoldersAndResourceForksAreNotVideos() {
        let archive = zip([("clips.mp4/", Data()), ("__MACOSX/clips/._video.mp4", wallpaper), ("clips/._video.mp4", wallpaper)])
        XCTAssertEqual(DownloadedFile.content(ofArchive: archive), .noVideo)
    }

    func testAnMLWFileWinsAndADamagedOneIsUnreadable() {
        // Not a real container: found as .mlw, then rejected by the decryptor.
        let archive = zip([("video.mp4", wallpaper), ("clip.mlw", Data(repeating: 1, count: 128))])
        guard case .mlw = DownloadedFile.content(ofArchive: archive) else { return XCTFail("Expected the .mlw file") }
        XCTAssertThrowsError(try DownloadedFile.video(inArchive: archive))
        XCTAssertThrowsError(try DownloadedFile.video(inArchive: zip([("clip.mlw", Data())]))) { error in
            XCTAssertEqual(error as? DownloadedFile.ImportError, .unreadableArchive)
        }
    }

    // MARK: - Reading the archive

    func testSizesThatAreOnlyInTheCentralDirectoryAreRead() throws {
        // Written as a stream: the local headers carry no sizes.
        let archive = zip([("notes.txt", Data("first".utf8)), ("wallpaper.mp4", wallpaper)], streamed: true)
        let entries = ZIPReader.entries(in: archive)
        XCTAssertEqual(entries.map(\.name), ["notes.txt", "wallpaper.mp4"])
        XCTAssertEqual(entries.map(\.uncompressedSize), [5, wallpaper.count])
        XCTAssertEqual(try DownloadedFile.video(inArchive: archive).data, wallpaper)
    }

    func testAnEntryThatPointsOutsideTheArchiveIsNotRead() {
        var archive = zip([("wallpaper.mp4", wallpaper)])
        // The local header offset in the central directory, 42 bytes into its header.
        let central = archive.count - 22 - (46 + "wallpaper.mp4".utf8.count)
        archive.replaceSubrange(central + 42..<central + 46, with: [0xff, 0xff, 0xff, 0x7f])
        XCTAssertThrowsError(try DownloadedFile.video(inArchive: archive)) { error in
            XCTAssertEqual(error as? DownloadedFile.ImportError, .unreadableArchive)
        }
    }

    func testAVideoOverTheExtractionLimitIsNotRead() {
        var archive = zip([("wallpaper.mp4", wallpaper)])
        let central = archive.count - 22 - (46 + "wallpaper.mp4".utf8.count)
        let tooLarge = littleEndian(UInt32(ZIPReader.maximumExtractedSize + 1))
        archive.replaceSubrange(central + 24..<central + 28, with: tooLarge)
        XCTAssertThrowsError(try DownloadedFile.video(inArchive: archive)) { error in
            XCTAssertEqual(error as? DownloadedFile.ImportError, .unreadableArchive)
        }
    }

    // MARK: - Files

    func testADownloadedZIPBecomesANewTemporaryVideoAndAVideoStaysItself() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        // A name from the archive must not choose where the video is written.
        let download = folder.appendingPathComponent("download.zip")
        try zip([("../../escape.mp4", wallpaper)]).write(to: download)
        let video = try DownloadedFile.importableVideo(at: download)
        defer { try? FileManager.default.removeItem(at: video) }
        XCTAssertEqual(try Data(contentsOf: video), wallpaper)
        XCTAssertEqual(video.pathExtension, "mp4")
        XCTAssertEqual(video.deletingLastPathComponent().standardizedFileURL.path,
                       FileManager.default.temporaryDirectory.standardizedFileURL.path)
        XCTAssertNotNil(UUID(uuidString: video.deletingPathExtension().lastPathComponent))

        // Found by its first bytes, whatever the file is called.
        let unnamed = folder.appendingPathComponent("download.mp4")
        try zip([("scene.pkg", wallpaper)]).write(to: unnamed)
        XCTAssertThrowsError(try DownloadedFile.importableVideo(at: unnamed)) { error in
            XCTAssertEqual(error as? DownloadedFile.ImportError, .wallpaperEngineItem)
        }

        let plain = folder.appendingPathComponent("video.mp4")
        try wallpaper.write(to: plain)
        XCTAssertEqual(try DownloadedFile.importableVideo(at: plain), plain)
    }

    func testEveryFailureHasAMessage() {
        for error in [DownloadedFile.ImportError.wallpaperEngineItem, .noVideoInArchive, .unreadableArchive] {
            XCTAssertFalse((error.errorDescription ?? "").isEmpty)
        }
        XCTAssertFalse(DownloadedFile.ImportError.wallpaperEngineItem.localizedDescription.contains(".mlw"))
    }

    // MARK: - Building archives

    /// A ZIP of stored files with a central directory. `streamed` leaves the
    /// sizes out of the local headers and puts them in a data descriptor
    /// after each file, as a writer that cannot seek does.
    private func zip(_ files: [(name: String, data: Data)], streamed: Bool = false) -> Data {
        var archive = Data()
        var central = Data()
        for file in files {
            let name = Data(file.name.utf8)
            let size = littleEndian(UInt32(file.data.count))
            let offset = littleEndian(UInt32(archive.count))
            let flags: [UInt8] = streamed ? [0x08, 0x00] : [0x00, 0x00]
            // Signature, version needed, flags, method (stored), time, date, checksum.
            archive += Data([0x50, 0x4b, 0x03, 0x04, 20, 0]) + Data(flags) + Data(repeating: 0, count: 10)
            archive += streamed ? Data(repeating: 0, count: 8) : size + size
            archive += littleEndian(UInt16(name.count)) + Data([0, 0]) + name + file.data
            if streamed {
                archive += Data([0x50, 0x4b, 0x07, 0x08, 0, 0, 0, 0]) + size + size
            }
            // Signature, version made by, version needed, flags, method, time, date, checksum.
            central += Data([0x50, 0x4b, 0x01, 0x02, 20, 0, 20, 0]) + Data(flags) + Data(repeating: 0, count: 10)
            central += size + size + littleEndian(UInt16(name.count))
            // Extra and comment lengths, disk, internal and external attributes.
            central += Data(repeating: 0, count: 12) + offset + name
        }
        let directoryOffset = littleEndian(UInt32(archive.count))
        let count = littleEndian(UInt16(files.count))
        archive += central
        archive += Data([0x50, 0x4b, 0x05, 0x06, 0, 0, 0, 0]) + count + count
        archive += littleEndian(UInt32(central.count)) + directoryOffset + Data([0, 0])
        return archive
    }

    private func littleEndian<Value: FixedWidthInteger>(_ value: Value) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }
}
