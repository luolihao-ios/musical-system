import Foundation
import SwiftData

enum TrackSourceKind: String, Codable, Sendable {
    case importedFile
    case mediaLibrary
    // 仅用于当前播放队列，不写入本地歌曲资料库。
    case onlinePreview
}

@Model
final class TrackRecord {
    @Attribute(.unique) var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var sourceKindRaw: String
    var sourceReference: String
    var artworkReference: String?
    var lyricsReference: String?
    var isLiked: Bool
    var isAvailable: Bool
    var lastPlayedAt: Date?
    // 可空新增字段让旧资料库保留歌曲；历史为空意味着未知，而非已搜索无结果。
    var artworkOriginRaw: String? = nil
    var coverSearchHistoryData: Data? = nil

    var sourceKind: TrackSourceKind {
        get { TrackSourceKind(rawValue: sourceKindRaw) ?? .importedFile }
        set { sourceKindRaw = newValue.rawValue }
    }

    init(
        id: String,
        title: String,
        artist: String,
        album: String,
        duration: Double,
        sourceKind: TrackSourceKind,
        sourceReference: String,
        artworkReference: String? = nil,
        lyricsReference: String? = nil,
        isLiked: Bool = false,
        isAvailable: Bool = true,
        lastPlayedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.sourceKindRaw = sourceKind.rawValue
        self.sourceReference = sourceReference
        self.artworkReference = artworkReference
        self.lyricsReference = lyricsReference
        self.isLiked = isLiked
        self.isAvailable = isAvailable
        self.lastPlayedAt = lastPlayedAt
    }
}

struct TrackSnapshot: Identifiable, Equatable, Codable, Sendable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let sourceKind: TrackSourceKind
    let sourceReference: String
    let artworkReference: String?
    let lyricsReference: String?
    let isLiked: Bool
    let isAvailable: Bool
    let lastPlayedAt: Date?

    var isShortPreview: Bool {
        sourceKind == .onlinePreview && (album.hasPrefix("iTunes") || album.contains("试听"))
    }

    /// 仅本地或系统曲库曲目展示专辑名；在线曲目的 album 字段仅作内部试听标记，不在界面展示接口名。
    var displayAlbum: String {
        sourceKind == .onlinePreview ? "" : album
    }

    init(
        id: String,
        title: String,
        artist: String,
        album: String,
        duration: Double,
        sourceKind: TrackSourceKind,
        sourceReference: String,
        artworkReference: String? = nil,
        lyricsReference: String? = nil,
        isLiked: Bool = false,
        isAvailable: Bool = true,
        lastPlayedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.sourceKind = sourceKind
        self.sourceReference = sourceReference
        self.artworkReference = artworkReference
        self.lyricsReference = lyricsReference
        self.isLiked = isLiked
        self.isAvailable = isAvailable
        self.lastPlayedAt = lastPlayedAt
    }

    @MainActor
    init(_ record: TrackRecord) {
        id = record.id
        title = record.title
        artist = record.artist
        album = record.album
        duration = record.duration
        sourceKind = record.sourceKind
        sourceReference = record.sourceReference
        artworkReference = record.artworkReference
        lyricsReference = record.lyricsReference
        isLiked = record.isLiked
        isAvailable = record.isAvailable
        lastPlayedAt = record.lastPlayedAt
    }
}
