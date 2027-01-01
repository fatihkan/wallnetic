import XCTest
@testable import Wallnetic

/// The framing store uses fresh preferences for every test.
final class WallpaperFramingStoreTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    private let a = URL(fileURLWithPath: "/tmp/framing-a.mp4")
    private let b = URL(fileURLWithPath: "/tmp/framing-b.mp4")
    private let framing = WallpaperFraming(zoom: 2, anchorX: 0.25, anchorY: 0.75)

    override func setUpWithError() throws {
        suite = "WallpaperFramingStoreTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testAFramingBelongsToOneWallpaperAndSurvivesRelaunch() {
        let store = WallpaperFramingStore(defaults: defaults)
        XCTAssertEqual(store.framing(for: a), .standard)
        store.setFraming(framing, for: a)
        XCTAssertEqual(store.framing(for: a), framing)
        XCTAssertEqual(store.framing(for: b), .standard)
        XCTAssertEqual(WallpaperFramingStore(defaults: defaults).framing(for: a), framing)
    }

    func testGoingBackToTheDefaultStoresNothing() {
        let store = WallpaperFramingStore(defaults: defaults)
        store.setFraming(framing, for: a)
        store.setFraming(WallpaperFraming(), for: a)
        XCTAssertTrue(store.framings.isEmpty)
        XCTAssertTrue(WallpaperFramingStore(defaults: defaults).framings.isEmpty)
    }

    func testRemovedLibraryItemsLoseTheirFraming() {
        let store = WallpaperFramingStore(defaults: defaults)
        store.setFraming(framing, for: a)
        store.setFraming(framing, for: b)
        store.removeFramings(for: [a])
        XCTAssertEqual(store.framing(for: a), .standard)
        XCTAssertEqual(WallpaperFramingStore(defaults: defaults).framings, [b.standardizedFileURL.path: framing])
    }

    func testAPathIsMatchedInItsStandardizedForm() {
        let store = WallpaperFramingStore(defaults: defaults)
        store.setFraming(framing, for: URL(fileURLWithPath: "/tmp/x/../framing-a.mp4"))
        XCTAssertEqual(store.framing(for: a), framing)
    }

    func testUnreadableDataStartsEmptyAndCanBeReplaced() {
        defaults.set(Data("not json".utf8), forKey: WallpaperFramingStore.key)
        let store = WallpaperFramingStore(defaults: defaults)
        XCTAssertTrue(store.framings.isEmpty)
        store.setFraming(framing, for: a)
        XCTAssertEqual(WallpaperFramingStore(defaults: defaults).framing(for: a), framing)
    }

    func testOneDamagedEntryDoesNotLoseTheOthers() {
        let json = #"{"/v/good.mp4":{"zoom":2,"anchorX":0.25,"anchorY":0.75},"/v/bad.mp4":"x","/v/far.mp4":{"zoom":99}}"#
        defaults.set(Data(json.utf8), forKey: WallpaperFramingStore.key)
        XCTAssertEqual(WallpaperFramingStore(defaults: defaults).framings,
                       ["/v/good.mp4": framing, "/v/far.mp4": WallpaperFraming(zoom: 3)])
    }
}
