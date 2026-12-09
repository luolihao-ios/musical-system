import XCTest
@testable import LocalMusicPlayer

final class OnlineCatalogTests: XCTestCase {
    func testQQOrdinaryJSONAndJSONPKeepTheSameSong() throws {
        let json = #"{"data":{"song":{"list":[{"songmid":"qq-id","songname":"晴天","singer":[{"name":"周杰伦"}]}]}}}"#
        for payload in [json, "MusicJsonCallback(" + json + ");\n"] {
            let songs = try OnlineCatalog.decodeQQTracks(Data(payload.utf8))
            XCTAssertEqual(songs.map(\.id), ["qq-qq-id"])
            XCTAssertEqual(songs.first?.title, "晴天")
        }
    }

    func testUSStorefrontWinsOverChineseDeviceRegion() {
        XCTAssertEqual(OnlineCatalog.iTunesRegion(storefront: "USA", locale: Locale(identifier: "zh_CN")), "US")
        XCTAssertEqual(OnlineCatalog.iTunesRegion(storefront: nil, locale: Locale(identifier: "zh_CN")), "CN")
    }

    func testITunesCatalogRowsProvidePreviewAndHDArtworkWithoutDownload() throws {
        let json = #"{"resultCount":1,"results":[{"kind":"song","trackId":42,"trackName":"Anti-Hero","artistName":"Taylor Swift","artworkUrl100":"https://example.org/100x100bb.jpg","previewUrl":"https://example.org/audio.m4a"}]}"#
        let tracks = try OnlineCatalog.decodeITunesTracks(Data(json.utf8), region: "US")
        let row = try XCTUnwrap(tracks.first)
        XCTAssertEqual(row.title, "Anti-Hero")
        XCTAssertEqual(row.provider, "iTunes · US")
        XCTAssertEqual(row.previewURL?.absoluteString, "https://example.org/audio.m4a")
        XCTAssertEqual(row.artworkURL?.absoluteString, "https://example.org/600x600bb.jpg")
        XCTAssertFalse(row.allowsDownload)
    }

