import Foundation
import Observation

extension Notification.Name {
    static let libraryFavoritesChanged = Self("libraryFavoritesChanged")
}

protocol LyricsReading: Sendable {
    func read(path: String) async throws -> String?
}

struct FileLyricsReader: LyricsReading {
    func read(path: String) async throws -> String? {
        try await Task.detached(priority: .utility) {
            let fileManager = FileManager()
            guard fileManager.fileExists(atPath: path) else {
                PlaybackDiagnostics.log("歌词文件不存在 path=\(path)")
                return nil
            }
            do { return try String(contentsOfFile: path, encoding: .utf8) }
            catch {
                PlaybackDiagnostics.log("歌词文件读取失败 path=\(path) error=\(error)")
                throw error
            }
        }.value
    }
}

@MainActor
@Observable
final class NowPlayingModel {
    private(set) var state: PlaybackState
    private(set) var lyricLines: [LyricLine] = []
    private(set) var currentLyricIndex: Int?
    private(set) var lyricTrackID: String?
    private(set) var isSearchingLyrics = false
    private(set) var lyricsSearchMessage = ""
    private(set) var sleepDeadline: Date?
    var reduceMotion: Bool

    private let playback: any PlaybackControlling
    private let lyricsReader: any LyricsReading
    private let online: (any MusicResourceSearching)?
    private let store: MusicStore?
    private let tasteProfile: TasteProfileStore?
    private let lyricsCache: LyricsCacheStore
    private let autoFetchLyrics: Bool
    private var requestedLyricsPath: String?
    private var requestedLyricTrackID: String?
    private var lyricsTask: Task<Void, Never>?
    private var autoLyricsTask: Task<Void, Never>?
    private var observerID: UUID?
    private var sleepTask: Task<Void, Never>?

    init(
        playback: any PlaybackControlling,
        lyricsReader: any LyricsReading = FileLyricsReader(),
        reduceMotion: Bool = false,
        online: (any MusicResourceSearching)? = nil,
        store: MusicStore? = nil,
        tasteProfile: TasteProfileStore? = nil,
        lyricsCache: LyricsCacheStore? = nil,
        autoFetchLyrics: Bool = false
    ) {
        self.playback = playback
        self.lyricsReader = lyricsReader
        self.online = online
        self.store = store
        self.tasteProfile = tasteProfile
        self.lyricsCache = lyricsCache ?? .ephemeral()
        self.autoFetchLyrics = autoFetchLyrics
        self.reduceMotion = reduceMotion
        state = playback.state
        observerID = playback.observeState { [weak self] state in
            self?.apply(state)
        }
    }

    isolated deinit {
        lyricsTask?.cancel()
        autoLyricsTask?.cancel()
        sleepTask?.cancel()
        if let observerID {
            playback.removeStateObserver(observerID)
        }
    }

    var hasLyrics: Bool { !lyricLines.isEmpty }

    var hasTranslation: Bool {
        lyricLines.contains { $0.translation != nil }
    }

    var isRecordRotating: Bool {
        state.isPlaying && !reduceMotion
    }

    var progress: Double {
        guard state.duration > 0 else { return 0 }
        return min(max(state.position / state.duration, 0), 1)
    }

    var upcomingTrackEntry: (index: Int, track: TrackSnapshot)? {
        let queue = state.queue
        guard queue.count > 1 else { return nil }
        let current = state.currentIndex ?? -1
        for offset in 1..<queue.count {
            let candidate = (current + offset) % queue.count
            if queue[candidate].isAvailable {
                return (candidate, queue[candidate])
            }
        }
        return nil
    }

    func togglePlayback() async {
        if state.isPlaying {
            try? playback.pause()
        } else {
            try? await playback.play()
        }
    }

    func next() async {
        try? await playback.next()
    }

    func previous() async {
        try? await playback.previous()
    }

    func seek(fraction: Double) throws {
        try playback.seek(
            to: state.duration * min(max(fraction, 0), 1)
        )
    }

    func seek(to lyric: LyricLine) throws {
        try playback.seek(to: lyric.timestamp)
    }

    func setVolume(_ volume: Double) {
        try? playback.setVolume(volume)
    }

    func applyEqualizer(_ settings: EqualizerSettings) {
        playback.setPlaybackRate(settings.playbackRate)
        playback.applyEqualizer(settings)
    }

    var canFavoriteCurrentTrack: Bool {
        guard let track = state.currentTrack else { return false }
        return track.sourceKind == .onlinePreview || store != nil
    }

    var isCurrentTrackLiked: Bool {
        guard let track = state.currentTrack else { return false }
        if track.sourceKind == .onlinePreview {
            return OnlineHistoryStore.shared.isFavorite(track.id) || track.isLiked
        }
        return track.isLiked
    }

