import Foundation
import Observation
import Security

enum MusicSourceSection: String, CaseIterable, Sendable {
    case musicServers
    case cloudDrives
    case streaming
}

enum MusicSourceProtocol: String, Codable, Hashable, Sendable {
    case subsonic
    case emby
    case jellyfin
    case webdav
    case googleDrive
    case appleMusic
}

enum MusicSourceKind: String, CaseIterable, Identifiable, Codable, Sendable {
    // NAS 与自建音乐服务器
    case navidrome
    case subsonic
    case airsonic
    case jellyfin
    case emby
    case fnos
    case synology
    case zspace
    case ugreen
    case qnap

    // 网盘与 WebDAV（按具体服务独立列出）
    case alist
    case jianguoyun
    case pan123
    case pikpak
    case nextcloud
    case owncloud
    case infinicloud
    case koofr
    case webdav

    // 官方曲库
    case appleMusic

    // 保留旧枚举值以兼容历史持久化数据，不在界面展示
    case googleDrive

    var id: String { rawValue }

    var isVisibleInUI: Bool {
        self != .googleDrive
    }

    var section: MusicSourceSection {
        switch self {
        case .navidrome, .subsonic, .airsonic, .jellyfin, .emby, .fnos, .synology, .zspace, .ugreen, .qnap:
            return .musicServers
        case .alist, .jianguoyun, .pan123, .pikpak, .nextcloud, .owncloud, .infinicloud, .koofr, .webdav, .googleDrive:
            return .cloudDrives
        case .appleMusic:
            return .streaming
        }
    }

    var displayName: String {
        switch self {
        case .navidrome: return "Navidrome"
        case .subsonic: return "Subsonic"
        case .airsonic: return "Airsonic"
        case .jellyfin: return "Jellyfin"
        case .emby: return "Emby"
        case .fnos: return String(localized: "飞牛")
        case .synology: return String(localized: "群晖")
        case .zspace: return String(localized: "极空间")
        case .ugreen: return String(localized: "绿联 NAS")
        case .qnap: return String(localized: "威联通")
        case .alist: return "AList"
        case .jianguoyun: return String(localized: "坚果云")
        case .pan123: return String(localized: "123 云盘")
        case .pikpak: return "PikPak"
        case .nextcloud: return "Nextcloud"
        case .owncloud: return "ownCloud"
        case .infinicloud: return "InfiniCLOUD"
        case .koofr: return "Koofr"
        case .webdav: return String(localized: "通用 WebDAV")
        case .appleMusic: return "Apple Music"
        case .googleDrive: return "Google Drive"
        }
    }

    var systemImage: String {
        switch self {
        case .navidrome: return "house"
        case .subsonic: return "server.rack"
        case .airsonic: return "dot.radiowaves.left.and.right"
        case .jellyfin: return "play.rectangle.on.rectangle"
        case .emby: return "play.square.stack"
        case .fnos: return "externaldrive.connected.to.line.below"
        case .synology: return "internaldrive"
        case .zspace: return "cube.box"
        case .ugreen: return "externaldrive.badge.wifi"
        case .qnap: return "opticaldiscdrive"
        case .alist: return "square.stack.3d.up"
        case .jianguoyun: return "cloud"
        case .pan123: return "icloud"
        case .pikpak: return "bolt.horizontal.icloud"
        case .nextcloud: return "cloud.fill"
        case .owncloud: return "externaldrive.fill.badge.icloud"
        case .infinicloud: return "infinity.circle"
        case .koofr: return "folder.badge.person.crop"
        case .webdav: return "globe"
        case .appleMusic: return "music.note"
        case .googleDrive: return "triangle.fill"
        }
    }

    var disconnectedStatusText: String {
        switch self {
        case .appleMusic, .googleDrive:
            return String(localized: "未连接")
        default:
            return String(localized: "未启用")
        }
    }

    /// 具备官方固定 WebDAV 入口的服务在首次配置时自动预填地址，只需填账号密码。
    var defaultServerURL: String? {
        switch self {
        case .jianguoyun: return "https://dav.jianguoyun.com/dav/"
        case .pan123: return "https://webdav.123pan.cn/webdav"
        case .pikpak: return "https://dav.mypikpak.com"
        case .koofr: return "https://app.koofr.net/dav/Koofr"
        default: return nil
        }
    }

    var placeholderURL: String {
        switch self {
        case .navidrome: return "http://192.168.1.10:4533"
        case .subsonic: return "https://music.example.com:4040"
        case .airsonic: return "https://music.example.com:4040"
        case .emby: return "http://192.168.1.10:8096"
        case .jellyfin: return "http://192.168.1.10:8096"
        case .fnos: return "http://192.168.1.10:5666/dav"
        case .synology: return "https://nas.example.com:5006"
        case .zspace: return "http://192.168.1.10:5055"
        case .ugreen: return "http://192.168.1.10:5005"
        case .qnap: return "https://nas.example.com:5001"
        case .alist: return "http://192.168.1.10:5244/dav"
        case .jianguoyun: return "https://dav.jianguoyun.com/dav/"
        case .pan123: return "https://webdav.123pan.cn/webdav"
        case .pikpak: return "https://dav.mypikpak.com"
        case .nextcloud: return "https://cloud.example.com/remote.php/dav/files/user/"
        case .owncloud: return "https://cloud.example.com/remote.php/dav/files/user/"
        case .infinicloud: return "https://your-host.teracloud.jp/dav/"
        case .koofr: return "https://app.koofr.net/dav/Koofr"
        case .webdav: return "https://dav.example.com/music"
        case .googleDrive: return "https://www.googleapis.com/drive/v3"
        case .appleMusic: return ""
        }
    }

    var defaultProtocol: MusicSourceProtocol {
        switch self {
        case .navidrome, .subsonic, .airsonic: return .subsonic
        case .emby: return .emby
        case .jellyfin: return .jellyfin
        case .fnos, .synology, .zspace, .ugreen, .qnap,
             .alist, .jianguoyun, .pan123, .pikpak, .nextcloud, .owncloud, .infinicloud, .koofr, .webdav:
            return .webdav
        case .googleDrive: return .googleDrive
        case .appleMusic: return .appleMusic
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
                    case .webdav, .appleMusic:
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
        case .subsonic, .appleMusic:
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
