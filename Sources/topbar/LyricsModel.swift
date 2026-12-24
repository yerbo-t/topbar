import Foundation
import TopbarCore

/// Грузит текст играющей песни из lrclib.net. Туда уходят только название, исполнитель и длительность, и только пока текст открыт.
@MainActor
final class LyricsModel: ObservableObject {
    enum State: Equatable {
        case loading
        case found(Lyrics)
        case missing
        case failed(String)
    }

    @Published private(set) var state = State.loading
    /// Какая песня сейчас в `state`.
    private(set) var key = ""
    private var task: Task<Void, Never>?
    /// Уже найденное, пока приложение работает: обратно переключённый трек не грузится заново.
    private var cache: [String: State] = [:]
    /// Служба попросила подождать (429): раньше этого не спрашиваем.
    private var waitUntil = Date.distantPast

    /// Без кеша и файлов на диске.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.httpAdditionalHeaders = ["User-Agent": "topbar/" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")]
        return URLSession(configuration: config)
    }()

    func show(_ track: NowPlaying) {
        let artist = track.artist ?? ""
        // Длительность в ключе: у другой версии песни время строк другое.
        let next = artist + "\n" + track.title + "\n" + String(Int((track.duration ?? 0).rounded()))
        guard next != key else { return }
        key = next
        task?.cancel()
        if let cached = cache[next] { state = cached; return }
        state = .loading
        guard Date() >= waitUntil else { state = .failed("Служба просит подождать."); return }
        task = Task { [weak self] in
            let result: State
            do {
                result = try await Self.find(title: track.title, artist: artist, duration: track.duration).map(State.found) ?? .missing
            } catch let error as Busy {
                self?.waitUntil = Date().addingTimeInterval(error.seconds)
                result = .failed("Служба просит подождать.")
            } catch {
                result = .failed("Не получилось загрузить: \(error.localizedDescription)")
            }
            guard let self, !Task.isCancelled, self.key == next else { return }
            if case .failed = result {} else { self.cache[next] = result }
            self.state = result
        }
    }

    /// Текст убрали с экрана: незаконченный поиск не продолжаем.
    func stop() {
        task?.cancel()
        if state == .loading { key = "" }
    }

    func retry(_ track: NowPlaying) {
        key = ""
        show(track)
    }

    private struct Busy: Error { var seconds: Double }

    private nonisolated static func find(title: String, artist: String, duration: Double?) async throws -> Lyrics? {
        // Без исполнителя и с длительностью вне часа служба точный запрос отвергает: сразу к поиску.
        if !artist.isEmpty, duration.map({ (1...3600).contains($0) }) ?? true {
            var exact = [("track_name", title), ("artist_name", artist)]
            if let duration { exact.append(("duration", String(Int(duration.rounded())))) }
            if let data = try await get("/api/get", exact),
               let found = Lyrics.make(try JSONDecoder().decode(Lyrics.Record.self, from: data)) { return found }
        }
        var names = [artist]
        if Lyrics.firstArtist(artist) != artist { names.append(Lyrics.firstArtist(artist)) }
        for name in names {
            guard let data = try await get("/api/search", [("track_name", title), ("artist_name", name)]) else { continue }
            if let found = Lyrics.best(try JSONDecoder().decode([Lyrics.Record].self, from: data), duration: duration) { return found }
        }
        return nil
    }

    /// nil — такой записи нет (404).
    private nonisolated static func get(_ path: String, _ query: [(String, String)]) async throws -> Data? {
        var parts = URLComponents(string: "https://lrclib.net" + path)!
        parts.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // «+» служба читает как пробел.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        let (data, response) = try await session.data(from: parts.url!)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200: return data
        case 404: return nil
        case 429: throw Busy(seconds: http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 60)
        default: throw URLError(.badServerResponse)
        }
    }
}
