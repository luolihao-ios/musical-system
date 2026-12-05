import Foundation
import Observation

@MainActor
protocol PlaybackPreferencesStoring: AnyObject {
    func loadPlaybackPreferences() throws -> PlaybackPreferences
    func savePlaybackPreferences(_ preferences: PlaybackPreferences) throws
}

extension MusicStore: PlaybackPreferencesStoring {
}

@MainActor
protocol RandomIndexProviding {
    func index(upperBound: Int) -> Int
}

@MainActor
struct SystemRandomIndex: RandomIndexProviding {
    func index(upperBound: Int) -> Int {
        Int.random(in: 0..<upperBound)
    }
}

@MainActor
@Observable
final class PlaybackController: PlaybackControlling {
    private(set) var state = PlaybackState() {
        didSet {
            Array(stateObservers.values).forEach { $0(state) }
        }
    }
    @ObservationIgnored private var stateObservers:
        [UUID: (PlaybackState) -> Void] = [:]

    private let engine: any AudioEngine
    private let preferencesStore: any PlaybackPreferencesStoring
    private let random: any RandomIndexProviding
    private var preferences = PlaybackPreferences()
    private var loadedTrackID: String?
    private var restoredPositionApplied = false
    private var playbackGeneration = UUID()
    private var acceptsPositionUpdates = true
    private var preloadedTrackID: String?
    private var lastReportedSessionGeneration: UUID?
    var onAutoSkipNotice: ((String) -> Void)?
    var onTrackSessionEnded: ((TrackSnapshot, TimeInterval, TimeInterval, Bool) -> Void)?

    init(
        engine: any AudioEngine = AVPlayerEngine(),
        preferencesStore: any PlaybackPreferencesStoring,
        random: any RandomIndexProviding = SystemRandomIndex()
    ) {
        self.engine = engine
        self.preferencesStore = preferencesStore
        self.random = random
        engine.onEnded = { [weak self] in
            try? await self?.handleCompletion()
        }
        engine.onSystemPause = { [weak self] in
            guard let self, self.state.isPlaying else { return }
            var updated = self.state
            updated.isPlaying = false
            updated.position = self.engine.position
            self.state = updated
            try? self.savePreferences()
        }
        engine.onPlaybackFailed = { [weak self] reason in
            await self?.handlePlaybackFailure(reason: reason)
        }
        engine.onPositionChanged = { [weak self] position in
            guard let self, self.acceptsPositionUpdates else { return }
            var updated = self.state
            updated.position = position
            if self.engine.duration > 0 { updated.duration = self.engine.duration }
            self.state = updated
            if updated.isPlaying, updated.duration > 20, updated.duration - position <= 15 {
                self.preloadNextTrackIfNeeded()
            }
        }
    }

    func initialize() throws {
        preferences = try preferencesStore.loadPlaybackPreferences()
        var initializedState = state
        initializedState.volume = min(max(preferences.volume, 0), 1)
        initializedState.mode = preferences.mode
        state = initializedState
        engine.volume = Float(initializedState.volume)
    }

    func loadQueue(
        _ tracks: [TrackSnapshot],
        startIndex: Int = 0
    ) throws {
        let restoredIndex = preferences.lastTrackID.flatMap { id in
            tracks.firstIndex(where: { $0.id == id })
        }
        let selectedIndex: Int? = tracks.isEmpty
            ? nil
            : restoredIndex ?? min(max(startIndex, 0), tracks.count - 1)
        playbackGeneration = UUID()
        acceptsPositionUpdates = false
        loadedTrackID = nil
        restoredPositionApplied = false
        var restoredState = state
        restoredState.queue = tracks
        restoredState.currentIndex = selectedIndex
        restoredState.isPlaying = false
        restoredState.position = 0
        restoredState.duration = selectedIndex.map {
            tracks[$0].duration
        } ?? 0
        state = restoredState
    }

    func restoreQueueIfPossible(_ tracks: [TrackSnapshot]) throws {
        let availableTracks = tracks.filter(\.isAvailable)
        guard let lastTrackID = preferences.lastTrackID,
              let index = availableTracks.firstIndex(where: {
                  $0.id == lastTrackID
              }) else {
            return
        }
        try loadQueue(availableTracks, startIndex: index)
    }

    func refreshTrackMetadata(_ track: TrackSnapshot) {
        var updated = state
        for index in updated.queue.indices where updated.queue[index].id == track.id {
            updated.queue[index] = track
        }
        state = updated
    }

