import SwiftUI

@MainActor
struct DiscoveryView: View {
    @Bindable var recommendations: DiscoveryModel
    @Bindable var library: LibraryModel
    let openSearch: () -> Void
    @Bindable private var proStore: ProEntitlementStore = .shared
    @State private var previewError: String?
    @State private var selectedShelf: DiscoveryShelf?
    @State private var selectedGroup: DiscoveryGroup?
    @State private var selectedCategory: DiscoveryCategory?
    @State private var showSearch = false
    @State private var showPaywall = false

    private let mint = PlayerTheme.accent.opacity(0.13)

    private var categories: [DiscoveryCategory] {
        DiscoveryCategory.presets(for: .init(locale: .current))
    }

    private var recentTracks: [TrackSnapshot] {
        let combined = library.recentlyPlayed + OnlineHistoryStore.shared.recentlyPlayed
        var seen = Set<String>()
        return combined
            .filter { $0.isAvailable && seen.insert($0.id).inserted }
            .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
            .prefix(10)
            .map { $0 }
    }

    private var pagedRecommendations: [[CatalogTrack]] {
        let items = Array(recommendations.tracks.dropFirst())
        guard !items.isEmpty else { return [] }
        return stride(from: 0, to: items.count, by: 3).map { start in
            Array(items[start..<min(start + 3, items.count)])
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                    .zIndex(2)
                if proStore.isPro {
                    categoryPillsBar
                }
                if let featured = recommendations.tracks.first {
                    featuredCard(featured)
                    if !proStore.isPro {
                        freeProUpgradeCard
                    }
                    if !recommendations.shelves.isEmpty {
                        shortcuts
                    }
                    if proStore.isPro, !recentTracks.isEmpty {
                        recentPlayedSection
                    }
                    if !pagedRecommendations.isEmpty {
                        everyoneListeningSection
                    }
                    if !recommendations.shelves.isEmpty {
                        ForEach(recommendations.shelves) { shelf in
                            if proStore.isPro {
                                shelfSection(shelf)
                            } else {
                                shelfRow(shelf)
                            }
                        }
                    }
                    if recommendations.isUnavailable {
                        Label("显示上次推荐", systemImage: "clock.arrow.circlepath")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    if !proStore.isPro {
                        freeProUpgradeCard
                    }
                    emptyState
                }
            }
            .frame(maxWidth: 1120)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 88)
            .frame(maxWidth: .infinity)
        }
        .background(RefreshBackdrop())
        .accessibilityIdentifier("discovery.home")
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            Task {
                await recommendations.loadIfNeeded()
                if TasteProfileStore.shared.needsHomeRefresh {
                    await recommendations.refresh()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .proEntitlementChanged)) { _ in
            Task { await recommendations.reloadForSubscriptionChange() }
        }
        .refreshable { await recommendations.refresh() }
        .sheet(isPresented: $showPaywall) {
            ProPaywallView(highlightedFeature: .fullCatalog, store: proStore)
        }
        .alert("提示", isPresented: Binding(
            get: { previewError != nil },
            set: { if !$0 { previewError = nil } }
        )) {
            Button("好", role: .cancel) { previewError = nil }
        } message: {
            Text(previewError ?? "")
        }
        .navigationDestination(item: $selectedShelf) { shelf in
            List(shelf.groups) { group in
                NavigationLink {
                    groupTracks(group)
                } label: {
                    HStack(spacing: 12) {
                        CachedRemoteImage(url: group.tracks.first?.artworkURL, cornerRadius: 8, maxPixelSize: 160)
                            .frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(LocalizedStringKey(group.title)).font(.headline)
                            Text("\(group.tracks.count) 首")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(RefreshBackdrop())
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 72) }
            .navigationTitle(LocalizedStringKey(shelf.title))
        }
        .navigationDestination(item: $selectedGroup) { group in
            groupTracks(group)
        }
        .navigationDestination(item: $selectedCategory) { category in
            CategoryTracksView(category: category, library: library, isPro: proStore.isPro)
        }
        .navigationDestination(isPresented: $showSearch) {
            OnlineCatalogSearchView(
                model: library,
                embeddedInNavigationStack: false,
                autoFocus: true
            )
        }
    }

