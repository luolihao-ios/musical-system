import Foundation

/// Google Drive REST API v3 client for listing and streaming personal cloud audio files.
actor GoogleDriveClient {
    static let shared = GoogleDriveClient()

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func testConnection(config: MusicSourceConfig) async throws {
        let token = config.apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw URLError(.userAuthenticationRequired) }
        _ = try await fetchAudioFiles(config: config, query: "")
    }

    func fetchAudioFiles(config: MusicSourceConfig, query: String = "") async throws -> [CatalogTrack] {
        let token = config.apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw URLError(.userAuthenticationRequired) }

        StreamAuthRegistry.shared.register(
            headers: ["Authorization": "Bearer \(token)"],
            forPrefix: "https://www.googleapis.com/drive/v3/files/"
        )

        var qParts = ["mimeType contains 'audio/'", "trashed = false"]
        let folder = config.rootPath.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if !folder.isEmpty {
            let escapedFolder = folder.replacingOccurrences(of: "'", with: "\\'")
            qParts.append("'\(escapedFolder)' in parents")
        }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            let escapedName = trimmedQuery.replacingOccurrences(of: "'", with: "\\'")
            qParts.append("name contains '\(escapedName)'")
        }

        var components = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
        components.queryItems = [
            URLQueryItem(name: "q", value: qParts.joined(separator: " and ")),
            URLQueryItem(name: "fields", value: "files(id,name,mimeType,size)"),
            URLQueryItem(name: "pageSize", value: "100")
        ]
        guard let url = components.url else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.userAuthenticationRequired)
        }
        return try Self.decodeFiles(data)
    }

    nonisolated static func decodeFiles(_ data: Data) throws -> [CatalogTrack] {
        struct Response: Decodable {
            struct FileItem: Decodable {
                let id: String
                let name: String
                let mimeType: String?
            }
            let files: [FileItem]
        }
        let decoded = try JSONDecoder().decode(Response.self, from: data)
        return decoded.files.compactMap { file in
            guard let streamURL = URL(string: "https://www.googleapis.com/drive/v3/files/\(file.id)?alt=media") else {
                return nil
            }
            let title = (file.name as NSString).deletingPathExtension
            return CatalogTrack(
                id: "gdrive-\(file.id)",
                title: title.isEmpty ? file.name : title,
                artist: "Google Drive",
                audioURL: streamURL,
                license: .publicDomain,
                provider: "Google Drive",
                previewURL: streamURL,
                artworkURL: nil,
                providerAllowsDownload: false,
                isShortPreviewOverride: false
            )
        }
    }
}
