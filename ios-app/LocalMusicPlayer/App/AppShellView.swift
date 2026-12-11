import SwiftUI
import StoreKit
import UIKit

@MainActor
struct AppShellView: View {
    let container: AppContainer
    let initialOnlineResults: [CatalogTrack]

    @Environment(\.scenePhase) private var scenePhase
    @State private var storeUpdate: AppStoreUpdate?
    @State private var didCheckStore = false
    @State private var selectedTab = 0
    @State private var discovery: DiscoveryModel
    @State private var showPaywall = false
    @State private var showEqualizer = false
    @State private var cachedLyricsCount = 0

    init(container: AppContainer, initialOnlineResults: [CatalogTrack] = []) {
        self.container = container
        self.initialOnlineResults = initialOnlineResults
        _discovery = State(initialValue: DiscoveryModel(
            fixtureTracks: initialOnlineResults.isEmpty ? nil : initialOnlineResults,
            feedLoader: { market in
                let isPro = await MainActor.run { ProEntitlementStore.shared.isPro }
                let taste = await MainActor.run { TasteProfileStore.shared.snapshotForFeedRefresh(market: market) }
                let feed = await OnlineCatalog.shared.discoveryFeed(for: market, taste: taste, isPro: isPro)
                await MainActor.run {
                    TasteProfileStore.shared.recordHomeImpressions(feed.recommendations.prefix(6).map(\.id))
                }
                return feed
            }
        ))
    }