    private var freeProUpgradeCard: some View {
        Button {
            showPaywall = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "crown.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(PlayerTheme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("升级爱乐之城 Pro · $9.9/月")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                    Text("解锁完整无损曲库、Audius、全球实时电台与网盘 NAS 音乐源")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greeting).font(.largeTitle.bold())
                Text("为你推荐好音乐").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button {
                showSearch = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .contentShape(Circle())
            .accessibilityLabel("搜索")
            .accessibilityIdentifier("discovery.search")
        }
    }

    private var categoryPillsBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(categories) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        Label(category.title, systemImage: category.systemImage)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(.regularMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var recentPlayedSection: some View {
        let queue = recentTracks
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("最近常听").font(.title3.bold())
                Spacer()
                Text("\(queue.count) 首").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(queue) { track in
                        Button {
                            NotificationCenter.default.post(name: .openNowPlayingPanel, object: nil)
                            Task {
                                if track.sourceKind == .onlinePreview {
                                    await library.playOnlineHistoryTrack(track, in: queue)
                                } else {
                                    try? await library.play(track, in: queue)
                                }
                            }
                        } label: {
                            HStack(spacing: 10) {
                                ArtworkView(path: track.artworkReference, cornerRadius: 8)
                                    .frame(width: 46, height: 46)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(library.currentTrackID == track.id ? PlayerTheme.accent : .primary)
                                        .lineLimit(1)
                                    Text(track.artist.isEmpty ? String(localized: "未知歌手") : track.artist)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: 190, alignment: .leading)
                            .padding(8)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private var greeting: LocalizedStringKey {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "早上好"
        case 12..<18: "下午好"
        default: "晚上好"
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("在线推荐", systemImage: "sparkles").font(.headline)
            if recommendations.isUnavailable {
                Text("暂时没有在线推荐").font(.title2.bold())
                Button("重试") { Task { await recommendations.refresh() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(recommendations.isLoading)
            } else {
                ProgressView("正在加载在线推荐…")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(mint, in: RoundedRectangle(cornerRadius: 24))
    }

    private func featuredCard(_ track: CatalogTrack) -> some View {
        let playing = library.currentTrackID == track.previewID &&
            (library.isCurrentTrackPlaying || library.catalogPreviewLoadingID == track.id)
        return Button { preview(track, in: recommendations.tracks) } label: {
            ZStack(alignment: .bottomLeading) {
                CachedRemoteImage(
                    url: track.artworkURL,
                    cornerRadius: 24,
                    maxPixelSize: 800,
                    placeholderTint: Color.indigo.opacity(0.45)
                )
                .frame(height: 196)
                .frame(maxWidth: .infinity)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.25), .black.opacity(0.82)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("今日推荐")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.white.opacity(0.22), in: Capsule())
                        Text(track.title)
                            .font(.title3.bold())
                            .lineLimit(1)
                        Text([track.artist, track.provider].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption)
                            .opacity(0.88)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Group {
                        if library.catalogPreviewLoadingID == track.id {
                            ProgressView().tint(.white)
                        } else {
                            Label(playing ? String(localized: "暂停") : String(localized: "播放"),
                                  systemImage: playing ? "pause.fill" : "play.fill")
                                .font(.caption.bold())
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.white.opacity(0.24), in: Capsule())
                }
                .foregroundStyle(.white)
                .padding(18)
            }
            .frame(height: 196)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("discovery.track.\(track.id)")
    }

    private var shortcuts: some View {
        let icons = [
            "chart": "flame.fill",
            "scenes": "sparkles",
            "mixes": "star.fill",
            "genres": "guitars.fill",
            "radio": "dot.radiowaves.left.and.right",
            "recent": "music.note"
        ]
        return ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(recommendations.shelves.filter { $0.id != "albums" }) { shelf in
                    Button { selectedShelf = shelf } label: {
                        VStack(spacing: 6) {
                            Image(systemName: icons[shelf.id] ?? "music.note")
                                .font(.title3).foregroundStyle(PlayerTheme.accent)
                                .frame(width: 48, height: 48)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                            Text(LocalizedStringKey(shelf.title))
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                        }
                        .frame(width: 72, height: 74)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var everyoneListeningSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("继续发现").font(.title3.bold())
                Spacer()
                Button {
                    Task {
                        NotificationCenter.default.post(name: .openNowPlayingPanel, object: nil)
                        do { try await library.playCatalogGroup(recommendations.tracks) }
                        catch { previewError = error.localizedDescription }
                    }
                } label: {
                    Label("播放全部", systemImage: "play.fill")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Array(pagedRecommendations.enumerated()), id: \.offset) { _, column in
                        VStack(spacing: 10) {
                            ForEach(column) { track in
                                compactSongRow(track)
                            }
                        }
                        .frame(width: 286)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func compactSongRow(_ track: CatalogTrack) -> some View {
        let isCurrent = library.currentTrackID == track.previewID
        let isLoading = library.catalogPreviewLoadingID == track.id
        let isPlaying = isCurrent && library.isCurrentTrackPlaying
        return Button { preview(track, in: recommendations.tracks) } label: {
            HStack(spacing: 12) {
                CachedRemoteImage(url: track.artworkURL, cornerRadius: 10, maxPixelSize: 160, placeholderTint: mint)
                    .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isCurrent ? PlayerTheme.accent : Color.primary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Text([track.artist, track.provider].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if track.isShortPreview {
                            Text("30秒试听")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(PlayerTheme.accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(PlayerTheme.accent.opacity(0.12), in: Capsule())
                        }
                    }
                }
                Spacer(minLength: 0)
                if isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle")
                        .font(.title3)
                        .foregroundStyle(isCurrent ? PlayerTheme.accent : .secondary)
                }
            }
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("discovery.track.\(track.id)")
    }

    @ViewBuilder
    private func shelfSection(_ shelf: DiscoveryShelf) -> some View {
        switch shelf.id {
        case "chart":
            chartShelfSection(shelf)
        case "genres":
            genresShelfSection(shelf)
        case "radio":
            radioShelfSection(shelf)
        default:
            shelfRow(shelf)
        }
    }

    private func chartShelfSection(_ shelf: DiscoveryShelf) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(LocalizedStringKey(shelf.title)).font(.title3.bold())
                Spacer()
                Button("查看全部") { selectedShelf = shelf }.font(.subheadline)
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(shelf.groups) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(LocalizedStringKey(group.title))
                                    .font(.headline.bold())
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    Task {
                                        NotificationCenter.default.post(name: .openNowPlayingPanel, object: nil)
                                        do { try await library.playCatalogGroup(group.tracks) }
                                        catch { previewError = error.localizedDescription }
                                    }
                                } label: {
                                    Image(systemName: "play.circle.fill")
                                        .font(.title3)
                                        .foregroundStyle(PlayerTheme.accent)
                                }
                                .buttonStyle(.plain)
                            }
                            ForEach(Array(group.tracks.prefix(3).enumerated()), id: \.element.id) { index, track in
                                Button {
                                    preview(track, in: group.tracks)
                                } label: {
                                    HStack(spacing: 8) {
                                        Text("\(index + 1)")
                                            .font(.caption.monospacedDigit().bold())
                                            .foregroundStyle(index == 0 ? PlayerTheme.accent : .secondary)
                                            .frame(width: 14)
                                        CachedRemoteImage(url: track.artworkURL, cornerRadius: 6, maxPixelSize: 120, placeholderTint: mint)
                                            .frame(width: 34, height: 34)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(track.title)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(library.currentTrackID == track.previewID ? PlayerTheme.accent : .primary)
                                                .lineLimit(1)
                                            Text(track.artist)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(14)
                        .frame(width: 256, alignment: .leading)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .onTapGesture { selectedGroup = group }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func genresShelfSection(_ shelf: DiscoveryShelf) -> some View {
        let palette: [Color] = [
            Color(red: 0.05, green: 0.56, blue: 0.62),
            Color(red: 0.85, green: 0.45, blue: 0.16),
            Color(red: 0.46, green: 0.31, blue: 0.82),
            Color(red: 0.78, green: 0.24, blue: 0.36),
            Color(red: 0.16, green: 0.55, blue: 0.38),
            Color(red: 0.22, green: 0.42, blue: 0.78)
        ]
        let rows = [GridItem(.fixed(72), spacing: 10), GridItem(.fixed(72), spacing: 10)]
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(LocalizedStringKey(shelf.title)).font(.title3.bold())
                Spacer()
                Button("查看全部") { selectedShelf = shelf }.font(.subheadline)
            }
            ScrollView(.horizontal) {
                LazyHGrid(rows: rows, spacing: 10) {
                    ForEach(Array(shelf.groups.enumerated()), id: \.element.id) { index, group in
                        Button { selectedGroup = group } label: {
                            HStack(spacing: 10) {
                                Text(LocalizedStringKey(group.title))
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                Spacer(minLength: 0)
                                if let cover = group.tracks.first?.artworkURL {
                                    CachedRemoteImage(url: cover, cornerRadius: 8, maxPixelSize: 120)
                                        .frame(width: 48, height: 48)
                                        .rotationEffect(.degrees(8))
                                }
                            }
                            .padding(.horizontal, 14)
                            .frame(width: 172, height: 72)
                            .background(
                                LinearGradient(
                                    colors: [palette[index % palette.count], palette[index % palette.count].opacity(0.75)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func radioShelfSection(_ shelf: DiscoveryShelf) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(LocalizedStringKey(shelf.title)).font(.title3.bold())
                Spacer()
                Button("查看全部") { selectedShelf = shelf }.font(.subheadline)
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(shelf.groups) { group in
                        Button {
                            Task {
                                NotificationCenter.default.post(name: .openNowPlayingPanel, object: nil)
                                do { try await library.playCatalogGroup(group.tracks.shuffled()) }
                                catch { previewError = error.localizedDescription }
                            }
                        } label: {
                            VStack(spacing: 8) {
                                ZStack(alignment: .bottomTrailing) {
                                    CachedRemoteImage(url: group.tracks.first?.artworkURL, cornerRadius: 58, maxPixelSize: 240, placeholderTint: mint)
                                        .frame(width: 108, height: 108)
                                        .clipShape(Circle())
                                        .shadow(color: .black.opacity(0.10), radius: 6, y: 3)
                                    Image(systemName: "dot.radiowaves.left.and.right")
                                        .font(.caption.bold())
                                        .foregroundStyle(.white)
                                        .padding(7)
                                        .background(PlayerTheme.accent, in: Circle())
                                }
                                Text(LocalizedStringKey(group.title))
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .frame(width: 108)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func shelfRow(_ shelf: DiscoveryShelf) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(LocalizedStringKey(shelf.title)).font(.title3.bold())
                Spacer()
                Button("查看全部") { selectedShelf = shelf }.font(.subheadline)
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(shelf.groups) { group in
                        if let track = group.tracks.first {
                            Button { selectedGroup = group } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    CachedRemoteImage(url: track.artworkURL, cornerRadius: 14, maxPixelSize: 300, placeholderTint: mint)
                                        .frame(width: 122, height: 122)
                                        .shadow(color: .black.opacity(0.08), radius: 6, y: 3)
                                    Text(LocalizedStringKey(group.title))
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(2)
                                }
                                .frame(width: 122, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func groupTracks(_ group: DiscoveryGroup) -> some View {
        let isRadio = group.id.hasPrefix("radio-")
        let heroCover = group.tracks.first?.artworkURL
        return List {
            Section {
                VStack(spacing: 14) {
                    CachedRemoteImage(url: heroCover, cornerRadius: 20, maxPixelSize: 500, placeholderTint: mint)
                        .frame(width: 164, height: 164)
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                    Text(LocalizedStringKey(group.title))
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    if !group.tracks.isEmpty {
                        Button {
                            Task {
                                NotificationCenter.default.post(name: .openNowPlayingPanel, object: nil)
                                do { try await library.playCatalogGroup(isRadio ? group.tracks.shuffled() : group.tracks) }
                                catch { previewError = error.localizedDescription }
                            }
                        } label: {
                            Label(isRadio ? String(localized: "开始电台") : String(localized: "播放全部"),
                                  systemImage: isRadio ? "dot.radiowaves.left.and.right" : "play.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 11)
                                .background(PlayerTheme.accent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            Section {
                ForEach(Array(group.tracks.enumerated()), id: \.element.id) { index, track in
                    Button { preview(track, in: group.tracks) } label: {
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            CachedRemoteImage(url: track.artworkURL, cornerRadius: 8, maxPixelSize: 160, placeholderTint: mint)
                                .frame(width: 46, height: 46)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(track.title)
                                    .foregroundStyle(library.currentTrackID == track.previewID ? PlayerTheme.accent : Color.primary)
                                    .lineLimit(1)
                                Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if library.catalogPreviewLoadingID == track.id {
                                ProgressView().controlSize(.small)
                            } else if library.currentTrackID == track.previewID && library.isCurrentTrackPlaying {
                                Image(systemName: "pause.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(PlayerTheme.accent)
                            } else {
                                Image(systemName: "play.circle")
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(RefreshBackdrop())
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 72) }
        .navigationTitle(LocalizedStringKey(group.title))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func preview(_ track: CatalogTrack, in queue: [CatalogTrack] = []) {
        let alreadyCurrent = library.currentTrackID == track.previewID
        if !alreadyCurrent {
            NotificationCenter.default.post(name: .openNowPlayingPanel, object: nil)
        }
        Task {
            do { try await library.toggleCatalogPreview(track, in: queue) }
            catch {
                ToastCenter.shared.show(String(localized: "网络或音源暂不可用，请稍后重试"), systemImage: "exclamationmark.triangle")
            }
        }
    }
}

private struct CategoryTracksView: View {
    let category: DiscoveryCategory
    @Bindable var library: LibraryModel
    let isPro: Bool
    @State private var tracks: [CatalogTrack] = []
    @State private var isLoading = true

    var body: some View {
        List {
            if isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("正在加载精选曲目…").foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            } else if tracks.isEmpty {
                ContentUnavailableView("暂无曲目", systemImage: category.systemImage)
            } else {
                Section {
                    Button {
                        NotificationCenter.default.post(name: .openNowPlayingPanel, object: nil)
                        Task { try? await library.playCatalogGroup(tracks) }
                    } label: {
                        Label("播放全部（\(tracks.count) 首）", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(PlayerTheme.accent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                }
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    Button {
                        if library.currentTrackID != track.previewID {
                            NotificationCenter.default.post(name: .openNowPlayingPanel, object: nil)
                        }
                        Task { try? await library.toggleCatalogPreview(track, in: tracks) }
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            CachedRemoteImage(url: track.artworkURL, cornerRadius: 8, maxPixelSize: 160)
                                .frame(width: 46, height: 46)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .foregroundStyle(library.currentTrackID == track.previewID ? PlayerTheme.accent : .primary)
                                    .lineLimit(1)
                                Text([track.artist, track.provider].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if library.catalogPreviewLoadingID == track.id {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: (library.currentTrackID == track.previewID && library.isCurrentTrackPlaying) ? "pause.circle.fill" : "play.circle")
                                    .font(.title3)
                                    .foregroundStyle(library.currentTrackID == track.previewID ? PlayerTheme.accent : .secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(RefreshBackdrop())
        .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 72) }
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: category.id) {
            isLoading = true
            tracks = await OnlineCatalog.shared.tracks(forCategory: category, isPro: isPro)
            isLoading = false
        }
    }
}
