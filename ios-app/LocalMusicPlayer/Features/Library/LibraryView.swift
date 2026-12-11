import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Bindable var model: LibraryModel
    var categoriesOnly = false
    var personalLibrary = false
    var title: LocalizedStringKey? = nil
    var isRootTab = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.openURL) private var openURL

    @State private var showDocumentPicker = false
    @State private var showMusicFolderPicker = false
    @State private var sortedByTitle = false

    private var displayedTracks: [TrackSnapshot] {
        let tracks = model.filteredTracks
        return sortedByTitle ? tracks.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } : tracks
    }

    var body: some View {
        VStack(spacing: 0) {
            if isRootTab {
                rootLibraryHeader
            }
            Group {
                if categoriesOnly {
                    VStack {
                        libraryEntrances.frame(maxHeight: horizontalSizeClass == .regular ? 400 : 150)
                        Spacer()
                    }
                } else if model.tracks.isEmpty && !personalLibrary {
                    emptyLibrary
                } else {
                    List {
                        if personalLibrary {
                            Section {
                                libraryEntrances
                                    .listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0))
                                    .listRowSeparator(.hidden)
                                    .listRowBackground(Color.clear)
                                if !model.tracks.isEmpty {
                                    transferAppCompactBanner
                                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 8, trailing: 16))
                                        .listRowSeparator(.hidden)
                                        .listRowBackground(Color.clear)
                                }
                            } header: {
                                Text("音乐库")
                            }
                        }
                        if model.tracks.isEmpty {
                            emptyLibrary
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        } else {
                            Section {
                                ForEach(displayedTracks) { track in
                                    trackRow(track)
                                }
                            } header: {
                                HStack {
                                    Text("\(String(localized: "全部歌曲")) · \(displayedTracks.count)")
                                    Spacer()
                                    Menu {
                                        Button("导入顺序") { sortedByTitle = false }
                                        Button("歌曲名称") { sortedByTitle = true }
                                    } label: {
                                        Image(systemName: "line.3.horizontal.decrease")
                                    }
                                    .accessibilityLabel("歌曲排序")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .accessibilityIdentifier("personal.library")
                }
            }
        }
        .navigationTitle(title ?? (personalLibrary ? "我的" : categoriesOnly ? "音乐库" : ""))
        .navigationBarTitleDisplayMode(isRootTab ? .automatic : .inline)
        .toolbar(isRootTab ? .hidden : .visible, for: .navigationBar)
        .background(RefreshBackdrop())
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 72) }
        .toolbar {
            if !isRootTab {
                ToolbarItem(placement: .topBarTrailing) {
                    importMenu.accessibilityIdentifier("personal.import")
                }
            }
        }
        .overlay {
            if model.isImporting {
                ProgressView("正在整理本地音乐…")
                    .padding(22)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .sheet(isPresented: $showDocumentPicker) {
            DocumentPickerView { files in
                showDocumentPicker = false
                Task { await model.importFiles(files) }
            }
        }
        .overlay(alignment: .bottom) {
            if model.isCompletingResources { Text(model.coverSearchMessage).font(.caption).padding(10).background(.regularMaterial, in: Capsule()).allowsHitTesting(false) }
        }
        .sheet(isPresented: $showMusicFolderPicker) {
            MusicFolderPickerView { urls in
                showMusicFolderPicker = false
                guard let url = urls.first else { return }
                do {
                    try AuthorizedMusicFolderAccess.save(url)
                    Task { await model.scanLocalAudio() }
                } catch {
                    model.showImportError(String(format: NSLocalizedString("无法获得文件夹访问权限：%@", comment: "文件夹访问失败"), error.localizedDescription))
                }
            }
        }
        .alert(
            "无法导入",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.clearError() } }
            )
        ) {
            Button("好", role: .cancel) { model.clearError() }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert(
            "未获音乐资料库权限",
            isPresented: $model.systemPermissionDenied
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text("仍可继续使用“文件”导入本地音乐。")
        }
    }

    private var importMenu: some View {
        ImportMenu(
            importFiles: { showDocumentPicker = true },
            scanLocalAudio: { Task { await model.scanLocalAudio() } },
            authorizeMusicFolder: { showMusicFolderPicker = true }
        )
    }

    private var rootLibraryHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(title ?? "我的音乐")
                .font(.largeTitle.bold())
            Spacer(minLength: 0)
            importMenu
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PlayerTheme.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.45), lineWidth: 0.75))
                .accessibilityIdentifier("personal.import")
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var emptyLibrary: some View {
        VStack(spacing: 14) {
            ContentUnavailableView {
                Label("还没有本地音乐", systemImage: "music.note.list")
            } description: {
                Text("从“文件”或设备音乐资料库导入")
            } actions: {
                importMenu.buttonStyle(.borderedProminent)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], spacing: 8) {
                importShortcut("从“文件”导入", icon: "folder") { showDocumentPicker = true }
                importShortcut("扫描本地音频", icon: "waveform") { Task { await model.scanLocalAudio() } }
                importShortcut("授权音乐文件夹", icon: "checkmark.shield") { showMusicFolderPicker = true }
            }
            transferAppEmptyCard
        }
    }

    private var transferAppEmptyCard: some View {
        Button {
            openURL(CompanionTransferApp.storeURL)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.left.arrow.right.circle.fill")
                    .font(.title2)
                    .foregroundStyle(PlayerTheme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text("使用 iYue file transfer 导入")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PlayerTheme.accent)
                    Text("电脑与手机无线传歌 · 前往 App Store 获取 iYue file transfer")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PlayerTheme.accent)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(PlayerTheme.accent.opacity(0.28), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, personalLibrary ? 0 : 16)
        .accessibilityIdentifier("library.transferApp.link")
    }

    private var transferAppCompactBanner: some View {
        Button {
            openURL(CompanionTransferApp.storeURL)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.left.arrow.right.circle.fill")
                    .foregroundStyle(PlayerTheme.accent)
                Text("从电脑快速无线传歌？")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("使用 iYue file transfer 导入")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PlayerTheme.accent)
                    .underline()
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(PlayerTheme.accent)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("library.transferApp.banner")
    }

    private func importShortcut(_ label: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.headline).foregroundStyle(PlayerTheme.accent)
                Text(label).font(.caption).multilineTextAlignment(.center)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
    }

    private var libraryEntrances: some View {
        Group {
            if personalLibrary {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: horizontalSizeClass == .regular ? 144 : 68), spacing: 8)], spacing: 8) {
                    libraryEntranceItems
                }
                .padding(.horizontal, 16)
            } else if horizontalSizeClass == .regular {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 16)], spacing: 16) {
                        libraryEntranceItems
                    }
                    .padding(24)
                }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) { libraryEntranceItems }
                        .padding(.horizontal)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var libraryEntranceItems: some View {
        Group {
                if personalLibrary {
                    NavigationLink {
                        LibraryTracksView(title: String(localized: "全部歌曲"), tracks: displayedTracks, model: model)
                    } label: {
                        LibraryEntranceCard(title: String(localized: "歌曲"), systemImage: "music.note",
                                            countText: "\(model.tracks.count)", compact: true)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(LibraryGroupKind.allCases) { kind in
                    NavigationLink {
                        LibraryGroupsView(
                            title: kind.title,
                            groups: model.groups(for: kind),
                            model: model
                        )
                    } label: {
                        LibraryEntranceCard(
                            title: kind.title,
                            systemImage: kind.systemImage,
                            countText: "\(model.groups(for: kind).count)",
                            compact: personalLibrary
                        )
                    }
                    .buttonStyle(.plain)
                }
                if !personalLibrary {
                    NavigationLink {
                    LibraryTracksView(
                        title: String(localized: "最近播放"),
                        tracks: model.recentlyPlayed,
                        model: model
                    )
                } label: {
                    LibraryEntranceCard(
                        title: String(localized: "最近播放"),
                        systemImage: "clock.arrow.circlepath",
                        countText: String(format: NSLocalizedString("%lld 首", comment: "歌曲数量"), Int64(model.recentlyPlayed.count))
                    )
                }
                    .buttonStyle(.plain)
                }
        }
    }

    @ViewBuilder
    private func trackRow(_ track: TrackSnapshot) -> some View {
        TrackRow(
            track: track,
            isCurrent: model.currentTrackID == track.id,
            isPlaying: model.isCurrentTrackPlaying
        ) {
            NotificationCenter.default.post(name: .showMiniPlayer, object: nil)
            Task { try? await model.play(track, in: displayedTracks) }
        } toggleLike: {
            try? model.toggleLike(track)
        } delete: {
            try? model.delete(track)
        }
    }
}

private struct LibraryEntranceCard: View {
    let title: String
    let systemImage: String
    let countText: String
    var compact = false

    var body: some View {
        VStack(alignment: compact ? .center : .leading, spacing: compact ? 6 : 12) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(PlayerTheme.accent)
            Text(title)
                .font(compact ? .caption.weight(.semibold) : .headline)
                .lineLimit(2)
            Text(countText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(width: compact ? nil : 112, alignment: .leading)
        .frame(maxWidth: compact ? .infinity : nil)
        .padding(compact ? 8 : 14)
        .background(
            Color(uiColor: .systemGray6),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
    }
}

private struct LibraryGroupsView: View {
    let title: String
    let groups: [LibraryTrackGroup]
    @Bindable var model: LibraryModel

    var body: some View {
        List(groups) { group in
            NavigationLink {
                LibraryTracksView(
                    title: group.title,
                    tracks: group.tracks,
                    model: model
                )
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.title)
                    Text("\(group.tracks.count) \(String(localized: "首"))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(title)
        .scrollContentBackground(.hidden)
        .background(RefreshBackdrop())
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 72) }
        .overlay {
            if groups.isEmpty {
                ContentUnavailableView(
                    String(format: NSLocalizedString("暂无%@", comment: "分类为空"), title),
                    systemImage: "music.note.list"
                )
            }
        }
    }
}

struct LibraryTracksView: View {
    let title: String
    let tracks: [TrackSnapshot]
    @Bindable var model: LibraryModel

    var body: some View {
        List(tracks) { track in
            TrackRow(
                track: track,
                isCurrent: model.currentTrackID == track.id,
                isPlaying: model.isCurrentTrackPlaying
            ) {
                NotificationCenter.default.post(name: .showMiniPlayer, object: nil)
                if track.sourceKind == .onlinePreview {
                    NotificationCenter.default.post(name: .openNowPlayingPanel, object: nil)
                    Task { await model.playOnlineHistoryTrack(track, in: tracks) }
                } else {
                    Task { try? await model.play(track, in: tracks) }
                }
            } toggleLike: {
                if track.sourceKind == .onlinePreview {
                    let liked = OnlineHistoryStore.shared.toggleFavorite(track)
                    ToastCenter.shared.show(liked ? String(localized: "已收藏") : String(localized: "已取消收藏"), systemImage: liked ? "heart.fill" : "heart")
                } else {
                    try? model.toggleLike(track)
                }
            } delete: {
                if track.sourceKind == .onlinePreview {
                    OnlineHistoryStore.shared.removeFavorite(track.id)
                } else {
                    try? model.delete(track)
                }
            }
        }
        .navigationTitle(title)
        .scrollContentBackground(.hidden)
        .background(RefreshBackdrop())
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 72) }
        .overlay {
            if tracks.isEmpty {
                ContentUnavailableView(
                    "暂无歌曲",
                    systemImage: "music.note"
                )
            }
        }
    }
}

struct TrackRow: View {
    let track: TrackSnapshot
    let isCurrent: Bool
    let isPlaying: Bool
    let play: () -> Void
    let toggleLike: () -> Void
    let delete: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Button(action: play) {
                HStack(spacing: 12) {
                    ArtworkView(path: track.artworkReference)
                        .frame(width: 52, height: 52)
                        .overlay(alignment: .bottomTrailing) {
                            if isCurrent {
                                Image(
                                    systemName: isPlaying
                                        ? "speaker.wave.2.fill"
                                        : "pause.fill"
                                )
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(5)
                                .background(PlayerTheme.accent, in: Circle())
                                .accessibilityHidden(true)
                            }
                        }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(
                                isCurrent ? PlayerTheme.accent : Color.primary
                            )
                            .lineLimit(1)
                        Text(
                            [track.artist, track.displayAlbum]
                                .filter { !$0.isEmpty }
                                .joined(separator: " · ")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        if track.sourceKind == .onlinePreview {
                            Text(track.isShortPreview ? String(localized: "30秒试听") : String(localized: "在线"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(PlayerTheme.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(PlayerTheme.accent.opacity(0.12), in: Capsule())
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(spacing: 2) {
                Button(role: .destructive, action: delete) {
                    Image(systemName: "trash")
                        .foregroundStyle(.red)
                        .frame(width: 38, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("删除歌曲")

                Button(action: toggleLike) {
                    Image(systemName: track.isLiked ? "heart.fill" : "heart")
                        .foregroundStyle(
                            track.isLiked ? PlayerTheme.accent : Color.secondary
                        )
                        .frame(width: 38, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(track.isLiked ? String(localized: "取消收藏") : String(localized: "收藏"))
            }
        }
        .opacity(track.isAvailable ? 1 : 0.45)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                delete()
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }
}
