import SwiftUI
import TopbarCore

/// Текст песни на месте вкладок. Перед первым запросом спрашивает согласие прямо здесь: окно с вопросом свернуло бы остров.
struct LyricsView: View {
    @ObservedObject var model: IslandViewModel
    @ObservedObject var lyrics: LyricsModel

    var body: some View {
        if !Settings.allowsLyrics {
            note("Чтобы найти текст, название песни, исполнитель и длительность уйдут в lrclib.net, а если там пусто или не отвечает — в lyrics.ovh.", button: "Согласен") { model.allowLyrics() }
        } else {
            switch lyrics.state {
            case .loading: note("Ищу текст…")
            case .missing where lyrics.hasRejected:
                note("Другого текста у этой песни нет.", button: "Вернуть прежний") { if let np = model.nowPlaying { lyrics.restore(np) } }
            case .missing: note("Текста этой песни нет ни в lrclib.net, ни в lyrics.ovh.")
            case .failed(let reason): note(reason, button: "Повторить") { if let np = model.nowPlaying { lyrics.retry(np) } }
            case .found(.instrumental, _): note("Песня без слов.")
            // `id`: у следующей песни прокрутка начинается заново.
            case .found(.plain(let lines), let source):
                scroll(.plain(lines), source: source) {
                    ForEach(lines.indices, id: \.self) { index in
                        text(lines[index].isEmpty ? " " : lines[index]).foregroundStyle(Color.white.opacity(0.8))
                    }
                }
                .id(lyrics.key)
            case .found(.synced(let lines), let source): synced(lines, source: source).id(lyrics.key)
            }
        }
    }

    private func synced(_ lines: [Lyrics.Line], source: String) -> some View {
        TimelineView(.periodic(from: .now, by: model.nowPlaying?.playing == true ? 0.1 : 3600)) { context in
            let current = model.nowPlaying?.position(at: context.date).flatMap { Lyrics.currentIndex(lines, at: $0 + Lyrics.lead) }
            ScrollViewReader { proxy in
                scroll(.synced(lines), source: source) {
                    ForEach(lines.indices, id: \.self) { index in
                        row(lines[index], isCurrent: index == current, isPast: current.map { index < $0 } ?? false).id(index)
                    }
                }
                .onAppear { if let current { proxy.scrollTo(current, anchor: .center) } }
                .onChange(of: current) { _, index in
                    withAnimation(Look.reduceMotion ? nil : .smooth(duration: 0.55)) { proxy.scrollTo(index ?? 0, anchor: .center) }
                }
            }
        }
    }

    /// Текущая строка крупнее за счёт масштаба, а не кегля: кегль переносил бы слова и дёргал строки.
    private func row(_ line: Lyrics.Line, isCurrent: Bool, isPast: Bool) -> some View {
        // Постоянный контейнер: с `Group` строка при смене ветки заменялась бы, и увеличение шло бы скачком.
        ZStack(alignment: .leading) {
            if isCurrent, !line.words.isEmpty {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: model.nowPlaying?.playing != true)) { context in
                    text(karaoke(line, at: (model.nowPlaying?.position(at: context.date) ?? line.time) + Lyrics.lead))
                }
            } else {
                text(line.text.isEmpty ? "♪" : line.text)
                    .foregroundStyle(Color.white.opacity(isCurrent ? 1 : isPast ? 0.26 : 0.5))
            }
        }
        .scaleEffect(isCurrent ? Self.zoom : 1, anchor: .leading)
        .animation(Look.reduceMotion ? nil : .smooth(duration: 0.4), value: isCurrent)
        .animation(Look.reduceMotion ? nil : .smooth(duration: 0.4), value: isPast)
    }

    /// Слова, до которых дошла песня, светлеют по одному.
    private func karaoke(_ line: Lyrics.Line, at position: Double) -> AttributedString {
        var result = AttributedString()
        for (index, word) in line.words.enumerated() {
            let next = index + 1 < line.words.count ? line.words[index + 1].time : nil
            var progress = Lyrics.wordProgress(start: word.time, next: next, at: position)
            if Look.reduceMotion { progress = progress > 0 ? 1 : 0 }
            var part = AttributedString(word.text)
            part.foregroundColor = Color.white.opacity(0.4 + 0.6 * progress)
            result += part
        }
        return result
    }

    private static let zoom = 1.12

    private func text(_ string: String) -> some View { sized(Text(string)) }
    private func text(_ string: AttributedString) -> some View { sized(Text(string)) }

    private func sized(_ text: Text) -> some View {
        text.font(.system(size: 14, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
            // Справа запас под увеличенную строку.
            .frame(maxWidth: (IslandListLayout.sideWidth - 2 * IslandListLayout.sidePad) / Self.zoom, alignment: .leading)
    }

    private func scroll<Rows: View>(_ shown: Lyrics, source: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(spacing: 4) {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 9) {
                rows()
                Text("Текст: \(source)").font(.system(size: 11)).foregroundStyle(Look.muted).padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        }
        // Строки у краёв растворяются, а не обрезаются.
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                                     .init(color: .black, location: 0.92), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
            HStack {
                Spacer()
                Button("Не тот текст") { if let np = model.nowPlaying { lyrics.reject(shown, for: np) } }
                    .buttonStyle(QuietButtonStyle(compact: true))
                    .help("Убрать этот текст у этой песни и поискать другой")
            }
        }
    }

    private func note(_ text: String, button: String? = nil, action: @escaping () -> Void = {}) -> some View {
        VStack(spacing: 8) {
            Text(text).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let button { Button(button, action: action).buttonStyle(QuietButtonStyle(compact: true)) }
        }
        .font(.system(size: 12))
        .foregroundStyle(Look.muted)
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
    }
}
