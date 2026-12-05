import XCTest
@testable import LocalMusicPlayer

@MainActor
final class LyricsCacheStoreTests: XCTestCase {
    func testSaveAndLookupByCanonicalIDAndTrackSignatureIncludingTranslation() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LyricsCacheTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LyricsCacheStore(directory: tempDir, persistsToDisk: true)
        let savedTrack = TrackSnapshot(
            id: "online-preview-netease-12345",
            title: "Hello",
            artist: "Adele",
            album: "25",
            duration: 295,
            sourceKind: .onlinePreview,
            sourceReference: "https://example.org/hello.mp3"
        )
        let lrc = "[00:05.00]Hello from the other side"
        let tlrc = "[00:05.00]你好，来自彼岸的我"
        _ = try store.save(primary: lrc, translated: tlrc, for: savedTrack)

        // Reload fresh store from disk to verify real persistence.
        let reloaded = LyricsCacheStore(directory: tempDir, persistsToDisk: true)
        let byID = reloaded.cachedLyrics(for: savedTrack)
        XCTAssertEqual(byID?.primary, lrc)
        XCTAssertEqual(byID?.translated, tlrc)

        let equivalentLocal = TrackSnapshot(
            id: "local-hash-999",
            title: "Hello",
            artist: "Adele",
            album: "",
            duration: 295,
            sourceKind: .importedFile,
            sourceReference: "/tmp/hello.mp3"
        )
        let bySignature = reloaded.cachedLyrics(for: equivalentLocal)
        XCTAssertEqual(bySignature?.primary, lrc)
        XCTAssertEqual(bySignature?.translated, tlrc)
    }

    func testNegativeCacheRespectsTTLAndNetEaseIDExtraction() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LyricsCacheNegTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LyricsCacheStore(directory: tempDir, persistsToDisk: true, negativeTTL: 3600)
        let instrumental = TrackSnapshot(
            id: "inst-1",
            title: "No Lyrics Track",
            artist: "Composer",
            album: "",
            duration: 180,
            sourceKind: .importedFile,
            sourceReference: "/tmp/inst.mp3"
        )
        let t0 = Date(timeIntervalSince1970: 10_000)
        store.markNotFound(for: instrumental, now: t0)
        XCTAssertTrue(store.isRecentlyNotFound(for: instrumental, now: t0.addingTimeInterval(600)))
        XCTAssertFalse(store.isRecentlyNotFound(for: instrumental, now: t0.addingTimeInterval(4000)))

        XCTAssertEqual(OnlineMusicResources.extractNetEaseSongID(from: "online-preview-netease-186016"), "186016")
        XCTAssertEqual(OnlineMusicResources.extractNetEaseSongID(from: "netease-186016"), "186016")
        XCTAssertNil(OnlineMusicResources.extractNetEaseSongID(from: "qq-abc123"))
    }

    func testMergeBilingualLRCAlignsTimestamps() {
        let primary = LRCParser.parse("[00:10.00]First line\n[00:15.00]Second line")
        let translation = LRCParser.parse("[00:10.12]第一句\n[00:15.00]第二句")
        let merged = LRCParser.merge(primary: primary, translation: translation)
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0].translation, "第一句")
        XCTAssertEqual(merged[1].translation, "第二句")
    }
}