    func play() async throws {
        guard let index = availableTrackIndex() else { return }
        if state.currentIndex != index {
            var selectedState = state
            selectedState.currentIndex = index
            selectedState.isPlaying = false
            selectedState.position = 0
            selectedState.duration = state.queue[index].duration
            state = selectedState
        }
        guard try await ensureCurrentLoaded() else { return }
        if !restoredPositionApplied,
           state.currentTrack?.id == preferences.lastTrackID,
           preferences.lastPosition > 0 {
            let restored = clamp(preferences.lastPosition)
            engine.seek(to: restored)
            var restoredState = state
            restoredState.position = restored
            state = restoredState
            restoredPositionApplied = true
        }
        acceptsPositionUpdates = true
        engine.play()
        var playingState = state
        playingState.isPlaying = true
        state = playingState
    }

    func playTrack(
        _ track: TrackSnapshot,
        in queue: [TrackSnapshot]
    ) async throws {
        try await playTrackInternal(track, in: queue, resetOnFailure: true)
    }

    private func reportTrackSessionIfNeeded(
        wasManualSkip: Bool,
        overridePosition: TimeInterval? = nil
    ) {
        guard lastReportedSessionGeneration != playbackGeneration,
              let current = state.currentTrack,
              loadedTrackID == current.id else { return }
        lastReportedSessionGeneration = playbackGeneration
        let played = max(0, overridePosition ?? engine.position)
        let total = max(engine.duration, state.duration, current.duration)
        onTrackSessionEnded?(current, played, total, wasManualSkip)
    }

    private func playTrackInternal(
        _ track: TrackSnapshot,
        in queue: [TrackSnapshot],
        resetOnFailure: Bool
    ) async throws {
        let availableQueue = queue.filter(\.isAvailable)
        guard let index = availableQueue.firstIndex(where: {
            $0.id == track.id
        }) else {
            return
        }
        if state.currentTrack?.id != track.id {
            reportTrackSessionIfNeeded(wasManualSkip: false)
        }
        let generation = UUID()
        playbackGeneration = generation
        acceptsPositionUpdates = false
        preloadedTrackID = nil
        engine.pause()
        loadedTrackID = nil
        PlaybackDiagnostics.log(
            "开始播放：id=\(track.id)，标题=\(track.title)，来源=\(track.sourceReference)"
        )
        restoredPositionApplied = true
        var loadingState = state
        loadingState.queue = availableQueue
        loadingState.currentIndex = index
        loadingState.isPlaying = false
        loadingState.position = 0
        loadingState.duration = availableQueue[index].duration
        state = loadingState
        PlaybackDiagnostics.log("当前歌曲状态已发布：id=\(track.id)")

        do {
            try await loadCurrent(generation: generation)
        } catch {
            guard playbackGeneration == generation else { return }
            PlaybackDiagnostics.log(
                "播放加载失败：id=\(track.id)，错误=\(error.localizedDescription)"
            )
            if resetOnFailure {
                resetAfterLoadFailure()
            }
            throw error
        }
        guard playbackGeneration == generation,
              state.currentTrack?.id == track.id else {
            return
        }
        acceptsPositionUpdates = true
        engine.seek(to: 0)
        engine.play()
        var playingState = state
        playingState.position = 0
        playingState.isPlaying = true
        state = playingState
        PlaybackDiagnostics.log("开始播放成功：id=\(track.id)，时长=\(state.duration)")
        try savePreferences()
    }

    func appendQueue(_ tracks: [TrackSnapshot]) {
        let available = tracks.filter(\.isAvailable)
        let existingIDs = Set(state.queue.map(\.id))
        let fresh = available.filter { !existingIDs.contains($0.id) }
        guard !fresh.isEmpty else { return }
        var updated = state
        updated.queue.append(contentsOf: fresh)
        state = updated
    }

    func removeTrack(id: String) throws {
        guard state.queue.contains(where: { $0.id == id }) else { return }
        let currentID = state.currentTrack?.id
        let remaining = state.queue.filter { $0.id != id }
        var next = state
        next.queue = remaining
        if currentID == id {
            playbackGeneration = UUID()
            acceptsPositionUpdates = false
            engine.pause()
            engine.unload()
            loadedTrackID = nil
            next.currentIndex = nil
            next.isPlaying = false
            next.position = 0
        } else {
            next.currentIndex = currentID.flatMap { current in
                remaining.firstIndex(where: { $0.id == current })
            }
        }
        state = next
        try savePreferences()
    }

    func pause() throws {
        // 取消尚在加载的自动播放意图，保留当前条目供用户手动恢复。
        playbackGeneration = UUID()
        engine.pause()
        var pausedState = state
        pausedState.isPlaying = false
        pausedState.position = engine.position
        state = pausedState
        try savePreferences()
    }

