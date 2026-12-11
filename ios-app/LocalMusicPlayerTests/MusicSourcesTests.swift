import XCTest
@testable import LocalMusicPlayer

@MainActor
final class MusicSourcesTests: XCTestCase {
    override func tearDown() {
        StreamAuthRegistry.shared.removeAll()
        super.tearDown()
    }

    func testOpenSubsonicBuildsSaltedMD5URLAndDecodesSongs() throws {
        let config = MusicSourceConfig(
            kind: .navidrome,
            serverURL: "https://music.example.com/",
            username: "alice",
            password: "secret",
            isEnabled: true
        )
        let builtURL = try XCTUnwrap(
            OpenSubsonicClient.endpointURL(config: config, endpoint: "ping.view", salt: "abc123")
        )
        let items = try XCTUnwrap(URLComponents(url: builtURL, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.first(where: { $0.name == "u" })?.value, "alice")
        XCTAssertEqual(items.first(where: { $0.name == "s" })?.value, "abc123")
        XCTAssertEqual(items.first(where: { $0.name == "t" })?.value, OpenSubsonicClient.md5Hex("secretabc123"))

        let json = Data(#"{"subsonic-response":{"status":"ok","randomSongs":{"song":[{"id":"s1","title":"Nocturne","artist":"Chopin","coverArt":"c1"}]}}}"#.utf8)
        let songs = try OpenSubsonicClient.decodeSongs(json, config: config, isSearch: false)
        let song = try XCTUnwrap(songs.first)
        XCTAssertEqual(song.id, "navidrome-s1")
        XCTAssertEqual(song.title, "Nocturne")
        XCTAssertEqual(song.artist, "Chopin")
        XCTAssertFalse(song.isShortPreview)
        XCTAssertNotNil(song.artworkURL)
    }

    func testWebDAVPropfindParsesAudioFilesAndSubdirectoriesOnly() {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:multistatus xmlns:d="DAV:">
          <d:response>
            <d:href>/dav/Music/</d:href>
            <d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat>
          </d:response>
          <d:response>
            <d:href>/dav/Music/Albums/</d:href>
            <d:propstat><d:prop><d:displayname>Albums</d:displayname><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat>
          </d:response>
          <d:response>
            <d:href>/dav/Music/01%20Sky.flac</d:href>
            <d:propstat><d:prop><d:displayname>01 Sky.flac</d:displayname><d:getcontenttype>audio/flac</d:getcontenttype></d:prop></d:propstat>
          </d:response>
          <d:response>
            <d:href>/dav/Music/readme.txt</d:href>
            <d:propstat><d:prop><d:displayname>readme.txt</d:displayname><d:getcontenttype>text/plain</d:getcontenttype></d:prop></d:propstat>
          </d:response>
        </d:multistatus>
        """
        let baseURL = URL(string: "http://192.168.1.50:5244/dav")!
        let parsed = WebDAVClient.parsePropfindXML(Data(xml.utf8), baseURL: baseURL, currentPath: "/Music")
        XCTAssertEqual(parsed.count, 2)
        XCTAssertTrue(parsed.contains(where: { $0.isFolder && $0.name == "Albums" }))
        XCTAssertTrue(parsed.contains(where: { !$0.isFolder && $0.name == "01 Sky" && $0.track?.audioURL.path == "/dav/Music/01 Sky.flac" }))
    }

    func testEmbyJellyfinAndGoogleDriveDecodeAudioItems() throws {
        let baseURL = URL(string: "http://192.168.1.20:8096")!
        let jellyfinJSON = Data(#"{"Items":[{"Id":"item-9","Name":"River","Artists":["Artist A"],"ImageTags":{"Primary":"tag1"}}]}"#.utf8)
        let jTracks = try EmbyJellyfinClient.decodeItems(jellyfinJSON, baseURL: baseURL, accessToken: "tok", provider: "Jellyfin")
        XCTAssertEqual(jTracks.count, 1)
        XCTAssertEqual(jTracks.first?.previewURL?.absoluteString, "http://192.168.1.20:8096/Audio/item-9/stream?static=true&api_key=tok")
        XCTAssertEqual(jTracks.first?.artworkURL?.absoluteString, "http://192.168.1.20:8096/Items/item-9/Images/Primary?maxWidth=500&api_key=tok")

        let driveJSON = Data(#"{"files":[{"id":"gd1","name":"Demo.flac","mimeType":"audio/flac"}]}"#.utf8)
        let dTracks = try GoogleDriveClient.decodeFiles(driveJSON)
        XCTAssertEqual(dTracks.first?.id, "gdrive-gd1")
        XCTAssertEqual(dTracks.first?.previewURL?.absoluteString, "https://www.googleapis.com/drive/v3/files/gd1?alt=media")
    }

    func testStreamAuthRegistryAndStorePersistence() {
        let suite = "MusicSourceStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = MusicSourceStore(defaults: defaults, usesKeychain: false, secretPrefix: "test.")
        XCTAssertFalse(store.isConnected(.webdav))

        let config = MusicSourceConfig(
            kind: .webdav,
            serverURL: "http://192.168.1.20:5244/dav",
            username: "u",
            password: "p",
            isEnabled: true
        )
        store.save(config)
        XCTAssertTrue(store.isConnected(.webdav))
        let headers = StreamAuthRegistry.shared.headers(for: URL(string: "http://192.168.1.20:5244/dav/song.flac")!)
        XCTAssertEqual(headers?["Authorization"], "Basic " + Data("u:p".utf8).base64EncodedString())

        let reloaded = MusicSourceStore(defaults: defaults, usesKeychain: false, secretPrefix: "test.")
        XCTAssertTrue(reloaded.isConnected(.webdav))
        XCTAssertEqual(reloaded.config(for: .webdav).password, "p")

        let fnDevice = LANDiscoveryService.makeDevice(name: "fnOS-NAS", type: "_webdav._tcp")
        XCTAssertEqual(fnDevice.suggestedKind, .fnos)
    }

    func testAppleMusicPreviewCatalogTrackFallback() throws {
        let previewURL = URL(string: "https://audio-ssl.itunes.apple.com/preview.m4a")!
        let artURL = URL(string: "https://is1-ssl.mzstatic.com/art.jpg")!
        let track = try XCTUnwrap(
            AppleMusicSourceService.makePreviewCatalogTrack(
                id: "12345",
                title: "Sunny Day",
                artistName: "Jay Chou",
                artworkURL: artURL,
                previewURL: previewURL
            )
        )
        XCTAssertEqual(track.id, "apple-music-12345")
        XCTAssertEqual(track.provider, "Apple Music")
        XCTAssertEqual(track.audioURL, previewURL)
        XCTAssertEqual(track.artworkURL, artURL)
        XCTAssertTrue(track.isShortPreview)

        XCTAssertNil(
            AppleMusicSourceService.makePreviewCatalogTrack(
                id: "12345",
                title: "No Preview",
                artistName: "Artist",
                artworkURL: nil,
                previewURL: nil
            )
        )
    }

    func testGoogleDriveHiddenFromUI() {
        XCTAssertFalse(MusicSourceKind.googleDrive.isVisibleInUI)
        XCTAssertTrue(MusicSourceKind.appleMusic.isVisibleInUI)
        XCTAssertTrue(MusicSourceKind.webdav.isVisibleInUI)
    }

    func testCategorizedNASAndIndividualWebDAVCloudSources() {
        let visibleServers = MusicSourceKind.allCases.filter { $0.isVisibleInUI && $0.section == .musicServers }
        let visibleClouds = MusicSourceKind.allCases.filter { $0.isVisibleInUI && $0.section == .cloudDrives }
        let visibleStreaming = MusicSourceKind.allCases.filter { $0.isVisibleInUI && $0.section == .streaming }

        XCTAssertTrue(visibleServers.contains(.synology))
        XCTAssertTrue(visibleServers.contains(.zspace))
        XCTAssertTrue(visibleServers.contains(.ugreen))
        XCTAssertTrue(visibleServers.contains(.qnap))
        XCTAssertTrue(visibleClouds.contains(.alist))
        XCTAssertTrue(visibleClouds.contains(.jianguoyun))
        XCTAssertTrue(visibleClouds.contains(.pan123))
        XCTAssertTrue(visibleClouds.contains(.pikpak))
        XCTAssertTrue(visibleClouds.contains(.nextcloud))
        XCTAssertTrue(visibleClouds.contains(.webdav))
        XCTAssertEqual(visibleStreaming, [.appleMusic])
        XCTAssertEqual(MusicSourceKind.jianguoyun.defaultServerURL, "https://dav.jianguoyun.com/dav/")
        XCTAssertEqual(MusicSourceKind.jianguoyun.defaultProtocol, .webdav)
        XCTAssertEqual(MusicSourceKind.airsonic.defaultProtocol, .subsonic)
    }
}
