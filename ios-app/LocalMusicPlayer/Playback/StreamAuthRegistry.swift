import Foundation

/// Thread-safe registry mapping remote stream URL prefixes to custom HTTP headers
/// (e.g. Basic Auth for WebDAV/AList, X-Emby-Token/api_key or Bearer token for NAS/Cloud drives).
final class StreamAuthRegistry: @unchecked Sendable {
    static let shared = StreamAuthRegistry()

    private let lock = NSLock()
    private var prefixHeaders: [String: [String: String]] = [:]

    private init() {}

    func register(headers: [String: String], forPrefix prefix: String) {
        let trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lock.lock()
        prefixHeaders[trimmed] = headers
        lock.unlock()
    }

    func removeHeaders(forPrefix prefix: String) {
        let trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.lock()
        prefixHeaders.removeValue(forKey: trimmed)
        lock.unlock()
    }

    func removeAll() {
        lock.lock()
        prefixHeaders.removeAll()
        lock.unlock()
    }

    func headers(for url: URL) -> [String: String]? {
        let abs = url.absoluteString
        lock.lock()
        let snapshot = prefixHeaders
        lock.unlock()
        // Prefer the longest matching prefix
        let matches = snapshot
            .filter { abs.hasPrefix($0.key) }
            .sorted { $0.key.count > $1.key.count }
        return matches.first?.value
    }
}