    func seek(to position: TimeInterval) throws {
        let clamped = clamp(position)
        engine.seek(to: clamped)
        var seekState = state
        seekState.position = clamped
        state = seekState
        try savePreferences()
    }

    func setVolume(_ volume: Double) throws {
        var volumeState = state
        volumeState.volume = min(max(volume, 0), 1)
        state = volumeState
        engine.volume = Float(volumeState.volume)
        try savePreferences()
    }

    func setMode(_ mode: PlaybackMode) throws {
        var modeState = state
        modeState.mode = mode
        state = modeState
        try savePreferences()
    }

    func setPlaybackRate(_ rate: Float) {
        engine.playbackRate = EqualizerSettings.clampedRate(rate)
    }

    func applyEqualizer(_ settings: EqualizerSettings) {
        engine.applyEqualizer(settings)
    }

    func persistCurrentState() throws {
        var persistedState = state
        persistedState.position = engine.position
        state = persistedState
        try savePreferences()
    }

    func playQueueItem(at index: Int) async throws {
        guard state.queue.indices.contains(index),
              state.queue[index].isAvailable else {
            return
        }
        try await playTrack(state.queue[index], in: state.queue)
    }

    func moveQueue(fromOffsets: IndexSet, toOffset: Int) throws {
        guard !fromOffsets.isEmpty else { return }
        let currentTrackID = state.currentTrack?.id
        let moving = fromOffsets.sorted().compactMap { index in
            state.queue.indices.contains(index) ? state.queue[index] : nil
        }
        let remaining = state.queue.enumerated().compactMap { index, track in
            fromOffsets.contains(index) ? nil : track
        }
        let removedBeforeDestination = fromOffsets.filter {
            $0 < toOffset
        }.count
        let insertionIndex = min(
            max(toOffset - removedBeforeDestination, 0),
            remaining.count
        )
        var reordered = remaining
        reordered.insert(contentsOf: moving, at: insertionIndex)
        var reorderedState = state
        reorderedState.queue = reordered
        reorderedState.currentIndex = currentTrackID.flatMap { id in
            reordered.firstIndex(where: { $0.id == id })
        }
        state = reorderedState
        try savePreferences()
    }

    func removeQueueItems(atOffsets: IndexSet) async throws {
        var validOffsets = IndexSet()
        for offset in atOffsets where state.queue.indices.contains(offset) {
            validOffsets.insert(offset)
        }
        guard !validOffsets.isEmpty else { return }
        let oldCurrentIndex = state.currentIndex
        let currentWasRemoved = oldCurrentIndex.map {
            validOffsets.contains($0)
        } ?? false
        let currentTrackID = state.currentTrack?.id
        var remaining = state.queue
        for index in validOffsets.sorted(by: >) {
            remaining.remove(at: index)
        }
        guard !remaining.isEmpty else {
            try clearQueue()
            return
        }

        if currentWasRemoved, let oldCurrentIndex {
            let removedBeforeCurrent = validOffsets.filter {
                $0 < oldCurrentIndex
            }.count
            let successorIndex = oldCurrentIndex - removedBeforeCurrent
            let startIndex = successorIndex < remaining.count
                ? successorIndex
                : 0
            let successor = (0..<remaining.count).compactMap { offset in
                let index = (startIndex + offset) % remaining.count
                return remaining[index].isAvailable
                    ? remaining[index]
                    : nil
            }.first
            guard let successor else {
                try clearQueue()
                return
            }
            try await playTrack(successor, in: remaining)
            return
        }

        var remainingState = state
        remainingState.queue = remaining
        remainingState.currentIndex = currentTrackID.flatMap { id in
            remaining.firstIndex(where: { $0.id == id })
        }
        state = remainingState
        try savePreferences()
    }

    func clearQueue() throws {
        playbackGeneration = UUID()
        acceptsPositionUpdates = false
        engine.pause()
        engine.unload()
        loadedTrackID = nil
        restoredPositionApplied = true
        var clearedState = state
        clearedState.queue = []
        clearedState.currentIndex = nil
        clearedState.isPlaying = false
        clearedState.position = 0
        clearedState.duration = 0
        state = clearedState
        try savePreferences()
    }

