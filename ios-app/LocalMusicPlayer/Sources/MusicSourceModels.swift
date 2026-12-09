import Foundation
import Observation
import Security

enum MusicSourceSection: String, CaseIterable, Sendable {
    case musicServers
    case cloudDrives
}

enum MusicSourceProtocol: String, Codable, Hashable, Sendable {
    case subsonic
    case emby
    case jellyfin
    case webdav
    case googleDrive
    case appleMusic
    case spotify
}

enum MusicSourceKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case navidrome
    case subsonic
    case emby
    case fnos
    case jellyfin
    case appleMusic
    case spotify
    case webdav
    case googleDrive

    var id: String { rawValue }

    var isVisibleInUI: Bool {
        self != .googleDrive
    }

    var section: MusicSourceSection {
        switch self {
        case .navidrome, .subsonic, .emby, .fnos, .jellyfin, .appleMusic, .spotify:
            return .musicServers
        case .webdav, .googleDrive:
            return .cloudDrives
        }
    }

    var displayName: String {
        switch self {
        case .navidrome: return "Navidrome"
        case .subsonic: return "Subsonic"
        case .emby: return "Emby"
        case .fnos: return String(localized: "飞牛")
        case .jellyfin: return "Jellyfin"
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        case .webdav: return "WebDAV / AList"
        case .googleDrive: return "Google Drive"
        }
    }

    var systemImage: String {
        switch self {
        case .navidrome: return "house"
        case .subsonic: return "server.rack"
        case .emby: return "play.square.stack"
        case .fnos: return "externaldrive.connected.to.line.below"
        case .jellyfin: return "play.rectangle.on.rectangle"
        case .appleMusic: return "music.note"
        case .spotify: return "dot.radiowaves.left.and.right"
        case .webdav: return "externaldrive.connected.to.line.below"
        case .googleDrive: return "triangle.fill"
        }
    }

    var disconnectedStatusText: String {
        switch self {
        case .appleMusic, .spotify, .googleDrive:
            return String(localized: "未连接")
        case .navidrome, .subsonic, .emby, .fnos, .jellyfin, .webdav:
            return String(localized: "未启用")
        }
    }

    var placeholderURL: String {
        switch self {
        case .navidrome: return "http://192.168.1.10:4533"
        case .subsonic: return "https://music.example.com:4040"
        case .emby: return "http://192.168.1.10:8096"
        case .fnos: return "http://192.168.1.10:5666/dav"
        case .jellyfin: return "http://192.168.1.10:8096"
        case .webdav: return "http://192.168.1.10:5244/dav"
        case .googleDrive: return "https://www.googleapis.com/drive/v3"
        case .appleMusic, .spotify: return ""
        }
    }

    var defaultProtocol: MusicSourceProtocol {
        switch self {
        case .navidrome, .subsonic: return .subsonic
        case .emby: return .emby
        case .jellyfin: return .jellyfin
        case .fnos, .webdav: return .webdav
        case .googleDrive: return .googleDrive
        case .appleMusic: return .appleMusic
        case .spotify: return .spotify
        }
    }

    var supportsProtocolToggle: Bool {
        false
    }
}

struct MusicSourceConfig: Identifiable, Codable, Hashable, Sendable {
    var id: String { kind.rawValue }
    let kind: MusicSourceKind
    var name: String
    var serverURL: String
    var username: String
    var password: String
    var rootPath: String
    var apiToken: String
    var userId: String
    var protocolOverride: MusicSourceProtocol?
    var isEnabled: Bool

    var effectiveProtocol: MusicSourceProtocol {
        protocolOverride ?? kind.defaultProtocol
    }

    init(
        kind: MusicSourceKind,
        name: String? = nil,
        serverURL: String = "",
        username: String = "",
        password: String = "",
        rootPath: String = "/",
        apiToken: String = "",
        userId: String = "",
        protocolOverride: MusicSourceProtocol? = nil,
        isEnabled: Bool = false
    ) {
        self.kind = kind
        self.name = name ?? kind.displayName
        self.serverURL = serverURL
        self.username = username
        self.password = password
        self.rootPath = rootPath
        self.apiToken = apiToken
        self.userId = userId
        self.protocolOverride = protocolOverride
        self.isEnabled = isEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case kind, name, serverURL, username, rootPath, userId, protocolOverride, isEnabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(MusicSourceKind.self, forKey: .kind)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? kind.displayName
        serverURL = try c.decodeIfPresent(String.self, forKey: .serverURL) ?? ""
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        rootPath = try c.decodeIfPresent(String.self, forKey: .rootPath) ?? "/"
        userId = try c.decodeIfPresent(String.self, forKey: .userId) ?? ""
        protocolOverride = try c.decodeIfPresent(MusicSourceProtocol.self, forKey: .protocolOverride)
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        password = ""
        apiToken = ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(name, forKey: .name)
        try c.encode(serverURL, forKey: .serverURL)
        try c.encode(username, forKey: .username)
        try c.encode(rootPath, forKey: .rootPath)
        try c.encode(userId, forKey: .userId)
        try c.encodeIfPresent(protocolOverride, forKey: .protocolOverride)
        try c.encode(isEnabled, forKey: .isEnabled)
    }

    var normalizedServerURL: URL? {
        let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let cleaned = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        guard let url = URL(string: cleaned),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }
}

struct SourceDirectoryItem: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let path: String
    let isFolder: Bool
    let track: CatalogTrack?
}

