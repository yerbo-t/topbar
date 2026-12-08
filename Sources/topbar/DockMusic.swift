import AppKit
import SwiftUI
import TopbarCore

/// Музыка: обложка с названием и тремя кнопками (или одним значком) на том же плеере, что и остров.
/// Щелчок по обложке открывает окошко с ходом трека.
struct DockMusicView: View {
    static let popoverId = "music"
    @ObservedObject var model: DockModel
    @ObservedObject var island: IslandViewModel
    let size: CGFloat
    @State private var hovering = false
    /// Цвет обложки; пересчитывается, только когда сменилась картинка: плеер обновляется каждую секунду.
    @State private var accent = DockTheme.music

    var body: some View {
        let isNarrow = model.style.isMusicNarrow
        HStack(spacing: size * 0.12) {
            ArtworkView(image: island.artwork, size: size, radius: size * 0.2)
                .dockTap(press)
                .accessibilityLabel(island.nowPlaying == nil ? "Открыть источник музыки" : "Плеер: \(island.nowPlaying?.title ?? "")")
            if !isNarrow { details }
        }
        .frame(width: isNarrow ? size : size * DockSizing.musicUnits, height: size)
        .background { if !isNarrow { RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(DockTheme.gradient(accent)) } }
        .onChange(of: island.artwork, initial: true) { _, image in
            accent = image.flatMap(DockTheme.accent(of:))?.darkened() ?? DockTheme.music
        }
        .dockDecoration(name: island.nowPlaying?.title ?? "Музыка", isRunning: false, hovering: $hovering)
        .popover(isPresented: Binding(get: { model.openPopoverId == Self.popoverId && island.nowPlaying != nil },
                                      set: { if !$0, model.openPopoverId == Self.popoverId { model.openPopoverId = nil } }), arrowEdge: .top) { player }
        // Играть перестало, пока окошко открыто: само оно закроется, а Dock так и считал бы его открытым и не прятался.
        .onChange(of: island.nowPlaying == nil) { _, isSilent in
            if isSilent, model.openPopoverId == Self.popoverId { model.openPopoverId = nil }
        }
    }

    private var details: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(island.nowPlaying?.title ?? "Музыка не играет")
                    .font(.system(size: max(10, size * 0.21), weight: .semibold)).lineLimit(1)
                if let playing = island.nowPlaying { controls(playing, scale: size * 0.38, spacing: size * 0.16) }
            }
            .foregroundStyle(.white)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var player: some View {
        if let playing = island.nowPlaying {
            VStack(spacing: 10) {
                ArtworkView(image: island.artwork, size: 200, radius: 16)
                VStack(spacing: 2) {
                    Text(playing.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    if let artist = playing.artist { Text(artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1) }
                }
                ProgressRow(model: island, np: playing)
                controls(playing, scale: 34, spacing: 22)
                if let name = island.mediaSourceName {
                    Button("Открыть \(name)") {
                        model.openPopoverId = nil
                        openSource()
                    }
                    .buttonStyle(DockChipStyle(fill: DockTheme.color(accent), isWide: true))
                }
            }
            .frame(width: 220)
            .padding(14)
            .background(DockTheme.gradient(accent).opacity(0.45))
        }
    }

    private func controls(_ playing: NowPlaying, scale: CGFloat, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            control("backward.fill", "Предыдущий", scale) { island.mediaPrevious() }
            control(playing.playing ? "pause.fill" : "play.fill", playing.playing ? "Пауза" : "Играть", scale) { island.mediaToggle() }
            control("forward.fill", "Следующий", scale) { island.mediaNext() }
        }
    }

    private func control(_ symbol: String, _ label: String, _ scale: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: max(10, scale * 0.63))).frame(width: scale, height: scale * 1.1) }
            .buttonStyle(DockButtonStyle())
            .accessibilityLabel(label)
    }

    private func press() {
        guard island.nowPlaying != nil else { return openSource() }
        model.openPopoverId = model.openPopoverId == Self.popoverId ? nil : Self.popoverId
    }

    private func openSource() {
        if !island.activateMediaSource() {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Music.app"), configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