    func testITunesZeroDoesNotHideTheQQSearchResult() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SearchFallbackProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let catalog = OnlineCatalog(session: session, iTunesStorefront: { "CHN" })
        let tracks = try await catalog.search(query: "晴天")
        XCTAssertEqual(tracks.map(\.id), ["qq-qq-id"])
        XCTAssertEqual(tracks.first?.title, "晴天")
    }
    func testAudiusAndRadioBrowserDecodeFullLengthStreams() throws {
        let audiusJSON = Data(#"{"data":[{"id":"track123","title":"Full Audius Song","user":{"name":"Indie Artist"},"artwork":{"480x480":"https://cdn.audius.co/art.jpg"},"is_streamable":true,"duration":240}]}"#.utf8)
        let audiusTracks = try OpenStreamingCatalog.decodeAudiusTracks(audiusJSON, host: "https://discovery.audius.co")
        let audius = try XCTUnwrap(audiusTracks.first)
        XCTAssertEqual(audius.id, "audius-track123")
        XCTAssertEqual(audius.provider, "Audius")
        XCTAssertEqual(audius.previewURL?.absoluteString, "https://discovery.audius.co/v1/tracks/track123/stream?app_name=AiYueCity")
        XCTAssertFalse(audius.isShortPreview)

        let radioJSON = Data(#"[{"stationuuid":"uuid-1","name":"Lofi Chill FM","url_resolved":"https://stream.radio.org/lofi.mp3","favicon":"https://stream.radio.org/icon.png","country":"France","tags":"lofi,chill","codec":"MP3","hls":0,"lastcheckok":1},{"stationuuid":"uuid-2","name":"HLS Radio","url_resolved":"https://stream.radio.org/live.m3u8","codec":"AAC","hls":1,"lastcheckok":1}]"#.utf8)
        let radios = try OpenStreamingCatalog.decodeRadioBrowserStations(radioJSON)
        XCTAssertEqual(radios.count, 1)
        XCTAssertEqual(radios.first?.provider, "Radio Browser")
        XCTAssertFalse(radios.first?.isShortPreview ?? true)
    }

    func testSubscriptionTierMixes80PercentPreviewForFreeAndKeepsAllFullFirstForPro() {
        let url = URL(string: "https://example.org/audio.mp3")!
        let shortTracks = (1...8).map { idx in
            CatalogTrack(id: "short-\(idx)", title: "Short \(idx)", artist: "A \(idx)", audioURL: url, license: .unknown, provider: "iTunes · US", previewURL: url)
        }
        let fullTracks = (1...8).map { idx in
            CatalogTrack(id: "full-\(idx)", title: "Full \(idx)", artist: "B \(idx)", audioURL: url, license: .creativeCommons(attribution: "Audius"), provider: "Audius", previewURL: url, isShortPreviewOverride: false)
        }

        let freeResults = OnlineCatalog.applySubscriptionTier(shortTracks + fullTracks, isPro: false)
        let freePlayable = freeResults.filter { $0.previewURL != nil }
        XCTAssertEqual(freePlayable.count, 10)
        XCTAssertEqual(freePlayable.filter(\.isShortPreview).count, 8)
        XCTAssertEqual(freePlayable.filter { !$0.isShortPreview }.count, 2)

        let proResults = OnlineCatalog.applySubscriptionTier(shortTracks + fullTracks, isPro: true)
        XCTAssertEqual(proResults.count, 16)
        XCTAssertEqual(proResults.prefix(8).filter { !$0.isShortPreview }.count, 8)
        XCTAssertGreaterThan(proResults.count, freePlayable.count)

        let dupes = [
            CatalogTrack(id: "n1", title: "晴天", artist: "歌手A", audioURL: url, license: .unknown, previewURL: url),
            CatalogTrack(id: "n2", title: "晴天 (Live)", artist: "歌手B", audioURL: url, license: .unknown, previewURL: url),
            CatalogTrack(id: "n3", title: "七里香", artist: "歌手C", audioURL: url, license: .unknown, previewURL: url)
        ]
        XCTAssertEqual(OnlineCatalog.deduplicateByTitle(dupes).map(\.id), ["n1", "n3"])
    }

    func testOnlyOpenLicensedResultsCanBeDownloaded() {
        XCTAssertTrue(CatalogLicense.publicDomain.allowsDownload)
        XCTAssertTrue(CatalogLicense.creativeCommons(attribution: "CC BY 4.0").allowsDownload)
        XCTAssertFalse(CatalogLicense.unknown.allowsDownload)
    }

    func testCatalogResultUsesStableAudioFilename() {
        let result = CatalogTrack(id: "archive-1", title: "Rain / Night", artist: "A", audioURL: URL(string: "https://example.com/a.mp3")!, license: .publicDomain)
        XCTAssertEqual(result.safeFilename, "Rain - Night - A.mp3")
    }

    func testInternetArchiveSearchDocumentDecodesOpenLicenseMetadata() throws {
        let data = #"{"identifier":"archive-1","title":"Open Song","creator":"Artist","licenseurl":"https://creativecommons.org/licenses/by/4.0/"}"#.data(using: .utf8)!
        let document = try JSONDecoder().decode(OnlineCatalog.ArchiveDocument.self, from: data)
        XCTAssertEqual(document.identifier, "archive-1")
        XCTAssertEqual(document.licenseurl, "https://creativecommons.org/licenses/by/4.0/")
    }

    func testPrioritizePlayableRanksFullTracksBeforeShortPreviewsAndIsolatesArtworkByArtist() {
        let streamURL = URL(string: "https://example.org/audio.mp3")!
        let artA = URL(string: "https://example.org/art-a.jpg")!
        let vipClip = CatalogTrack(
            id: "netease-1",
            title: "晴天",
            artist: "歌手A",
            audioURL: streamURL,
            license: .unknown,
            provider: "网易云音乐",
            previewURL: streamURL,
            artworkURL: artA,
            isShortPreviewOverride: true
        )
        let fullDifferentArtist = CatalogTrack(
            id: "qq-2",
            title: "晴天",
            artist: "歌手B",
            audioURL: streamURL,
            license: .unknown,
            provider: "QQ音乐",
            previewURL: streamURL,
            artworkURL: nil,
            isShortPreviewOverride: false
        )
        let ordered = OnlineCatalog.prioritizePlayable([vipClip, fullDifferentArtist])
        XCTAssertEqual(ordered.map(\.id), ["qq-2", "netease-1"])
        XCTAssertNil(ordered.first?.artworkURL, "同名不同歌手的搜索结果不能互相借用封面")
        XCTAssertTrue(vipClip.previewSnapshot()?.isShortPreview ?? false)
        XCTAssertFalse(fullDifferentArtist.previewSnapshot()?.isShortPreview ?? true)
    }
}

private final class SearchFallbackProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { request.url != nil }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let status: Int
        let json: String
        if url.host == "c.y.qq.com" {
            status = 200
            json = #"{"code":0,"data":{"song":{"list":[{"songmid":"qq-id","songname":"晴天","singer":[{"name":"周杰伦"}]}]}}}"#
        } else if url.host == "itunes.apple.com" {
            let country = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "country" }?.value
            status = country == "CN" ? 200 : 503
            json = #"{"resultCount":0,"results":[]}"#
        } else {
            status = 503
            json = "{}"
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
