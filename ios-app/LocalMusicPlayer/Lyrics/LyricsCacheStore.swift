import CryptoKit
import Foundation

struct CachedLyricsPayload: Equatable, Sendable {
    let primary: String
    let translated: String?
    let filePath: String
}

@MainActor
final class LyricsCacheStore {
    static let shared = LyricsCacheStore()

    private struct IndexEntry: Codable, Sendable {
        enum Status: String, Codable, Sendable {
            case found
            case notFound
        }

        let canonicalID: String
        let signature: String?
        let status: Status
        let fileName: String?
        let translatedFileName: String?
        let updatedAt: Date
    }

    private struct StoragePayload: Codable, Sendable {
        var entriesByID: [String: IndexEntry]
        var idBySignature: [String: String]
    }

    private let directory: URL
    private let persistsToDisk: Bool
    private let fileManager: FileManager
    private let negativeTTL: TimeInterval
    private let maxMemoryEntries = 40
    private var entriesByID: [String: IndexEntry] = [:]
    private var idBySignature: [String: String] = [:]
    private var memoryCache: [String: CachedLyricsPayload] = [:]
    private var memoryOrder: [String] = []

    convenience init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.init(directory: support.appendingPathComponent("AiYueLyricsCache"), persistsToDisk: true)
    }

    init(directory: URL, persistsToDisk: Bool = true, negativeTTL: TimeInterval = 7 * 86_400, fileManager: FileManager = .default) {
        self.directory = directory
        self.persistsToDisk = persistsToDisk
        self.negativeTTL = negativeTTL
        self.fileManager = fileManager
        if persistsToDisk {
            loadIndex()
        }
    }

    static func ephemeral() -> LyricsCacheStore {
        LyricsCacheStore(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent("AiYueLyricsEphemeral-\(UUID().uuidString)"),
            persistsToDisk: false
        )
    }

    var cachedTrackCount: Int {
        entriesByID.values.filter { $0.status == .found }.count
    }

    static func signature(title: String, artist: String) -> String? {
        let t = CoverQueryPolicy.foldingChinese(CoverQueryPolicy.cleanedTitle(title))
        let a = CoverQueryPolicy.foldingChinese(CoverQueryPolicy.primaryArtist(artist))
        guard !t.isEmpty, !a.isEmpty else { return nil }
        return "\(t)|\(a)"
    }

    func cachedLyrics(for track: TrackSnapshot) -> CachedLyricsPayload? {
        cachedLyrics(trackID: track.id, title: track.title, artist: track.artist)
    }

    func cachedLyrics(trackID: String, title: String, artist: String) -> CachedLyricsPayload? {
        guard persistsToDisk else { return nil }
        let cid = TasteProfileStore.canonicalTrackID(trackID)
        let sig = Self.signature(title: title, artist: artist)
        let resolvedID: String? = {
            if let entry = entriesByID[cid], entry.status == .found {
                return cid
            }
            if let sig, let mapped = idBySignature[sig], let entry = entriesByID[mapped], entry.status == .found {
                return mapped
            }
            return nil
        }()
        guard let targetID = resolvedID, let entry = entriesByID[targetID], entry.status == .found else {
            return nil
        }

        if let hit = memoryCache[targetID] {
            touchMemoryOrder(targetID)
            return hit
        }

        guard let fileName = entry.fileName else { return nil }
        let primaryURL = directory.appendingPathComponent(fileName)
        guard let primary = try? String(contentsOf: primaryURL, encoding: .utf8),
              !primary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            entriesByID.removeValue(forKey: targetID)
            saveIndex()
            return nil
        }
        let translated: String? = entry.translatedFileName.flatMap { name in
            let url = directory.appendingPathComponent(name)
            guard let text = try? String(contentsOf: url, encoding: .utf8),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return text
        }
        let payload = CachedLyricsPayload(primary: primary, translated: translated, filePath: primaryURL.path)
        storeInMemory(payload, id: targetID)
        return payload
    }

    func isRecentlyNotFound(for track: TrackSnapshot, now: Date = .now) -> Bool {
        isRecentlyNotFound(trackID: track.id, title: track.title, artist: track.artist, now: now)
    }

    func isRecentlyNotFound(trackID: String, title: String, artist: String, now: Date = .now) -> Bool {
        guard persistsToDisk else { return false }
        let cid = TasteProfileStore.canonicalTrackID(trackID)
        let entry: IndexEntry? = entriesByID[cid]
            ?? Self.signature(title: title, artist: artist).flatMap { idBySignature[$0] }.flatMap { entriesByID[$0] }
        guard let entry, entry.status == .notFound else { return false }
        return now.timeIntervalSince(entry.updatedAt) < negativeTTL
    }

    @discardableResult
    func save(primary: String, translated: String? = nil, for track: TrackSnapshot, now: Date = .now) throws -> URL {
        let cid = TasteProfileStore.canonicalTrackID(track.id)
        let sig = Self.signature(title: track.title, artist: track.artist)
        let stem = sha256Hex(cid)

        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let primaryName = "\(stem).lrc"
        let primaryURL = directory.appendingPathComponent(primaryName)
        try primary.write(to: primaryURL, atomically: true, encoding: .utf8)

        var translatedName: String?
        if let translated, !translated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let tName = "\(stem).tlrc"
            let tURL = directory.appendingPathComponent(tName)
            try translated.write(to: tURL, atomically: true, encoding: .utf8)
            translatedName = tName
        }

        if persistsToDisk {
            entriesByID[cid] = IndexEntry(
                canonicalID: cid,
                signature: sig,
                status: .found,
                fileName: primaryName,
                translatedFileName: translatedName,
                updatedAt: now
            )
            if let sig {
                idBySignature[sig] = cid
            }
            saveIndex()
            storeInMemory(CachedLyricsPayload(primary: primary, translated: translated, filePath: primaryURL.path), id: cid)
        }
        return primaryURL
    }

    func markNotFound(for track: TrackSnapshot, now: Date = .now) {
        guard persistsToDisk else { return }
        let cid = TasteProfileStore.canonicalTrackID(track.id)
        if let existing = entriesByID[cid], existing.status == .found {
            return
        }
        let sig = Self.signature(title: track.title, artist: track.artist)
        entriesByID[cid] = IndexEntry(
            canonicalID: cid,
            signature: sig,
            status: .notFound,
            fileName: nil,
            translatedFileName: nil,
            updatedAt: now
        )
        if let sig, idBySignature[sig] == nil {
            idBySignature[sig] = cid
        }
        saveIndex()
    }

    func clearCache() {
        entriesByID.removeAll()
        idBySignature.removeAll()
        memoryCache.removeAll()
        memoryOrder.removeAll()
        if persistsToDisk {
            try? fileManager.removeItem(at: directory)
        }
    }

    private func storeInMemory(_ payload: CachedLyricsPayload, id: String) {
        memoryCache[id] = payload
        touchMemoryOrder(id)
        while memoryOrder.count > maxMemoryEntries {
            let evicted = memoryOrder.removeFirst()
            memoryCache.removeValue(forKey: evicted)
        }
    }

    private func touchMemoryOrder(_ id: String) {
        memoryOrder.removeAll { $0 == id }
        memoryOrder.append(id)
    }

    private var indexURL: URL {
        directory.appendingPathComponent("index.json")
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let payload = try? JSONDecoder().decode(StoragePayload.self, from: data) else {
            return
        }
        entriesByID = payload.entriesByID
        idBySignature = payload.idBySignature
    }

    private func saveIndex() {
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let payload = StoragePayload(entriesByID: entriesByID, idBySignature: idBySignature)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    private func sha256Hex(_ value: String) -> String {
        let digest = SHA256.hash(data: Data(value.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