    func next() async throws {
        reportTrackSessionIfNeeded(wasManualSkip: true)
        let snapshotQueue = state.queue
        guard !snapshotQueue.isEmpty else { return }
        var excluded = Set<Int>()
        var attempts = 0
        let maxAttempts = min(4, snapshotQueue.count)
        while attempts < maxAttempts {
            guard let index = nextAvailableIndex(excluding: excluded) else { break }
            let candidate = snapshotQueue[index]
            do {
                try await playTrackInternal(candidate, in: snapshotQueue, resetOnFailure: false)
                if attempts > 0 {
                    onAutoSkipNotice?(String(localized: "当前音源暂不可播，已自动跳过"))
                }
                return
            } catch {
                guard candidate.sourceKind == .onlinePreview, snapshotQueue.count > 1 else {
                    resetAfterLoadFailure()
                    throw error
                }
                excluded.insert(index)
                attempts += 1
            }
        }
        resetAfterLoadFailure()
        throw PlaybackError.invalidSource
    }

    private func handlePlaybackFailure(reason: String) async {
        PlaybackDiagnostics.log("播放引擎回调失败：\(reason)")
        guard let current = state.currentTrack else { return }
        if current.sourceKind == .onlinePreview,
           let fresh = await OnlineCatalog.shared.resolveFreshPlayableTrack(title: current.title, artist: current.artist),
           let freshURL = fresh.previewURL?.absoluteString,
           freshURL != current.sourceReference {
            let resumeAt = max(0, state.position - 0.5)
            let updated = TrackSnapshot(
                id: current.id,
                title: current.title,
                artist: current.artist,
                album: fresh.isShortPreview ? "\(fresh.provider) · 试听" : fresh.provider,
                duration: current.duration,
                sourceKind: .onlinePreview,
                sourceReference: freshURL,
                artworkReference: current.artworkReference ?? fresh.artworkURL?.absoluteString,
                lyricsReference: current.lyricsReference,
                isLiked: current.isLiked,
                isAvailable: true,
                lastPlayedAt: current.lastPlayedAt
            )
            let updatedQueue = state.queue.map { $0.id == current.id ? updated : $0 }
            do {
                try await playTrackInternal(updated, in: updatedQueue, resetOnFailure: false)
                if resumeAt > 1 {
                    try? seek(to: resumeAt)
                }
                return
            } catch {}
        }
        if state.queue.count > 1 {
            do {
                try await next()
                onAutoSkipNotice?(String(localized: "当前音源中断，已切换下一首"))
                return
            } catch {}
        }
        var paused = state
        paused.isPlaying = false
        state = paused
    }

