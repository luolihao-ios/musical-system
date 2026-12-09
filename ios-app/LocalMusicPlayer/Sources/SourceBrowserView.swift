import SwiftUI

@MainActor
struct SourceBrowserView: View {
    let kind: MusicSourceKind
    @Bindable var library: LibraryModel
    var currentPath: String = "/"
    @Bindable var store: MusicSourceStore = .shared
    @State private var items: [SourceDirectoryItem] = []
    @State private var tracks: [CatalogTrack] = []
    @State private var appleMusic: AppleMusicSourceService = .shared
    @State private var spotify: SpotifySourceService = .shared
    @State private var resolvingSpotifyID: String?
    @State private var query = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showConfigSheet = false

    private var config: MusicSourceConfig { store.config(for: kind) }

    var body: some View {
        List {
            if isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在加载云端曲库…")
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            } else if let errorMessage {
                VStack(alignment: .leading, spacing: 10) {
                    Text(errorMessage).font(.subheadline).foregroundStyle(.red)
                    Button("重新加载") { Task { await loadContent() } }
                }
            } else if kind == .appleMusic {
                appleMusicContent
            } else if kind == .spotify {
                spotifyContent
            } else if config.effectiveProtocol == .webdav {
                webdavContent
            } else {
                trackListContent
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(RefreshBackdrop())
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 72) }
        .navigationTitle(currentPath == "/" ? config.name : (currentPath as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: Text("搜索云端歌曲或文件夹"))
        .onSubmit(of: .search) {
            Task { await loadContent(forceRefresh: true) }
        }
        .refreshable {
            await loadContent(forceRefresh: true)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showConfigSheet = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .accessibilityLabel("配置音乐源")
            }
        }
        .sheet(isPresented: $showConfigSheet, onDismiss: {
            Task { await loadContent() }
        }) {
            SourceConfigSheet(kind: kind, store: store)
        }
        .task { await loadContent() }
    }

    @ViewBuilder
    private var webdavContent: some View {
        let filteredItems = items.filter { item in
            query.isEmpty || item.name.localizedStandardContains(query)
        }
        if filteredItems.isEmpty {
            ContentUnavailableView("当前目录暂无音频文件", systemImage: "folder")
        } else {
            let folderItems = filteredItems.filter(\.isFolder)
            let songTracks = filteredItems.compactMap(\.track)
            ForEach(folderItems) { folder in
                NavigationLink {
                    SourceBrowserView(kind: kind, library: library, currentPath: folder.path, store: store)
                } label: {
                    Label(folder.name, systemImage: "folder.fill")
                }
            }
            ForEach(songTracks) { track in
                trackRow(track, in: songTracks)
            }
        }
    }

    @ViewBuilder
    private var trackListContent: some View {
        if tracks.isEmpty {
            ContentUnavailableView("暂无可播放曲目", systemImage: "music.note")
        } else {
            ForEach(tracks) { track in
                trackRow(track, in: tracks)
            }
        }
    }

    @ViewBuilder
    private var appleMusicContent: some View {
        if appleMusic.results.isEmpty {
            ContentUnavailableView("输入关键词搜索 Apple Music 曲库", systemImage: "music.note")
        } else {
            let previewTracks = appleMusic.results.compactMap(\.previewCatalogTrack)
            if appleMusic.hasCheckedSubscription && !appleMusic.hasActiveSubscription {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(PlayerTheme.accent)
                    Text("当前 Apple ID 未开通 Apple Music 会员，暂仅支持 30 秒试听；开通会员后可完整播放")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            ForEach(appleMusic.results) { item in
                let previewTrack = item.previewCatalogTrack
                let isCurrent = previewTrack.map { library.currentTrackID == $0.previewID } ?? false
                Button {
                    Task { await playAppleMusicItem(item, previewQueue: previewTracks, isCurrent: isCurrent) }
                } label: {
                    HStack(spacing: 12) {
                        CachedRemoteImage(url: item.artworkURL, cornerRadius: 8, maxPixelSize: 160)
                            .frame(width: 46, height: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .foregroundStyle(isCurrent ? PlayerTheme.accent : .primary)
                                .lineLimit(1)
                            Text(item.artistName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if !appleMusic.hasActiveSubscription && item.previewURL != nil {
                            Text("试听")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(PlayerTheme.accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(PlayerTheme.accent.opacity(0.12), in: Capsule())
                        }
                        if let previewTrack, library.catalogPreviewLoadingID == previewTrack.id {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: (isCurrent && library.isCurrentTrackPlaying) ? "pause.circle.fill" : "play.circle")
                                .font(.title3)
                                .foregroundStyle((isCurrent || item.previewURL != nil || appleMusic.hasActiveSubscription) ? PlayerTheme.accent : .secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func playAppleMusicItem(
        _ item: AppleMusicCatalogItem,
        previewQueue: [CatalogTrack],
        isCurrent: Bool
    ) async {
        if appleMusic.hasActiveSubscription {
            library.pausePlayback()
            if await appleMusic.playFull(item: item) {
                return
            }
        }
        if let previewTrack = item.previewCatalogTrack {
            if !isCurrent {
                NotificationCenter.default.post(name: .openNowPlayingPanel, object: nil)
            }
            try? await library.toggleCatalogPreview(previewTrack, in: previewQueue)
        } else {
            ToastCenter.shared.show(
                String(localized: "该曲目暂无试听片段，开通 Apple Music 会员后可完整播放"),
                systemImage: "music.note"
            )
        }
    }

    private func trackRow(_ track: CatalogTrack, in queue: [CatalogTrack]) -> some View {
        let isCurrent = library.currentTrackID == track.previewID
        return Button {
            if !isCurrent {
                NotificationCenter.default.post(name: .openNowPlayingPanel, object: nil)
            }
            Task { try? await library.toggleCatalogPreview(track, in: queue) }
        } label: {
            HStack(spacing: 12) {
                CachedRemoteImage(url: track.artworkURL, cornerRadius: 8, maxPixelSize: 160)
                    .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .foregroundStyle(isCurrent ? PlayerTheme.accent : .primary)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if library.catalogPreviewLoadingID == track.id {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: (isCurrent && library.isCurrentTrackPlaying) ? "pause.circle.fill" : "play.circle")
                        .font(.title3)
                        .foregroundStyle(isCurrent ? PlayerTheme.accent : .secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var spotifyContent: some View {
        let filtered = spotify.tracks.filter { item in
            let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
            return q.isEmpty
                || item.title.localizedStandardContains(q)
                || item.artistName.localizedStandardContains(q)
        }
        if filtered.isEmpty {
            ContentUnavailableView("暂无导入的 Spotify 曲目", systemImage: "music.note")
        } else {
            ForEach(filtered) { item in
                Button {
                    Task { await playSpotifyItem(item) }
                } label: {
                    HStack(spacing: 12) {
                        CachedRemoteImage(url: item.artworkURL, cornerRadius: 8, maxPixelSize: 160)
                            .frame(width: 46, height: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).lineLimit(1)
                            Text(item.artistName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if resolvingSpotifyID == item.id {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "play.circle")
                                .font(.title3)
                                .foregroundStyle(PlayerTheme.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func playSpotifyItem(_ item: SpotifyTrackItem) async {
        resolvingSpotifyID = item.id
        defer { resolvingSpotifyID = nil }
        if let playable = await spotify.resolvePlayableTrack(for: item, isPro: ProEntitlementStore.shared.isPro) {
            NotificationCenter.default.post(name: .openNowPlayingPanel, object: nil)
            try? await library.toggleCatalogPreview(playable, in: [playable])
        } else {
            ToastCenter.shared.show(String(localized: "暂未匹配到可播放音源"), systemImage: "music.note")
        }
    }

    private func loadContent(forceRefresh: Bool = false) async {
        // Apple Music / Spotify 已有缓存且非强制刷新时直接展示，不再转圈重新请求
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !forceRefresh && config.effectiveProtocol == .appleMusic && trimmedQuery.isEmpty && !appleMusic.results.isEmpty {
            await appleMusic.search(term: "Pop", forceRefresh: false)
            return
        }
        if !forceRefresh && config.effectiveProtocol == .spotify && spotify.hasLoadedOnce && !spotify.tracks.isEmpty {
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        store.syncStreamAuthHeaders()

        do {
            switch config.effectiveProtocol {
            case .webdav:
                items = try await WebDAVClient.shared.listDirectory(config: config, path: currentPath)
            case .subsonic:
                tracks = try await OpenSubsonicClient.shared.fetchTracks(config: config, query: query)
            case .emby, .jellyfin:
                tracks = try await EmbyJellyfinClient.shared.fetchAudioTracks(config: config, query: query)
            case .googleDrive:
                tracks = try await GoogleDriveClient.shared.fetchAudioFiles(config: config, query: query)
            case .appleMusic:
                await appleMusic.search(term: trimmedQuery.isEmpty ? "Pop" : trimmedQuery, forceRefresh: forceRefresh)
                errorMessage = appleMusic.errorMessage
            case .spotify:
                try await spotify.fetchLibrary(
                    accessToken: config.apiToken,
                    refreshToken: config.password,
                    clientID: config.userId,
                    forceRefresh: forceRefresh
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