@MainActor
@Observable
final class MusicSourceStore {
    static let shared = MusicSourceStore()
    static let storageKey = "music.sources.configs.v1"

    private(set) var configs: [MusicSourceKind: MusicSourceConfig] = [:]
    private let defaults: UserDefaults
    private let usesKeychain: Bool
    private let secretPrefix: String

    init(
        defaults: UserDefaults = .standard,
        usesKeychain: Bool = true,
        secretPrefix: String = "com.luolihao.musicalsystem.source."
    ) {
        self.defaults = defaults
        self.usesKeychain = usesKeychain
        self.secretPrefix = secretPrefix
        load()
    }

    func config(for kind: MusicSourceKind) -> MusicSourceConfig {
        configs[kind] ?? MusicSourceConfig(kind: kind)
    }

    func isConnected(_ kind: MusicSourceKind) -> Bool {
        configs[kind]?.isEnabled == true
    }

    func statusText(for kind: MusicSourceKind) -> String {
        isConnected(kind) ? String(localized: "已连接") : kind.disconnectedStatusText
    }

    func save(_ config: MusicSourceConfig) {
        var updated = config
        updated.isEnabled = true
        configs[config.kind] = updated
        persistMetadata()
        saveSecret(updated.password, account: "\(secretPrefix)\(config.kind.rawValue).password")
        saveSecret(updated.apiToken, account: "\(secretPrefix)\(config.kind.rawValue).token")
        registerAuthHeaders(for: updated)
    }

    func remove(kind: MusicSourceKind) {
        if let existing = configs[kind], let base = existing.normalizedServerURL {
            StreamAuthRegistry.shared.removeHeaders(forPrefix: base.absoluteString)
        }
        configs.removeValue(forKey: kind)
        persistMetadata()
        deleteSecret(account: "\(secretPrefix)\(kind.rawValue).password")
        deleteSecret(account: "\(secretPrefix)\(kind.rawValue).token")
    }

    func syncStreamAuthHeaders() {
        for config in configs.values where config.isEnabled {
            registerAuthHeaders(for: config)
        }
    }

    func searchConnectedSources(query: String) async -> [CatalogTrack] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return [] }
        let enabledConfigs = configs.values.filter(\.isEnabled)
        guard !enabledConfigs.isEmpty else { return [] }
        syncStreamAuthHeaders()

        return await withTaskGroup(of: [CatalogTrack].self) { group in
            for config in enabledConfigs {
                group.addTask {
                    switch config.effectiveProtocol {
                    case .subsonic:
                        return (try? await OpenSubsonicClient.shared.fetchTracks(config: config, query: keyword)) ?? []
                    case .emby, .jellyfin:
                        return (try? await EmbyJellyfinClient.shared.fetchAudioTracks(config: config, query: keyword)) ?? []
                    case .googleDrive:
                        return (try? await GoogleDriveClient.shared.fetchAudioFiles(config: config, query: keyword)) ?? []
                    case .webdav, .appleMusic, .spotify:
                        return []
                    }
                }
            }
            var merged: [CatalogTrack] = []
            for await batch in group {
                merged.append(contentsOf: batch)
            }
            return merged
        }
    }

    private func registerAuthHeaders(for config: MusicSourceConfig) {
        switch config.effectiveProtocol {
        case .webdav:
            guard let base = config.normalizedServerURL, !config.username.isEmpty else { return }
            let raw = "\(config.username):\(config.password)"
            let token = Data(raw.utf8).base64EncodedString()
            StreamAuthRegistry.shared.register(
                headers: ["Authorization": "Basic \(token)"],
                forPrefix: base.absoluteString
            )
        case .googleDrive:
            guard !config.apiToken.isEmpty else { return }
            StreamAuthRegistry.shared.register(
                headers: ["Authorization": "Bearer \(config.apiToken)"],
                forPrefix: "https://www.googleapis.com/drive/v3/files/"
            )
        case .emby, .jellyfin:
            guard let base = config.normalizedServerURL, !config.apiToken.isEmpty else { return }
            StreamAuthRegistry.shared.register(
                headers: ["X-Emby-Token": config.apiToken],
                forPrefix: base.absoluteString
            )
        case .subsonic, .appleMusic, .spotify:
            break
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode([MusicSourceConfig].self, from: data) else {
            return
        }
        var loaded: [MusicSourceKind: MusicSourceConfig] = [:]
        for var item in decoded {
            item.password = readSecret(account: "\(secretPrefix)\(item.kind.rawValue).password") ?? ""
            item.apiToken = readSecret(account: "\(secretPrefix)\(item.kind.rawValue).token") ?? ""
            loaded[item.kind] = item
        }
        configs = loaded
        syncStreamAuthHeaders()
    }

    private func persistMetadata() {
        let ordered = MusicSourceKind.allCases.compactMap { configs[$0] }
        if let data = try? JSONEncoder().encode(ordered) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    private func saveSecret(_ value: String, account: String) {
        guard !value.isEmpty else {
            deleteSecret(account: account)
            return
        }
        guard usesKeychain else {
            defaults.set(value, forKey: account)
            return
        }
        let encoded = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.luolihao.musicalsystem.sources",
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = encoded
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    private func readSecret(account: String) -> String? {
        guard usesKeychain else {
            return defaults.string(forKey: account)
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.luolihao.musicalsystem.sources",
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func deleteSecret(account: String) {
        guard usesKeychain else {
            defaults.removeObject(forKey: account)
            return
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.luolihao.musicalsystem.sources",
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