    private var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"
    }

    var body: some View {
        PlayerDockContainer(
            model: container.nowPlayingModel,
            isVisible: container.nowPlayingModel.state.currentTrack != nil,
            dismiss: {}
        ) { tabs }
        .onAppear {
            ProEntitlementStore.shared.start()
            MusicSourceStore.shared.syncStreamAuthHeaders()
            cachedLyricsCount = LyricsCacheStore.shared.cachedTrackCount
            AppReviewPromptManager.shared.recordAppLaunch()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                try? container.playback.persistCurrentState()
            } else {
                container.nowPlayingModel.expireSleepTimer()
                Task { await ProEntitlementStore.shared.refreshEntitlements() }
                AppReviewPromptManager.shared.schedulePromptIfEligible(
                    delaySeconds: 1.8,
                    canPresent: { !showPaywall && !showEqualizer }
                )
            }
        }
        .onChange(of: container.nowPlayingModel.state.currentTrack?.id) { _, newTrackID in
            PlayerInteractionDiagnostics.log("shell show reason=track-change")
            AppReviewPromptManager.shared.recordTrackPlayed(trackID: newTrackID)
            AppReviewPromptManager.shared.schedulePromptIfEligible(
                delaySeconds: 2.0,
                canPresent: { !showPaywall && !showEqualizer }
            )
        }
        .onChange(of: selectedTab) { _, _ in
            AppReviewPromptManager.shared.schedulePromptIfEligible(
                delaySeconds: 1.2,
                canPresent: { !showPaywall && !showEqualizer }
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: .showMiniPlayer)) { _ in
            PlayerInteractionDiagnostics.log("shell show reason=notification")
        }
        .onReceive(NotificationCenter.default.publisher(for: .libraryFavoritesChanged)) { _ in
            try? container.libraryModel.reload()
            AppReviewPromptManager.shared.schedulePromptIfEligible(
                delaySeconds: 1.2,
                isFavoriteMoment: true,
                canPresent: { !showPaywall && !showEqualizer }
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: .proEntitlementChanged)) { _ in
            Task { await discovery.reloadForSubscriptionChange() }
        }
        .sheet(isPresented: $showPaywall) {
            ProPaywallView()
        }
        .sheet(isPresented: $showEqualizer) {
            EqualizerSheetView { settings in
                container.nowPlayingModel.applyEqualizer(settings)
            }
        }
    }

    private var proBanner: some View {
        let isPro = ProEntitlementStore.shared.isPro
        return Button {
            showPaywall = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: isPro ? "checkmark.seal.fill" : "crown.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(PlayerTheme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(isPro ? String(localized: "爱乐之城 Pro · 月度会员已生效") : String(localized: "升级爱乐之城 Pro · $9.99/月"))
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(isPro ? String(localized: "全曲无损曲库、网盘 NAS 源及全部高级功能已解锁") : String(localized: "畅听完整无损曲库、全球实时电台、网盘 NAS 源与均衡器"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("personal.proBanner")
    }

    private var tabs: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                DiscoveryView(recommendations: discovery, library: container.libraryModel) { selectedTab = 2 }
            }
            .tabItem {
                Label("首页", systemImage: "house")
            }
            .tag(0)

            NavigationStack {
                LibraryView(model: container.libraryModel, personalLibrary: true, title: "我的音乐", isRootTab: true)
            }
            .tabItem { Label("音乐库", systemImage: "music.note.list") }.tag(1)

            OnlineCatalogSearchView(model: container.libraryModel, initialResults: initialOnlineResults)
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }.tag(2)

            NavigationStack {
                MusicSourcesView(library: container.libraryModel)
            }
            .tabItem { Label("源", systemImage: "externaldrive.connected.to.line.below") }.tag(3)

            NavigationStack {
                List {
                    Section {
                        proBanner
                    }
                    Section {
                        NavigationLink {
                            LibraryView(model: container.libraryModel, personalLibrary: true, title: "我的音乐")
                        } label: {
                            Label("我的音乐", systemImage: "music.note.list")
                        }
                        NavigationLink {
                            FavoritesView(model: container.libraryModel)
                        } label: {
                            Label("收藏", systemImage: "heart.fill")
                        }
                        NavigationLink {
                            PlaylistsView(model: container.playlistsModel)
                        } label: {
                            Label("歌单", systemImage: "text.badge.plus")
                        }
                        NavigationLink {
                            let recent = (container.libraryModel.recentlyPlayed + OnlineHistoryStore.shared.recentlyPlayed)
                                .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
                            LibraryTracksView(title: String(localized: "最近播放"),
                                              tracks: recent, model: container.libraryModel)
                        } label: {
                            Label("最近播放", systemImage: "clock.arrow.circlepath")
                        }
                    }
                    Section {
                        Button {
                            showEqualizer = true
                        } label: {
                            Label("均衡器与音效", systemImage: "slider.vertical.3")
                        }
                        .foregroundStyle(.primary)
                        NavigationLink {
                            PlayerPersonalizationView()
                        } label: {
                            Label("主题与个性化", systemImage: "paintpalette")
                        }
                        NavigationLink {
                            settings
                        } label: {
                            Label("设置", systemImage: "gearshape")
                        }
                        .accessibilityIdentifier("personal.settings")
                    }
                }
                .navigationTitle("我的")
                .scrollContentBackground(.hidden)
                .background(RefreshBackdrop())
                .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 72) }
            }
            .tabItem { Label("我的", systemImage: "person.crop.circle") }
            .tag(4)
        }
        .tint(PlayerTheme.accent)
        .modifier(AdaptiveTabNavigation())
    }

    private var settings: some View {
        List {
            Section("播放") {
                LabeledContent("来源", value: String(localized: "本地文件与开放许可音乐"))
                LabeledContent("后台播放", value: String(localized: "已启用"))
            }
            Section("格式") {
                Text("MP3 · M4A/AAC · FLAC · WAV · AIFF")
                Text("iOS 版不支持 OGG")
                    .foregroundStyle(.secondary)
            }
            Section("隐私") {
                Text("联网用于在线音乐搜索、后台补全封面、主动查找歌词和版本检查，不上传音乐文件。")
            }
            Section("歌词与封面") {
                NavigationLink("封面搜索设置") {
                    CoverSearchSettingsView(library: container.libraryModel)
                }
                LabeledContent("已缓存歌词", value: String(format: NSLocalizedString("%lld 首", comment: ""), Int64(cachedLyricsCount)))
                Button("清空歌词缓存") {
                    LyricsCacheStore.shared.clearCache()
                    cachedLyricsCount = 0
                    ToastCenter.shared.show(String(localized: "歌词缓存已清空"), systemImage: "trash")
                }
            }
            Section("爱乐之城 Pro") {
                LabeledContent(
                    "当前状态",
                    value: ProEntitlementStore.shared.isPro
                        ? String(localized: "月度会员已生效")
                        : String(localized: "免费版")
                )
                Button(ProEntitlementStore.shared.isPro ? String(localized: "查看 Pro 权益") : String(localized: "升级爱乐之城 Pro · $9.99/月")) {
                    showPaywall = true
                }
                Button("恢复购买") {
                    Task {
                        let restored = await ProEntitlementStore.shared.restorePurchases()
                        ToastCenter.shared.show(
                            restored ? String(localized: "已恢复爱乐之城 Pro 月度会员权限") : String(localized: "未查询到当前账号的有效订阅"),
                            systemImage: restored ? "checkmark.seal.fill" : "info.circle"
                        )
                    }
                }
            }
            Section("关于") {
                ShareLink(item: PlayerInteractionDiagnostics.fileURL) {
                    Label("导出播放器诊断日志", systemImage: "square.and.arrow.up")
                }
                ShareLink(item: CrashExceptionDiagnostics.fileURL) {
                    Label("导出异常堆栈（若已记录）", systemImage: "doc.text.magnifyingglass")
                }
                Button {
                    if let url = storeUpdate?.storeURL {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("\(currentVersion) (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"))")
                        if let storeUpdate, AppStoreUpdate.isNewer(storeVersion: storeUpdate.storeVersion, than: currentVersion) {
                            Image(systemName: "arrow.down.app")
                                .foregroundStyle(PlayerTheme.accent)
                        }
                    }
                }
                .foregroundStyle(Color.primary)
                Button("去 App Store 评分") {
                    UIApplication.shared.open(AppReviewPromptManager.appStoreWriteReviewURL)
                }
            }
        }
        .navigationTitle("设置")
        .scrollContentBackground(.hidden)
        .background(RefreshBackdrop())
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 72) }
        .onAppear {
            cachedLyricsCount = LyricsCacheStore.shared.cachedTrackCount
        }
        .task {
            guard !didCheckStore else { return }
            didCheckStore = true
            storeUpdate = await AppStoreUpdate.lookup(bundleIdentifier: AppIdentity.bundleIdentifier)
        }
    }
}