    private func preloadNextTrackIfNeeded() {
        guard let index = nextAvailableIndex(),
              state.queue.indices.contains(index) else { return }
        let nextTrack = state.queue[index]
        guard nextTrack.id != preloadedTrackID,
              nextTrack.id != state.currentTrack?.id else { return }
        preloadedTrackID = nextTrack.id
        if let url = sourceURL(for: nextTrack) {
            engine.preload(url: url)
        }
        if let art = nextTrack.artworkReference,
           art.hasPrefix("https://"),
           let artURL = URL(string: art) {
            Task(priority: .utility) {
                _ = await RemoteImageCache.shared.load(url: artURL, maxPixelSize: 600)
            }
        }
        if nextTrack.lyricsReference == nil,
           LyricsCacheStore.shared.cachedLyrics(for: nextTrack) == nil,
           !LyricsCacheStore.shared.isRecentlyNotFound(for: nextTrack) {
            let query = MusicResourceQuery(
                title: nextTrack.title,
                artist: nextTrack.artist,
                album: nextTrack.album,
                duration: nextTrack.duration,
                trackID: nextTrack.id
            )
            Task(priority: .utility) {
                let result = await OnlineMusicResources.shared.search(query, lyrics: true, cover: false)
                guard let lyrics = result.lyrics,
                      !lyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    await MainActor.run {
                        LyricsCacheStore.shared.markNotFound(for: nextTrack)
                    }
                    return
                }
                await MainActor.run {
                    if let url = try? LyricsCacheStore.shared.save(
                        primary: lyrics,
                        translated: result.translatedLyrics,
                        for: nextTrack
                    ) {
                        OnlineHistoryStore.shared.updateLyrics(trackID: nextTrack.id, lyricsReference: url.path)
                    }
                }
            }
        }
    }

    func previous() async throws {
        if engine.position > 3 {
            try seek(to: 0)
            return
        }
        guard let index = previousAvailableIndex() else { return }
        try await playTrack(state.queue[index], in: state.queue)
    }

    @discardableResult
    func observeState(
        _ observer: @escaping (PlaybackState) -> Void
    ) -> UUID {
        let id = UUID()
        stateObservers[id] = observer
        observer(state)
        return id
    }

    func removeStateObserver(_ id: UUID) {
        stateObservers[id] = nil
    }

    private func handleCompletion() async throws {
        reportTrackSessionIfNeeded(
            wasManualSkip: false,
            overridePosition: max(engine.position, state.duration)
        )
        if state.mode == .repeatOne {
            engine.seek(to: 0)
            engine.play()
            var repeatedState = state
            repeatedState.position = 0
            repeatedState.isPlaying = true
            state = repeatedState
            return
        }
        try await next()
    }

    private func ensureCurrentLoaded() async throws -> Bool {
        guard let track = state.currentTrack,
              loadedTrackID != track.id else {
            return state.currentTrack != nil
        }
        let generation = UUID()
        playbackGeneration = generation
        acceptsPositionUpdates = false
        try await loadCurrent(generation: generation)
        guard playbackGeneration == generation,
              state.currentTrack?.id == track.id else {
            return false
        }
        acceptsPositionUpdates = true
        return true
    }

    private func loadCurrent(generation: UUID) async throws {
        guard let track = state.currentTrack,
              let url = sourceURL(for: track) else {
            throw PlaybackError.invalidSource
        }
        PlaybackDiagnostics.log("加载音频资源：id=\(track.id)，路径=\(url.path)")
        try await engine.load(url: url)
        guard playbackGeneration == generation,
              state.currentTrack?.id == track.id else {
            return
        }
        engine.volume = Float(state.volume)
        loadedTrackID = track.id
        var loadedState = state
        loadedState.position = 0
        loadedState.duration = engine.duration > 0
            ? engine.duration
            : track.duration
        state = loadedState
        PlaybackDiagnostics.log(
            "音频资源加载完成：id=\(track.id)，引擎时长=\(engine.duration)，记录时长=\(track.duration)"
        )
    }

    private func resetAfterLoadFailure() {
        playbackGeneration = UUID()
        acceptsPositionUpdates = false
        engine.pause()
        engine.unload()
        loadedTrackID = nil
        restoredPositionApplied = true
        var clearedState = state
        clearedState.queue = []
        clearedState.currentIndex = nil
        clearedState.isPlaying = false
        clearedState.position = 0
        clearedState.duration = 0
        state = clearedState
    }

    private func availableTrackIndex() -> Int? {
        if state.currentTrack?.isAvailable == true {
            return state.currentIndex
        }
        guard !state.queue.isEmpty else { return nil }
        let current = state.currentIndex ?? -1
        for offset in 1...state.queue.count {
            let candidate = (current + offset) % state.queue.count
            if state.queue[candidate].isAvailable {
                return candidate
            }
        }
        return nil
    }

    private func nextAvailableIndex(excluding excluded: Set<Int> = []) -> Int? {
        guard !state.queue.isEmpty else { return nil }
        if state.mode == .shuffle {
            let candidates = state.queue.indices.filter {
                state.queue[$0].isAvailable && $0 != state.currentIndex && !excluded.contains($0)
            }
            guard !candidates.isEmpty else {
                return state.currentTrack?.isAvailable == true && !excluded.contains(state.currentIndex ?? -1)
                    ? state.currentIndex
                    : nil
            }
            return candidates[
                random.index(upperBound: candidates.count)
            ]
        }
        let current = state.currentIndex ?? -1
        for offset in 1...state.queue.count {
            let candidate = (current + offset) % state.queue.count
            if state.queue[candidate].isAvailable && !excluded.contains(candidate) {
                return candidate
            }
        }
        return nil
    }

    private func previousAvailableIndex() -> Int? {
        guard !state.queue.isEmpty else { return nil }
        let current = state.currentIndex ?? 0
        for offset in 1...state.queue.count {
            let candidate = (
                current - offset + state.queue.count
            ) % state.queue.count
            if state.queue[candidate].isAvailable {
                return candidate
            }
        }
        return nil
    }

    private func clamp(_ position: TimeInterval) -> TimeInterval {
        let duration = engine.duration > 0 ? engine.duration : state.duration
        return min(max(position, 0), max(duration, 0))
    }

    private func savePreferences() throws {
        preferences = PlaybackPreferences(
            volume: state.volume,
            mode: state.mode,
            lastTrackID: state.currentTrack?.id,
            lastPosition: state.position
        )
        try preferencesStore.savePlaybackPreferences(preferences)
    }

    private func sourceURL(for track: TrackSnapshot) -> URL? {
        switch track.sourceKind {
        case .importedFile:
            return URL(fileURLWithPath: track.sourceReference)
        case .mediaLibrary, .onlinePreview:
            return URL(string: track.sourceReference)
        }
    }
}

enum PlaybackError: Error {
    case invalidSource
}
