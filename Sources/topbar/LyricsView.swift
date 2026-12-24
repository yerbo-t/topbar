import SwiftUI
import TopbarCore

/// Текст песни на месте вкладок. Перед первым запросом спрашивает согласие прямо здесь: окно с вопросом свернуло бы остров.
struct LyricsView: View {
    @ObservedObject var model: IslandViewModel
    @ObservedObject var lyrics: LyricsModel

    var body: some View {
        if !Settings.allowsLyrics {
            note("Чтобы найти текст, название песни, исполнитель и длительность уйдут в службу lrclib.net.", button: "Согласен") { model.allowLyrics() }
        } else {
            switch lyrics.state {
            case .loading: note("Ищу текст…")
            case .missing: note("Текста этой песни в lrclib.net нет.")
            case .failed(let reason): note(reason, button: "Повторить") { if let np = model.nowPlaying { lyrics.retry(np) } }
            case .found(.instrumental): note("Песня без слов.")
            // `id`: у следующей песни прокрутка начинается заново.
            case .found(.plain(let lines)): scroll(lines.indices) { line(lines[$0], isCurrent: false, isPast: false) }.id(lyrics.key)
            case .found(.synced(let lines)): synced(lines).id(lyrics.key)
            }
        }
    }

    private func synced(_ lines: [Lyrics.Line]) -> some View {
        TimelineView(.periodic(from: .now, by: model.nowPlaying?.playing == true ? 0.3 : 3600)) { context in
            let current = model.nowPlaying?.position(at: context.date).flatMap { Lyrics.currentIndex(lines, at: $0) }
            ScrollViewReader { proxy in
                scroll(lines.indices) { index in
                    line(lines[index].text, isCurrent: index == current, isPast: current.map { index < $0 } ?? false).id(index)
                }
                .onAppear { if let current { proxy.scrollTo(current, anchor: .center) } }
                .onChange(of: current) { _, index in
                    withAnimation(Look.reduceMotion ? nil : .easeOut(duration: 0.25)) { proxy.scrollTo(index ?? 0, anchor: .center) }
                }
            }
        }
    }

    private func scroll<Row: View>(_ indices: Range<Int>, @ViewBuilder row: @escaping (Int) -> Row) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(indices, id: \.self, content: row)
                Text("Текст: lrclib.net").font(.system(size: 11)).foregroundStyle(Look.muted).padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func line(_ text: String, isCurrent: Bool, isPast: Bool) -> some View {
        Text(text.isEmpty ? "♪" : text)
            .font(.system(size: isCurrent ? 15 : 13.5, weight: .semibold))
            .foregroundStyle(Color.white.opacity(isCurrent ? 1 : isPast ? 0.28 : 0.55))
            .fixedSize(horizontal: false, vertical: true)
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