    func toggleCurrentFavorite() {
        guard let track = state.currentTrack, canFavoriteCurrentTrack else { return }
        if track.sourceKind == .onlinePreview {
            let liked = OnlineHistoryStore.shared.toggleFavorite(track)
            let updated = TrackSnapshot(
                id: track.id, title: track.title, artist: track.artist, album: track.album,
                duration: track.duration, sourceKind: track.sourceKind, sourceReference: track.sourceReference,
                artworkReference: track.artworkReference, lyricsReference: track.lyricsReference,
                isLiked: liked, isAvailable: track.isAvailable, lastPlayedAt: track.lastPlayedAt
            )
            playback.refreshTrackMetadata(updated)
            tasteProfile?.recordFavorite(artist: track.artist, trackID: track.id, isLiked: liked)
            NotificationCenter.default.post(name: .libraryFavoritesChanged, object: nil)
            ToastCenter.shared.show(
                liked ? String(localized: "已收藏") : String(localized: "已取消收藏"),
                systemImage: liked ? "heart.fill" : "heart"
            )
            return
        }
        guard let store else { return }
        do {
            let nextLiked = !track.isLiked
            try store.setLiked(trackID: track.id, isLiked: nextLiked)
            if let updated = try store.track(id: track.id) {
                playback.refreshTrackMetadata(TrackSnapshot(updated))
                tasteProfile?.recordFavorite(artist: track.artist, trackID: track.id, isLiked: nextLiked)
                NotificationCenter.default.post(name: .libraryFavoritesChanged, object: nil)
                ToastCenter.shared.show(
                    nextLiked ? String(localized: "已收藏") : String(localized: "已取消收藏"),
                    systemImage: nextLiked ? "heart.fill" : "heart"
                )
            }
        } catch {
            PlaybackDiagnostics.log("更新收藏失败 error=\(error)")
        }
    }

