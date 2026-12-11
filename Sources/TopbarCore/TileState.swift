import Foundation

/// Что topbar сообщает своим значкам в Dock: значок — отдельная программа и сам этого не знает.
public struct TileState: Codable, Equatable, Sendable {
    public static let fileName = "state.json"

    public struct Profile: Codable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var color: String
        public init(id: String, name: String, color: String) { self.id = id; self.name = name; self.color = color }
    }

    public struct Session: Codable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var state: SessionStatus
        /// «ждёт ответа», «работает» — словами острова.
        public var note: String
        public init(id: String, title: String, state: SessionStatus, note: String) {
            self.id = id
            self.title = title
            self.state = state
            self.note = note
        }
    }

    public struct Music: Codable, Equatable, Sendable {
        public var title: String
        public var artist: String?
        public var isPlaying: Bool
        /// Имя файла обложки рядом с этим файлом. Новая обложка — новое имя, чтобы значок не показал старую.
        public var artwork: String?
        public init(title: String, artist: String?, isPlaying: Bool, artwork: String?) {
            self.title = title
            self.artist = artist
            self.isPlaying = isPlaying
            self.artwork = artwork
        }
    }

    public var profiles: [Profile] = []
    public var activeProfileId = ""
    public var sessions: [Session] = []
    public var limits: ClaudeUsage?
    public var music: Music?
    public init() {}

    /// Самое срочное состояние сессий и сколько их в нём: это и стоит на значке.
    public var urgent: (state: SessionStatus, count: Int)? {
        guard let top = sessions.map(\.state).min(by: { $0.urgency < $1.urgency }) else { return nil }
        return (top, sessions.filter { $0.state == top }.count)
    }
    public var activeProfile: Profile? { profiles.first { $0.id == activeProfileId } }

    public static func changed(main: String) -> String { SystemDockTile.identifierPrefix(main: main) + "state" }
}

/// Что значок просит сделать: передаётся topbar строкой в объявлении `TileAction.name`.
public enum TileAction: Codable, Equatable, Sendable {
    case selectProfile(id: String)
    case openSession(id: String)
    case musicToggle, musicNext, musicPrevious
    case configure

    public static func name(main: String) -> String { SystemDockTile.identifierPrefix(main: main) + "action" }

    public var encoded: String { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
    public init?(encoded: String) {
        guard let action = try? JSONDecoder().decode(TileAction.self, from: Data(encoded.utf8)) else { return nil }
        self = action
    }
}
