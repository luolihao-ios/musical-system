import SwiftUI

@MainActor
struct SourceConfigSheet: View {
    let kind: MusicSourceKind
    var prefilledURL: String? = nil
    @Bindable var store: MusicSourceStore = .shared
    @Environment(\.dismiss) private var dismiss

    @State private var serverURL = ""
    @State private var username = ""
    @State private var password = ""
    @State private var spotifyClientID = ""
    @State private var isTesting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if kind == .appleMusic {
                    appleMusicSection
                } else if kind == .spotify {
                    spotifySection
                } else {
                    serverConfigSection
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task { await testAndSave() }
                    } label: {
                        HStack {
                            Spacer()
                            if isTesting {
                                ProgressView().padding(.trailing, 6)
                            }
                            Text(primaryActionTitle)
                                .fontWeight(.semibold)
                            Spacer()
                        }
                    }
                    .disabled(isTesting)

                    if store.isConnected(kind) {
                        Button("断开并移除", role: .destructive) {
                            store.remove(kind: kind)
                            ToastCenter.shared.show(String(localized: "已断开音乐源"), systemImage: "trash")
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(kind.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear { loadExisting() }
        }
    }

    private var primaryActionTitle: String {
        switch kind {
        case .appleMusic: return String(localized: "授权并启用")
        case .spotify: return String(localized: "登录 Spotify 账号")
        default: return String(localized: "测试并保存")
        }
    }

    private var serverConfigSection: some View {
        Section("连接信息") {
            TextField(kind.placeholderURL, text: $serverURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            TextField("用户名", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("密码", text: $password)
        }
    }

    private var spotifySection: some View {
        Section {
            Text("登录您的 Spotify 账号，一键导入收藏曲库并在爱乐之城中缓存与播放。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if SpotifySourceService.bundledClientID.isEmpty {
                TextField("Spotify Client ID", text: $spotifyClientID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        } header: {
            Text("Spotify")
        } footer: {
            if SpotifySourceService.bundledClientID.isEmpty {
                Text("可在 Spotify Developer Dashboard 免费创建应用，回调地址填写 musemusic://spotify-callback。")
            }
        }
    }

    private var appleMusicSection: some View {
        Section {
            Text("通过 Apple 官方 MusicKit 连接您的 Apple Music 会员曲库，授权后可在「源」中直接检索并完整播放。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } header: {
            Text("Apple MusicKit")
        }
    }

    private func loadExisting() {
        let existing = store.config(for: kind)
        serverURL = prefilledURL ?? existing.serverURL
        username = existing.username
        password = existing.password
        spotifyClientID = existing.userId.isEmpty ? SpotifySourceService.bundledClientID : existing.userId
    }

    private func testAndSave() async {
        errorMessage = nil
        isTesting = true
        defer { isTesting = false }

        var candidate = MusicSourceConfig(
            kind: kind,
            name: kind.displayName,
            serverURL: serverURL,
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password,
            rootPath: "/",
            apiToken: "",
            userId: "",
            protocolOverride: nil,
            isEnabled: true
        )

        do {
            switch candidate.effectiveProtocol {
            case .subsonic:
                guard candidate.normalizedServerURL != nil else {
                    throw NSError(domain: "SourceConfig", code: 1, userInfo: [NSLocalizedDescriptionKey: String(localized: "请输入有效的 http 或 https 服务器地址")])
                }
                try await OpenSubsonicClient.shared.ping(config: candidate)
            case .webdav:
                guard candidate.normalizedServerURL != nil else {
                    throw NSError(domain: "SourceConfig", code: 1, userInfo: [NSLocalizedDescriptionKey: String(localized: "请输入有效的 WebDAV 地址")])
                }
                try await WebDAVClient.shared.testConnection(config: candidate)
            case .emby, .jellyfin:
                guard candidate.normalizedServerURL != nil else {
                    throw NSError(domain: "SourceConfig", code: 1, userInfo: [NSLocalizedDescriptionKey: String(localized: "请输入有效的服务器地址")])
                }
                let session = try await EmbyJellyfinClient.shared.authenticate(config: candidate)
                candidate.apiToken = session.accessToken
                candidate.userId = session.userId
            case .googleDrive:
                try await GoogleDriveClient.shared.testConnection(config: candidate)
            case .appleMusic:
                let ok = await AppleMusicSourceService.shared.authorizeAndRefresh()
                guard ok else {
                    throw NSError(
                        domain: "MusicKit",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: AppleMusicSourceService.shared.errorMessage ?? String(localized: "Apple Music 授权失败")]
                    )
                }
            case .spotify:
                let auth = try await SpotifySourceService.shared.signInAndSync(clientIDOverride: spotifyClientID)
                candidate.apiToken = auth.accessToken
                candidate.password = auth.refreshToken
                candidate.userId = auth.clientID
            }
            store.save(candidate)
            ToastCenter.shared.show(String(localized: "音乐源已连接"), systemImage: "checkmark.circle.fill")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
