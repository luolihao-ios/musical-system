import Foundation

/// WebDAV / AList / fnOS WebDAV directory browser and direct audio streamer.
actor WebDAVClient {
    static let shared = WebDAVClient()

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func testConnection(config: MusicSourceConfig) async throws {
        _ = try await listDirectory(config: config, path: config.rootPath)
    }

    func listDirectory(config: MusicSourceConfig, path: String) async throws -> [SourceDirectoryItem] {
        guard let baseURL = config.normalizedServerURL else { throw URLError(.badURL) }
        let targetURL = Self.resolveDirectoryURL(baseURL: baseURL, path: path)
        var request = URLRequest(url: targetURL)
        request.httpMethod = "PROPFIND"
        request.timeoutInterval = 15
        request.setValue("1", forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if !config.username.isEmpty {
            let credentials = Data("\(config.username):\(config.password)".utf8).base64EncodedString()
            let auth = "Basic \(credentials)"
            request.setValue(auth, forHTTPHeaderField: "Authorization")
            StreamAuthRegistry.shared.register(headers: ["Authorization": auth], forPrefix: baseURL.absoluteString)
        }
        let propfindBody = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:">
          <d:prop>
            <d:displayname/>
            <d:resourcetype/>
            <d:getcontenttype/>
          </d:prop>
        </d:propfind>
        """
        request.httpBody = Data(propfindBody.utf8)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) || http.statusCode == 207 else {
            throw URLError(.userAuthenticationRequired)
        }
        return Self.parsePropfindXML(
            data,
            baseURL: baseURL,
            currentPath: path,
            providerName: config.kind.displayName
        )
    }

    nonisolated static func resolveDirectoryURL(baseURL: URL, path: String) -> URL {
        let cleaned = path.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        if cleaned.isEmpty { return baseURL }
        return cleaned.split(separator: "/").reduce(baseURL) { partial, segment in
            partial.appendingPathComponent(String(segment))
        }
    }

    nonisolated static func parsePropfindXML(
        _ data: Data,
        baseURL: URL,
        currentPath: String,
        providerName: String = "WebDAV / AList"
    ) -> [SourceDirectoryItem] {
        let parserDelegate = PropfindParserDelegate(baseURL: baseURL, currentPath: currentPath, providerName: providerName)
        let parser = XMLParser(data: data)
        parser.delegate = parserDelegate
        parser.shouldProcessNamespaces = true
        parser.parse()
        return parserDelegate.items
    }
}

private final class PropfindParserDelegate: NSObject, XMLParserDelegate {
    private let baseURL: URL
    private let currentNormalizedPath: String
    private let providerName: String

    private(set) var items: [SourceDirectoryItem] = []

    private var currentElement = ""
    private var textBuffer = ""
    private var insideResponse = false
    private var href = ""
    private var displayName = ""
    private var contentType = ""
    private var isCollection = false

    private static let audioExtensions: Set<String> = [
        "mp3", "m4a", "aac", "flac", "wav", "aiff", "aif", "alac"
    ]

    init(baseURL: URL, currentPath: String, providerName: String) {
        self.baseURL = baseURL
        let baseComponentsPath = baseURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let extra = currentPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let joined = [baseComponentsPath, extra].filter { !$0.isEmpty }.joined(separator: "/")
        self.currentNormalizedPath = "/" + joined
        self.providerName = providerName
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let local = elementName.split(separator: ":").last.map(String.init)?.lowercased() ?? elementName.lowercased()
        currentElement = local
        textBuffer = ""
        if local == "response" {
            insideResponse = true
            href = ""
            displayName = ""
            contentType = ""
            isCollection = false
        } else if insideResponse && local == "collection" {
            isCollection = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let local = elementName.split(separator: ":").last.map(String.init)?.lowercased() ?? elementName.lowercased()
        let value = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if insideResponse {
            switch local {
            case "href": href = value
            case "displayname": displayName = value
            case "getcontenttype": contentType = value.lowercased()
            case "response":
                commitResponse()
                insideResponse = false
            default:
                break
            }
        }
        textBuffer = ""
        currentElement = ""
    }

    private func commitResponse() {
        guard !href.isEmpty else { return }
        let resolvedURL: URL
        if let full = URL(string: href), full.scheme != nil {
            resolvedURL = full
        } else {
            var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) ?? URLComponents()
            let decodedPath = href.removingPercentEncoding ?? href
            comps.path = decodedPath.hasPrefix("/") ? decodedPath : "/" + decodedPath
            guard let built = comps.url else { return }
            resolvedURL = built
        }

        let cleanItemPath = "/" + resolvedURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        // Skip the directory itself
        if cleanItemPath.caseInsensitiveCompare(currentNormalizedPath) == .orderedSame {
            return
        }

        let fallbackName = resolvedURL.lastPathComponent.removingPercentEncoding ?? resolvedURL.lastPathComponent
        let itemName = displayName.isEmpty ? fallbackName : displayName
        guard !itemName.isEmpty, itemName != "/" else { return }

        if isCollection {
            let relativePath: String
            let basePrefix = "/" + baseURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if basePrefix != "/" && cleanItemPath.hasPrefix(basePrefix) {
                relativePath = String(cleanItemPath.dropFirst(basePrefix.count))
            } else {
                relativePath = cleanItemPath
            }
            items.append(SourceDirectoryItem(
                id: "folder|\(cleanItemPath)",
                name: itemName,
                path: relativePath.isEmpty ? "/" : relativePath,
                isFolder: true,
                track: nil
            ))
            return
        }

        let ext = (itemName as NSString).pathExtension.lowercased()
        guard Self.audioExtensions.contains(ext) || contentType.hasPrefix("audio/") else {
            return
        }

        let trackTitle = (itemName as NSString).deletingPathExtension
        let track = CatalogTrack(
            id: "webdav-\(cleanItemPath)",
            title: trackTitle.isEmpty ? itemName : trackTitle,
            artist: providerName,
            audioURL: resolvedURL,
            license: .publicDomain,
            provider: providerName,
            previewURL: resolvedURL,
            artworkURL: nil,
            providerAllowsDownload: false,
            isShortPreviewOverride: false
        )
        items.append(SourceDirectoryItem(
            id: track.id,
            name: track.title,
            path: cleanItemPath,
            isFolder: false,
            track: track
        ))
    }
}