    func scheduleSleepTimer(minutes: Int?, now: Date = .now) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepDeadline = nil
        guard let minutes, (1...180).contains(minutes) else { return }
        let deadline = now.addingTimeInterval(Double(minutes * 60))
        sleepDeadline = deadline
        sleepTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) }
            catch { return }
            guard self?.sleepDeadline == deadline else { return }
            self?.expireSleepTimer(now: max(.now, deadline))
        }
    }

    func expireSleepTimer(now: Date = .now) {
        guard let sleepDeadline, now >= sleepDeadline else { return }
        self.sleepDeadline = nil
        sleepTask?.cancel()
        sleepTask = nil
        try? playback.pause()
    }

    func cycleMode() {
        let modes = PlaybackMode.allCases
        let current = modes.firstIndex(of: state.mode) ?? 0
        try? playback.setMode(modes[(current + 1) % modes.count])
    }

    func playQueueItem(at index: Int) async {
        try? await playback.playQueueItem(at: index)
    }

    func moveQueue(fromOffsets: IndexSet, toOffset: Int) {
        try? playback.moveQueue(
            fromOffsets: fromOffsets,
            toOffset: toOffset
        )
    }

    func removeQueueItems(atOffsets: IndexSet) async {
        try? await playback.removeQueueItems(atOffsets: atOffsets)
    }

    func clearQueue() {
        try? playback.clearQueue()
    }

    func findLyrics() async {
        await findLyrics(forceRefresh: false, silent: false)
    }

    func findLyrics(forceRefresh: Bool, silent: Bool = false) async {
        guard !isSearchingLyrics, let track = state.currentTrack else { return }
        if hasLyrics && !forceRefresh { return }

        if !forceRefresh, let cached = lyricsCache.cachedLyrics(for: track) {
            lyricsTask?.cancel()
            requestedLyricTrackID = track.id
            requestedLyricsPath = cached.filePath
            applyLyrics(cached.primary, translated: cached.translated, trackID: track.id)
            PlaybackDiagnostics.log("歌词缓存命中并直接显示 id=\(track.id)")
            return
        }

        guard let online, let store else {
            if !silent { lyricsSearchMessage = String(localized: "歌词查询未配置") }
            return
        }
        isSearchingLyrics = true
        if !silent {
            lyricsSearchMessage = String(localized: "正在查找歌词…")
        }
        defer { isSearchingLyrics = false }

        let result = await online.search(
            MusicResourceQuery(
                title: track.title,
                artist: track.artist,
                album: track.album,
                duration: track.duration,
                trackID: track.id
            ),
            lyrics: true,
            cover: false
        )
        guard !Task.isCancelled else { return }
        do {
            guard let text = result.lyrics, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                lyricsCache.markNotFound(for: track)
                if state.currentTrack?.id == track.id && !silent {
                    lyricsSearchMessage = String(localized: "没有找到匹配的歌词，可导入同名 LRC 文件")
                }
                return
            }
            guard state.currentTrack?.id == track.id else { return }
            let current = try store.track(id: track.id)
            if !forceRefresh {
                guard current?.lyricsReference == nil, state.currentTrack?.lyricsReference == nil else { return }
            }
            let url = try lyricsCache.save(primary: text, translated: result.translatedLyrics, for: track)
            let updated: TrackSnapshot
            if let current {
                current.lyricsReference = url.path
                try store.upsert(current)
                updated = TrackSnapshot(current)
            } else if let active = state.currentTrack, active.sourceKind == .onlinePreview {
                OnlineHistoryStore.shared.updateLyrics(trackID: active.id, lyricsReference: url.path)
                updated = TrackSnapshot(
                    id: active.id,
                    title: active.title,
                    artist: active.artist,
                    album: active.album,
                    duration: active.duration,
                    sourceKind: active.sourceKind,
                    sourceReference: active.sourceReference,
                    artworkReference: active.artworkReference,
                    lyricsReference: url.path,
                    isLiked: active.isLiked,
                    isAvailable: active.isAvailable,
                    lastPlayedAt: active.lastPlayedAt
                )
            } else {
                if !silent { lyricsSearchMessage = String(localized: "歌曲已移除，请重新选择") }
                return
            }
            // 搜索结果已在内存中且完成持久化，无需重新排队读取同一文件。
            // 先登记路径，再通知播放模型，避免状态回调再次发起磁盘任务。
            lyricsTask?.cancel()
            requestedLyricTrackID = updated.id
            requestedLyricsPath = updated.lyricsReference
            applyLyrics(text, translated: result.translatedLyrics, trackID: updated.id)
            PlaybackDiagnostics.log("歌词搜索结果直接显示 id=\(updated.id) chars=\(text.count)")
            playback.refreshTrackMetadata(updated)
            if state.currentTrack?.id == track.id {
                lyricsSearchMessage = silent ? "" : String(localized: "已找到歌词，点击歌词查看")
            }
        } catch {
            if state.currentTrack?.id == track.id && !silent {
                lyricsSearchMessage = String(localized: "歌词保存失败，请重试")
            }
        }
    }

    private func apply(_ state: PlaybackState) {
        self.state = state
        if requestedLyricTrackID != state.currentTrack?.id || requestedLyricsPath != state.currentTrack?.lyricsReference {
            if requestedLyricTrackID != state.currentTrack?.id { lyricsSearchMessage = "" }
            loadLyrics(for: state.currentTrack)
        }
        updateCurrentLyricIndex()
    }

    private func updateCurrentLyricIndex() {
        currentLyricIndex = LRCParser.currentIndex(
            lines: lyricLines,
            position: state.position
        )
    }

    private func loadLyrics(for track: TrackSnapshot?) {
        PlaybackDiagnostics.log("歌词加载请求 id=\(track?.id ?? "none") path=\(track?.lyricsReference ?? "none")")
        lyricsTask?.cancel()
        autoLyricsTask?.cancel()
        autoLyricsTask = nil
        requestedLyricTrackID = track?.id
        requestedLyricsPath = track?.lyricsReference
        lyricTrackID = nil
        lyricLines = []
        currentLyricIndex = nil
        guard let track else { return }

        if let cached = lyricsCache.cachedLyrics(for: track) {
            requestedLyricsPath = cached.filePath
            applyLyrics(cached.primary, translated: cached.translated, trackID: track.id)
            PlaybackDiagnostics.log("歌词命中持久化缓存 id=\(track.id)")
            return
        }

        guard let path = track.lyricsReference else {
            if autoFetchLyrics,
               online != nil,
               !lyricsCache.isRecentlyNotFound(for: track) {
                autoLyricsTask = Task { [weak self] in
                    await self?.findLyrics(forceRefresh: false, silent: true)
                }
            }
            return
        }
        let requestedID = track.id
        let reader = lyricsReader
        let allowAutoFetch = autoFetchLyrics
        let cache = lyricsCache
        lyricsTask = Task { [weak self] in
            let source = try? await reader.read(path: path)
            let translationURL = URL(fileURLWithPath: path).deletingPathExtension().appendingPathExtension("tlrc")
            let translated = try? String(contentsOf: translationURL, encoding: .utf8)
            PlaybackDiagnostics.log("歌词读取结束 id=\(requestedID) chars=\(source?.count ?? 0) cancelled=\(Task.isCancelled)")
            guard !Task.isCancelled,
                  let self,
                  self.state.currentTrack?.id == requestedID,
                  self.requestedLyricTrackID == requestedID,
                  self.requestedLyricsPath == path else {
                return
            }
            if let source, !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.applyLyrics(source, translated: translated, trackID: requestedID)
            } else if allowAutoFetch, self.online != nil, !cache.isRecentlyNotFound(for: track) {
                await self.findLyrics(forceRefresh: true, silent: true)
            }
        }
    }

    private func applyLyrics(_ source: String?, translated: String? = nil, trackID: String) {
        let primary = LRCParser.parse(source ?? "")
        if !primary.isEmpty {
            let translationLines = translated.map { LRCParser.parse($0) } ?? []
            lyricLines = LRCParser.merge(primary: primary, translation: translationLines)
        } else if let source {
            lyricLines = source.split(whereSeparator: \.isNewline).map {
                LyricLine(timestamp: .infinity, text: String($0))
            }
        } else {
            lyricLines = []
        }
        lyricTrackID = trackID
        updateCurrentLyricIndex()
    }
}
