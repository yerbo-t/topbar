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

    /// Календарь для виджета «Событие»: доступ даёт владелец, события — на неделю вперёд.
    public struct Agenda: Codable, Equatable, Sendable {
        public enum Access: String, Codable, Sendable { case notAsked, granted, denied }
        public var access: Access
        public var events: [AgendaEvent]
        public init(access: Access, events: [AgendaEvent]) { self.access = access; self.events = events }
    }

    public struct Weather: Codable, Equatable, Sendable {
        public var city: String
        public var report: WeatherReport?
        /// Последний запрос не удался: показывается прежний прогноз или «нет связи».
        public var isFailing: Bool
        public init(city: String, report: WeatherReport?, isFailing: Bool) { self.city = city; self.report = report; self.isFailing = isFailing }
    }

    /// Последний ответ своего виджета.
    public struct CommandResult: Codable, Equatable, Sendable {
        /// Строки последнего удачного ответа: при ошибке прежний ответ остаётся.
        public var lines: [String]
        /// Когда пришёл этот ответ; nil — удачного ещё не было.
        public var time: Double?
        /// Почему последний запуск не удался; nil — удался.
        public var failure: String?
        public var isRunning: Bool
        public init(lines: [String] = [], time: Double? = nil, failure: String? = nil, isRunning: Bool = false) {
            self.lines = lines
            self.time = time
            self.failure = failure
            self.isRunning = isRunning
        }
    }

    public var profiles: [Profile] = []
    public var activeProfileId = ""
    public var sessions: [Session] = []
    public var limits: ClaudeUsage?
    public var music: Music?
    /// Только пока виджет в ряду. Необязательные: значок прежней версии читает новое состояние и наоборот.
    public var agenda: Agenda?
    /// nil — виджета в ряду нет или город не выбран.
    public var weather: Weather?
    /// Ответы своих виджетов по номеру виджета, только тех, что в ряду.
    public var commands: [String: CommandResult]?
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
    /// Спросить доступ к календарю: окно с вопросом может показать только topbar.
    case askCalendar
    /// Запустить команду своего виджета сейчас. Только номер: объявление может послать любая программа, текст команды им не передаётся.
    case runCommand(id: String)
    /// Открыть окно topbar сразу там, где это правится: выбор города, свой виджет.
    case chooseCity
    case editCommand(id: String)

    public static func name(main: String) -> String { SystemDockTile.identifierPrefix(main: main) + "action" }

    public var encoded: String { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
    public init?(encoded: String) {
        guard let action = try? JSONDecoder().decode(TileAction.self, from: Data(encoded.utf8)) else { return nil }
        self = action
    }
}
