import AppKit
import SwiftUI
import TopbarCore

/// Закреплённые значки строки меню в панели раскрытого острова: плитки в два столбца, нажатие нажимает настоящий значок,
/// даже если он спрятан. Подписаны заголовком «Закреплённые значки», у каждой плитки — название значка из строки меню
/// («🟢 Hetzner»), а не только иконка приложения: у SwiftBar и подобных иконка приложения не похожа на сам значок.
struct PinTilesView: View {
    @ObservedObject var icons: MenuBarListModel
    let onPress: (MenuBarEntry) -> Void
    let onEdit: () -> Void

    var body: some View {
        let m = IslandListLayout.self
        let pins = icons.pinnedRow
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "pin.fill").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(45))
                Text("Закреплённые значки")
                Spacer(minLength: 6)
                Button("Изменить", action: onEdit)
                    .buttonStyle(QuietButtonStyle(compact: true))
                    .help("Открыть настройку значков строки меню")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Look.muted)
            .frame(height: m.pinsHeader)
            .accessibilityAddTraits(.isHeader)
            // Нажатый значок не открылся: причина — сверху: под плитками её скрыла бы прокрутка вкладки.
            if let message = icons.message {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(red: 1, green: 0.7, blue: 0.25))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, m.messageGap)
            }
            // Два столбца равной ширины; у нечётного последнего значка справа пусто.
            VStack(spacing: m.tileGap) {
                ForEach(Array(stride(from: 0, to: pins.count, by: 2)), id: \.self) { index in
                    HStack(spacing: m.tileGap) {
                        ForEach(pins[index..<min(index + 2, pins.count)]) { entry in
                            PinTile(entry: entry, image: icons.icons[entry.bundleId]) { onPress(entry) }
                        }
                        if index + 1 == pins.count { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                    }
                }
            }
            .padding(.top, m.pinsHeaderGap)
        }
    }
}

private struct PinTile: View {
    let entry: MenuBarEntry
    let image: NSImage?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                icon.frame(width: 18, height: 18)
                Text(entry.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(2)
                    .minimumScaleFactor(0.9)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: IslandListLayout.tileHeight)
            .foregroundStyle(Color(white: hovering ? 0.97 : 0.86))
            .background(RoundedRectangle(cornerRadius: 11).fill(Color.white.opacity(hovering ? 0.14 : 0.06)))
            // Значок, который система сейчас не показывает (под вырезом), виден приглушённым: нажатие объяснит почему.
            .opacity(entry.visibility == .underNotch ? 0.55 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(hint)
        .accessibilityLabel(entry.title)
        .accessibilityHint("Открыть меню этого значка в строке меню")
    }

    @ViewBuilder private var icon: some View {
        if let image {
            Image(nsImage: image).resizable().interpolation(.high)
        } else {
            Text(String(entry.title.prefix(1))).font(.system(size: 12, weight: .semibold))
        }
    }

    private var hint: String {
        switch entry.visibility {
        case .pushedOff: return "«\(entry.title)» сейчас спрятан: значки вернутся, и откроется его меню"
        case .underNotch: return "«\(entry.title)» не помещается в строке меню справа от выреза"
        case .visible: return "Открыть меню «\(entry.title)» в строке меню"
        }
    }
}
