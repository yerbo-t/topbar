import Foundation
import TopbarCore

/// Грузит текст играющей песни: из lrclib.net, а когда там пусто — из lyrics.ovh. Уходят только название, исполнитель и длительность
/// (во вторую — без длительности), и только пока текст открыт.
@MainActor
final class LyricsModel: ObservableObject {
    enum State: Equatable {
        case loading
        case found(Lyrics, source: String)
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
            var isFinal = true
            do {
                let found = try await Self.find(title: track.title, artist: artist, duration: track.duration)
                isFinal = found.isFinal
                result = found.text.map { State.found($0, source: found.source) } ?? .missing
            } catch let error as Busy {
                self?.waitUntil = Date().addingTimeInterval(error.seconds)
                result = .failed("Служба просит подождать.")
            } catch {
                result = .failed("Не получилось загрузить: \(error.localizedDescription)")
            }
            guard let self, !Task.isCancelled, self.key == next else { return }
            // Ответ запасной службы вместо молчащей основной не запоминаем: в следующий раз спросим основную снова.
            if case .failed = result {} else if isFinal { self.cache[next] = result }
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

    private struct Found {
        var text: Lyrics?
        var source = "lrclib.net"
        var isFinal = true
    }

    /// Основная служба, а если у неё пусто или она не отвечает — запасная.
    private nonisolated static func find(title: String, artist: String, duration: Double?) async throws -> Found {
        var primaryError: Error?
        do {
            if let text = try await lrclib(title: title, artist: artist, duration: duration) { return Found(text: text) }
        } catch let error as Busy {
            throw error
        } catch {
            primaryError = error
        }
        do {
            if let text = try await ovh(title: title, artist: artist) {
                return Found(text: text, source: "lyrics.ovh", isFinal: primaryError == nil)
            }
        } catch let error as Busy {
            throw error
        } catch {
            throw primaryError ?? error
        }
        if let primaryError { throw primaryError }
        return Found(text: nil)
    }

    private nonisolated static func lrclib(title: String, artist: String, duration: Double?) async throws -> Lyrics? {
        var found: Lyrics?
        // Без исполнителя и с длительностью вне часа служба точный запрос отвергает: сразу к поиску.
        if !artist.isEmpty, duration.map({ (1...3600).contains($0) }) ?? true {
            var exact = [("track_name", title), ("artist_name", artist)]
            if let duration { exact.append(("duration", String(Int(duration.rounded())))) }
            if let data = try await get(lrclibURL("/api/get", exact)) {
                found = Lyrics.make(try JSONDecoder().decode(Lyrics.Record.self, from: data))
            }
        }
        // Слова со временем или «без слов» — лучше не найти.
        if let found, found.rank == 3 || found == .instrumental { return found }
        let first = Lyrics.firstArtist(artist), clean = Lyrics.cleanTitle(title)
        var queries = [(title, artist)]
        if first != artist { queries.append((title, first)) }
        if clean != title { queries.append((clean, first)) }
        var others: [Lyrics.Record] = []
        for (name, singer) in queries {
            guard let data = try await get(lrclibURL("/api/search", [("track_name", name), ("artist_name", singer)])) else { continue }
            let records = try JSONDecoder().decode([Lyrics.Record].self, from: data)
            others += records
            // Точная запись уже есть — поиск нужен лишь за словами со временем, один раз.
            if let better = Lyrics.best(records, duration: duration), better.rank > (found?.rank ?? -1) { found = better }
            if found != nil { break }
        }
        return found ?? Lyrics.anyPlain(others)
    }

    private nonisolated static func ovh(title: String, artist: String) async throws -> Lyrics? {
        guard !artist.isEmpty else { return nil }
        let first = Lyrics.firstArtist(artist), clean = Lyrics.cleanTitle(title)
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove("/")
        for name in clean == title ? [title] : [title, clean] {
            guard let singer = first.addingPercentEncoding(withAllowedCharacters: allowed),
                  let song = name.addingPercentEncoding(withAllowedCharacters: allowed),
                  let url = URL(string: "https://api.lyrics.ovh/v1/\(singer)/\(song)"),
                  let data = try await get(url) else { continue }
            if let text = Lyrics.plainText(try JSONDecoder().decode([String: String].self, from: data)["lyrics"] ?? "") { return text }
        }
        return nil
    }

    private nonisolated static func lrclibURL(_ path: String, _ query: [(String, String)]) -> URL {
        var parts = URLComponents(string: "https://lrclib.net" + path)!
        parts.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // «+» служба читает как пробел.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url!
    }

    /// nil — такой записи нет (404).
    private nonisolated static func get(_ url: URL) async throws -> Data? {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        switch http.statusCode {
        case 200: return data
        case 404: return nil
        case 429: throw Busy(seconds: http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 60)
        default: throw URLError(.badServerResponse)
        }
    }
}
