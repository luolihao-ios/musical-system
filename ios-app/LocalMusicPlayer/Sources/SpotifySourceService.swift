import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import UIKit

struct SpotifyTrackItem: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let artistName: String
    let albumTitle: String
    let artworkURL: URL?
    let previewURL: URL?
    let spotifyURI: String?

    var catalogTrack: CatalogTrack? {
        guard let previewURL else { return nil }
        return CatalogTrack(
            id: "spotify-\(id)",
            title: title,
            artist: artistName,
            audioURL: previewURL,
            license: .publicDomain,
            provider: "Spotify",
            previewURL: previewURL,
            artworkURL: artworkURL,
            providerAllowsDownload: false,
            isShortPreviewOverride: true
        )
    }
}

/// Spotify OAuth 2.0 PKCE 登录与曲库导入服务（支持拉取用户收藏曲目与歌单并缓存）。
@MainActor
@Observable
final class SpotifySourceService: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = SpotifySourceService()

    /// 预留应用级 Client ID（配置在 Info.plist 的 SpotifyClientID 字段后，终端用户无需手动填写）。
    static let redirectURI = "musemusic://spotify-callback"
    static let callbackScheme = "musemusic"
    private static let scopes = "user-library-read playlist-read-private"

    private(set) var tracks: [SpotifyTrackItem] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var hasLoadedOnce = false

    private var authSession: ASWebAuthenticationSession?
    private let cacheFileURL: URL

    override init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheFileURL = support.appendingPathComponent("AiYueSpotifyLibraryCache.json")
        super.init()
        loadCacheFromDisk()
    }

    static var bundledClientID: String {
        (Bundle.main.object(forInfoDictionaryKey: "SpotifyClientID") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func effectiveClientID(override: String = "") -> String {
        let trimmed = override.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let stored = MusicSourceStore.shared.config(for: .spotify).userId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !stored.isEmpty { return stored }
        return Self.bundledClientID
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first?.windows.first
            ?? ASPresentationAnchor()
    }

    func signInAndSync(clientIDOverride: String = "") async throws -> (accessToken: String, refreshToken: String, clientID: String) {
        let clientID = effectiveClientID(override: clientIDOverride)
        guard !clientID.isEmpty else {
            throw NSError(
                domain: "SpotifyAuth",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "请先填写 Spotify Client ID（回调地址填写 musemusic://spotify-callback）")]
            )
        }

        let verifier = Self.generateCodeVerifier()
        let challenge = Self.codeChallenge(for: verifier)
        let state = UUID().uuidString

        var comps = URLComponents(string: "https://accounts.spotify.com/authorize")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "state", value: state)
        ]
        guard let authURL = comps.url else { throw URLError(.badURL) }

        let callbackURL = try await startWebAuth(url: authURL)
        guard let callbackComps = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
              let code = callbackComps.queryItems?.first(where: { $0.name == "code" })?.value,
              callbackComps.queryItems?.first(where: { $0.name == "state" })?.value == state else {
            throw NSError(
                domain: "SpotifyAuth",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "Spotify 授权已取消或返回状态无效")]
            )
        }

        let tokenPair = try await exchangeCodeForToken(code: code, verifier: verifier, clientID: clientID)
        try await fetchLibrary(accessToken: tokenPair.accessToken, refreshToken: tokenPair.refreshToken, clientID: clientID, forceRefresh: true)
        return (tokenPair.accessToken, tokenPair.refreshToken, clientID)
    }

    func fetchLibrary(
        accessToken: String,
        refreshToken: String,
        clientID: String,
        forceRefresh: Bool = false
    ) async throws {
        if !forceRefresh, hasLoadedOnce, !tracks.isEmpty {
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        var activeToken = accessToken
        do {
            let fetched = try await requestSavedTracks(accessToken: activeToken)
            tracks = fetched
            hasLoadedOnce = true
            saveCacheToDisk()
        } catch let err as NSError where err.code == 401 && !refreshToken.isEmpty && !clientID.isEmpty {
            let refreshed = try await refreshAccessToken(refreshToken: refreshToken, clientID: clientID)
            activeToken = refreshed.accessToken
            var updated = MusicSourceStore.shared.config(for: .spotify)
            updated.apiToken = refreshed.accessToken
            if !refreshed.refreshToken.isEmpty {
                updated.password = refreshed.refreshToken
            }
            MusicSourceStore.shared.save(updated)
            let fetched = try await requestSavedTracks(accessToken: activeToken)
            tracks = fetched
            hasLoadedOnce = true
            saveCacheToDisk()
        } catch {
            errorMessage = error.localizedDescription
            throw error
        }
    }

    /// 将 Spotify 导入的曲目匹配为当前播放器可播放曲目（优先直链预览，缺失时按歌名+歌手自动匹配在线曲库）。
    func resolvePlayableTrack(for item: SpotifyTrackItem, isPro: Bool) async -> CatalogTrack? {
        if let direct = item.catalogTrack {
            return direct
        }
        let query = "\(item.title) \(item.artistName)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        let results = (try? await OnlineCatalog.shared.search(query: query, isPro: isPro)) ?? []
        return results.first(where: { $0.previewURL != nil })
    }

    private func startWebAuth(url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: Self.callbackScheme
            ) { [weak self] callbackURL, error in
                Task { @MainActor in
                    self?.authSession = nil
                }
                if let error {
                    continuation.resume(throwing: error)
                } else if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(throwing: URLError(.cancelled))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.authSession = session
            if !session.start() {
                self.authSession = nil
                continuation.resume(throwing: URLError(.cannotOpenFile))
            }
        }
    }

    private func exchangeCodeForToken(
        code: String,
        verifier: String,
        clientID: String
    ) async throws -> (accessToken: String, refreshToken: String) {
        var req = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_verifier", value: verifier)
        ]
        req.httpBody = body.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String else {
            throw NSError(
                domain: "SpotifyAuth",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "Spotify 令牌交换失败，请确认 Client ID 与回调地址配置正确")]
            )
        }
        return (access, json["refresh_token"] as? String ?? "")
    }

    private func refreshAccessToken(
        refreshToken: String,
        clientID: String
    ) async throws -> (accessToken: String, refreshToken: String) {
        var req = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "grant_type", value: "refresh_token"),
            URLQueryItem(name: "refresh_token", value: refreshToken)
        ]
        req.httpBody = body.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String else {
            throw NSError(domain: "SpotifyAuth", code: 401, userInfo: [NSLocalizedDescriptionKey: String(localized: "Spotify 登录已过期，请重新登录")])
        }
        return (access, json["refresh_token"] as? String ?? refreshToken)
    }

    private func requestSavedTracks(accessToken: String) async throws -> [SpotifyTrackItem] {
        var req = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/tracks?limit=50")!)
        req.timeoutInterval = 12
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 401 {
            throw NSError(domain: "SpotifyAPI", code: 401, userInfo: [NSLocalizedDescriptionKey: String(localized: "Spotify 登录已过期，请重新登录")])
        }
        guard (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        var combined = try Self.decodeSavedTracks(data)
        let playlistTracks = await requestPlaylistTracks(accessToken: accessToken)
        var seen = Set(combined.map(\.id))
        for item in playlistTracks where seen.insert(item.id).inserted {
            combined.append(item)
        }
        return combined
    }

    private func requestPlaylistTracks(accessToken: String) async -> [SpotifyTrackItem] {
        var listReq = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/playlists?limit=10")!)
        listReq.timeoutInterval = 10
        listReq.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        guard let (listData, listResp) = try? await URLSession.shared.data(for: listReq),
              let http = listResp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: listData) as? [String: Any],
              let playlists = root["items"] as? [[String: Any]] else {
            return []
        }
        var all: [SpotifyTrackItem] = []
        for playlist in playlists.prefix(6) {
            guard let pid = playlist["id"] as? String, !pid.isEmpty,
                  let url = URL(string: "https://api.spotify.com/v1/playlists/\(pid)/tracks?limit=50") else { continue }
            var tracksReq = URLRequest(url: url)
            tracksReq.timeoutInterval = 10
            tracksReq.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            guard let (tData, tResp) = try? await URLSession.shared.data(for: tracksReq),
                  let tHttp = tResp as? HTTPURLResponse, (200..<300).contains(tHttp.statusCode),
                  let items = try? Self.decodeSavedTracks(tData) else { continue }
            all.append(contentsOf: items)
        }
        return all
    }

    nonisolated static func decodeSavedTracks(_ data: Data) throws -> [SpotifyTrackItem] {
        struct Response: Decodable {
            struct Entry: Decodable {
                struct Track: Decodable {
                    struct Artist: Decodable { let name: String }
                    struct Album: Decodable {
                        struct Image: Decodable { let url: String }
                        let name: String?
                        let images: [Image]?
                    }
                    let id: String
                    let name: String
                    let artists: [Artist]
                    let album: Album?
                    let preview_url: String?
                    let uri: String?
                }
                let track: Track?
            }
            let items: [Entry]
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        return decoded.items.compactMap { entry -> SpotifyTrackItem? in
            guard let t = entry.track else { return nil }
            let artist = t.artists.map(\.name).joined(separator: ", ")
            let art = t.album?.images?.first.flatMap { URL(string: $0.url) }
            let preview = t.preview_url.flatMap(URL.init(string:))
            return SpotifyTrackItem(
                id: t.id,
                title: t.name,
                artistName: artist.isEmpty ? "Spotify" : artist,
                albumTitle: t.album?.name ?? "",
                artworkURL: art,
                previewURL: preview,
                spotifyURI: t.uri
            )
        }
    }

    nonisolated static func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    nonisolated static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func loadCacheFromDisk() {
        guard let data = try? Data(contentsOf: cacheFileURL),
              let cached = try? JSONDecoder().decode([SpotifyTrackItem].self, from: data),
              !cached.isEmpty else { return }
        tracks = cached
        hasLoadedOnce = true
    }

    private func saveCacheToDisk() {
        try? FileManager.default.createDirectory(at: cacheFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(tracks) {
            try? data.write(to: cacheFileURL, options: .atomic)
        }
    }
}
