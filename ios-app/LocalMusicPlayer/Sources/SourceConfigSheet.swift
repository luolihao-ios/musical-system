import SwiftUI

@MainActor
struct SourceConfigSheet: View {
    let kind: MusicSourceKind
    var prefilledURL: String? = nil
    @Bindable var store: MusicSourceStore = .shared
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var serverURL = ""
    @State private var username = ""
    @State private var password = ""
    @State private var rootPath = "/"
    @State private var apiToken = ""
    @State private var userId = ""
    @State private var selectedProtocol: MusicSourceProtocol = .webdav
    @State private var isTesting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if kind == .appleMusic {
                    appleMusicSection
                } else if kind == .googleDrive {
                    googleDriveSection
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
                            Text(kind == .appleMusic ? String(localized: "授权并启用") : String(localized: "测试并保存"))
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

    private var serverConfigSection: some View {
        Group {
            Section("连接信息") {
                TextField("显示名称", text: $name)
                if kind.supportsProtocolToggle {
                    Picker("接入协议", selection: $selectedProtocol) {
                        Text("WebDAV").tag(MusicSourceProtocol.webdav)
                        Text("Subsonic").tag(MusicSourceProtocol.subsonic)
                    }
                }
                TextField(kind.placeholderURL, text: $serverURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                TextField("用户名", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("密码", text: $password)
                if selectedProtocol == .webdav {
                    TextField("根目录路径（例如 /）", text: $rootPath)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            if selectedProtocol == .emby || selectedProtocol == .jellyfin {
                Section("可选访问令牌") {
                    SecureField("API Key / Token（留空则用账号密码登录）", text: $apiToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("User ID（配合 API Key 使用）", text: $userId)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
        }
    }

    private var googleDriveSection: some View {
        Section {
            TextField("显示名称", text: $name)
            SecureField("Google Drive OAuth Access Token", text: $apiToken)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("限定文件夹 ID（可选，留空遍历全部音频）", text: $rootPath)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } header: {
            Text("Google Drive")
        } footer: {
            Text("请输入拥有只读 drive.readonly 权限的 OAuth Access Token，应用将直连官方 Drive API 拉取您的云端音频列表。")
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
        name = existing.name
        serverURL = prefilledURL ?? existing.serverURL
        username = existing.username
        password = existing.password
        rootPath = existing.rootPath
        apiToken = existing.apiToken
        userId = existing.userId
        selectedProtocol = existing.effectiveProtocol
    }

    private func testAndSave() async {
        errorMessage = nil
        isTesting = true
        defer { isTesting = false }

        var candidate = MusicSourceConfig(
            kind: kind,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? kind.displayName : name,
            serverURL: serverURL,
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password,
            rootPath: rootPath,
            apiToken: apiToken.trimmingCharacters(in: .whitespacesAndNewlines),
            userId: userId.trimmingCharacters(in: .whitespacesAndNewlines),
            protocolOverride: kind.supportsProtocolToggle ? selectedProtocol : nil,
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
            }
            store.save(candidate)
            ToastCenter.shared.show(String(localized: "音乐源已连接"), systemImage: "checkmark.circle.fill")
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
