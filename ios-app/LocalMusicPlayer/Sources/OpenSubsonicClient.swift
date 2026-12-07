import CryptoKit
import Foundation

/// OpenSubsonic / Subsonic REST API v1.16.1 client serving Navidrome, Subsonic, and fnOS (Subsonic mode).
actor OpenSubsonicClient {
    static let shared = OpenSubsonicClient()

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    // OpenSubsonic/Subsonic authentication spec mandates MD5(password + salt).
    nonisolated static func md5Hex(_ input: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func authQueryItems(
        username: String,
        password: String,
        salt: String = String(UUID().uuidString.prefix(8))
    ) -> [URLQueryItem] {
        let token = md5Hex(password + salt)
        return [
            URLQueryItem(name: "u", value: username),
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "s", value: salt),
            URLQueryItem(name: "v", value: "1.16.1"),
            URLQueryItem(name: "c", value: "AiYueCity"),
            URLQueryItem(name: "f", value: "json")
        ]
    }

    nonisolated static func endpointURL(
        config: MusicSourceConfig,
        endpoint: String,
        extraItems: [URLQueryItem] = [],
        salt: String = String(UUID().uuidString.prefix(8))
    ) -> URL? {
        guard let base = config.normalizedServerURL else { return nil }
        let pathEndpoint = endpoint.hasPrefix("/") ? String(endpoint.dropFirst()) : endpoint
        var components = URLComponents(url: base.appendingPathComponent("rest/\(pathEndpoint)"), resolvingAgainstBaseURL: false)
        components?.queryItems = authQueryItems(
            username: config.username,
            password: config.password,
            salt: salt
        ) + extraItems
        return components?.url
    }

    func ping(config: MusicSourceConfig) async throws {
        guard let url = Self.endpointURL(config: config, endpoint: "ping.view") else {
            throw URLError(.badURL)
        }
        let data = try await requestData(url)
        try Self.validateSubsonicEnvelope(data)
    }

    func fetchTracks(config: MusicSourceConfig, query: String = "") async throws -> [CatalogTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpoint = trimmed.isEmpty ? "getRandomSongs.view" : "search3.view"
        var extra = [URLQueryItem(name: trimmed.isEmpty ? "size" : "songCount", value: "50")]
        if !trimmed.isEmpty {
            extra.append(URLQueryItem(name: "query", value: trimmed))
        }
        guard let url = Self.endpointURL(config: config, endpoint: endpoint, extraItems: extra) else {
            throw URLError(.badURL)
        }
        let data = try await requestData(url)
        return try Self.decodeSongs(data, config: config, isSearch: !trimmed.isEmpty)
    }

    nonisolated static func decodeSongs(
        _ data: Data,
        config: MusicSourceConfig,
        isSearch: Bool
    ) throws -> [CatalogTrack] {
        struct Song: Decodable {
            let id: String
            let title: String?
            let artist: String?
            let album: String?
            let coverArt: String?
        }
        struct Envelope: Decodable {
            struct Inner: Decodable {
                struct RandomSongs: Decodable { let song: [Song]? }
                struct SearchResult3: Decodable { let song: [Song]? }
                struct Failure: Decodable { let message: String? }
                let status: String?
                let error: Failure?
                let randomSongs: RandomSongs?
                let searchResult3: SearchResult3?
            }
            let subsonicResponse: Inner

            enum CodingKeys: String, CodingKey {
                case subsonicResponse = "subsonic-response"
            }
        }

        let decoded = try JSONDecoder().decode(Envelope.self, from: data).subsonicResponse
        if decoded.status?.lowercased() != "ok" {
            throw NSError(
                domain: "OpenSubsonic",
                code: 401,
                userInfo: [NSLocalizedDescriptionKey: decoded.error?.message ?? "Subsonic authentication failed"]
            )
        }
        let songs = isSearch ? (decoded.searchResult3?.song ?? []) : (decoded.randomSongs?.song ?? [])
        return songs.compactMap { song in
            guard let streamURL = endpointURL(
                config: config,
                endpoint: "stream.view",
                extraItems: [URLQueryItem(name: "id", value: song.id)]
            ) else { return nil }
            let coverURL = song.coverArt.flatMap { coverID in
                endpointURL(
                    config: config,
                    endpoint: "getCoverArt.view",
                    extraItems: [
                        URLQueryItem(name: "id", value: coverID),
                        URLQueryItem(name: "size", value: "500")
                    ]
                )
            }
            return CatalogTrack(
                id: "\(config.kind.rawValue)-\(song.id)",
                title: song.title ?? song.id,
                artist: song.artist ?? config.kind.displayName,
                audioURL: streamURL,
                license: .publicDomain,
                provider: config.kind.displayName,
                previewURL: streamURL,
                artworkURL: coverURL,
                providerAllowsDownload: false,
                isShortPreviewOverride: false
            )
        }
    }

    nonisolated static func validateSubsonicEnvelope(_ data: Data) throws {
        struct Envelope: Decodable {
            struct Inner: Decodable {
                struct Failure: Decodable { let message: String? }
                let status: String?
                let error: Failure?
            }
            let subsonicResponse: Inner
            enum CodingKeys: String, CodingKey {
                case subsonicResponse = "subsonic-response"
            }
        }
        let inner = try JSONDecoder().decode(Envelope.self, from: data).subsonicResponse
        guard inner.status?.lowercased() == "ok" else {
            throw NSError(
                domain: "OpenSubsonic",
                code: 401,
                userInfo: [NSLocalizedDescriptionKey: inner.error?.message ?? "Subsonic connection failed"]
            )
        }
    }

    private func requestData(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
