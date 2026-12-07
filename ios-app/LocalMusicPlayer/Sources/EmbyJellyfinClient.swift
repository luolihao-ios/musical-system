import Foundation

/// Shared REST API client for Emby and Jellyfin audio libraries.
actor EmbyJellyfinClient {
    static let shared = EmbyJellyfinClient()

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    struct AuthSession: Sendable {
        let accessToken: String
        let userId: String
    }

    func authenticate(config: MusicSourceConfig) async throws -> AuthSession {
        guard let base = config.normalizedServerURL else { throw URLError(.badURL) }
        if !config.apiToken.isEmpty && !config.userId.isEmpty {
            return AuthSession(accessToken: config.apiToken, userId: config.userId)
        }
        let url = base.appendingPathComponent("Users/AuthenticateByName")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            #"MediaBrowser Client="AiYueCity", Device="iOS", DeviceId="aiyue-ios", Version="0.2.4""#,
            forHTTPHeaderField: "X-Emby-Authorization"
        )
        let body: [String: String] = [
            "Username": config.username,
            "Pw": config.password
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.userAuthenticationRequired)
        }
        struct Response: Decodable {
            struct User: Decodable { let Id: String }
            let AccessToken: String
            let User: User
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        StreamAuthRegistry.shared.register(
            headers: ["X-Emby-Token": decoded.AccessToken],
            forPrefix: base.absoluteString
        )
        return AuthSession(accessToken: decoded.AccessToken, userId: decoded.User.Id)
    }

    func fetchAudioTracks(config: MusicSourceConfig, query: String = "") async throws -> [CatalogTrack] {
        guard let base = config.normalizedServerURL else { throw URLError(.badURL) }
        let auth: AuthSession
        if !config.apiToken.isEmpty && !config.userId.isEmpty {
            auth = AuthSession(accessToken: config.apiToken, userId: config.userId)
        } else {
            auth = try await authenticate(config: config)
        }

        var components = URLComponents(
            url: base.appendingPathComponent("Users/\(auth.userId)/Items"),
            resolvingAgainstBaseURL: false
        )!
        var items = [
            URLQueryItem(name: "IncludeItemTypes", value: "Audio"),
            URLQueryItem(name: "Recursive", value: "true"),
            URLQueryItem(name: "Limit", value: "100"),
            URLQueryItem(name: "api_key", value: auth.accessToken)
        ]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            items.append(URLQueryItem(name: "SearchTerm", value: trimmed))
        }
        components.queryItems = items
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue(auth.accessToken, forHTTPHeaderField: "X-Emby-Token")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try Self.decodeItems(data, baseURL: base, accessToken: auth.accessToken, provider: config.kind.displayName)
    }

    nonisolated static func decodeItems(
        _ data: Data,
        baseURL: URL,
        accessToken: String,
        provider: String
    ) throws -> [CatalogTrack] {
        struct Response: Decodable {
            struct Item: Decodable {
                let Id: String
                let Name: String?
                let Artists: [String]?
                let AlbumArtist: String?
                let ImageTags: [String: String]?
            }
            let Items: [Item]
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        return decoded.Items.compactMap { item in
            guard let streamURL = streamURL(baseURL: baseURL, itemID: item.Id, accessToken: accessToken) else {
                return nil
            }
            let artist = item.Artists?.first ?? item.AlbumArtist ?? provider
            let hasPrimary = item.ImageTags?["Primary"] != nil
            let coverURL = hasPrimary ? artworkURL(baseURL: baseURL, itemID: item.Id, accessToken: accessToken) : nil
            return CatalogTrack(
                id: "\(provider.lowercased())-\(item.Id)",
                title: item.Name ?? item.Id,
                artist: artist,
                audioURL: streamURL,
                license: .publicDomain,
                provider: provider,
                previewURL: streamURL,
                artworkURL: coverURL,
                providerAllowsDownload: false,
                isShortPreviewOverride: false
            )
        }
    }

    nonisolated static func streamURL(baseURL: URL, itemID: String, accessToken: String) -> URL? {
        var c = URLComponents(url: baseURL.appendingPathComponent("Audio/\(itemID)/stream"), resolvingAgainstBaseURL: false)
        c?.queryItems = [
            URLQueryItem(name: "static", value: "true"),
            URLQueryItem(name: "api_key", value: accessToken)
        ]
        return c?.url
    }

    nonisolated static func artworkURL(baseURL: URL, itemID: String, accessToken: String) -> URL? {
        var c = URLComponents(url: baseURL.appendingPathComponent("Items/\(itemID)/Images/Primary"), resolvingAgainstBaseURL: false)
        c?.queryItems = [
            URLQueryItem(name: "maxWidth", value: "500"),
            URLQueryItem(name: "api_key", value: accessToken)
        ]
        return c?.url
    }
}
