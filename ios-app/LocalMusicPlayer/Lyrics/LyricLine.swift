import Foundation

struct LyricLine: Identifiable, Equatable, Sendable {
    let id: UUID
    let timestamp: TimeInterval
    let text: String
    let translation: String?

    init(
        id: UUID = UUID(),
        timestamp: TimeInterval,
        text: String,
        translation: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.text = text
        self.translation = translation
    }
}
