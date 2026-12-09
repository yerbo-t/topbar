import AppKit
import SwiftUI
import TopbarCore

/// Команда карточки по строкам экрана. Перед настоящей строкой команды стоит её номер (у правки файла — знак «-» или «+»),
/// у перенесённого хвоста поле пустое: так перенос не спутать с новой строкой. У текста в одну строку поля нет.
struct CodeBlock {
    struct Row: Identifiable {
        let id: Int
        /// Номер или знак настоящей строки; пусто — хвост предыдущей.
        let marker: String
        let text: String
        let color: Color
        /// Перенесённый хвост предыдущей строки, а не начало новой.
        let isContinuation: Bool
    }

    static let numberGap: CGFloat = 10

    let rows: [Row]
    /// Ширина поля слева от текста (0 — поля нет).
    let gutter: CGFloat
    /// Правка файла: в поле стоит знак строки её же цветом, а не бледный номер.
    let isDiff: Bool

    /// Сколько строк команды начинается ниже строки экрана `row`. Виден не весь хвост последней строки — это тоже «ещё одна».
    func linesBelow(row: Int) -> Int {
        guard row < rows.count else { return 0 }
        return max(1, rows[row...].filter { !$0.isContinuation }.count)
    }

    @MainActor init(_ request: PermissionRequest) {
        let font = CardMetrics.codeFont
        func measure(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        let lines = request.detail.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let isDiff = request.toolName == "Edit" || request.toolName == "MultiEdit"
        let gutter: CGFloat = isDiff ? measure("- ") : lines.count > 1 ? measure("\(lines.count)") + Self.numberGap : 0
        let width = CardMetrics.inner - 2 * CardMetrics.codePad - gutter
        var rows: [Row] = []
        for (index, line) in lines.enumerated() {
            var marker = gutter > 0 ? "\(index + 1)" : ""
            var body = line
            var color = Look.code
            if isDiff {
                let isSigned = line.hasPrefix("- ") || line.hasPrefix("+ ")
                marker = isSigned ? String(line.prefix(1)) : ""
                body = isSigned ? String(line.dropFirst(2)) : line
                color = line.hasPrefix("- ") ? Look.removed : line.hasPrefix("+ ") ? Look.added : Look.muted
            }
            for (part, text) in LineWrap.rows(body, width: width, measure: measure).enumerated() {
                rows.append(Row(id: rows.count, marker: part == 0 ? marker : "", text: text, color: color, isContinuation: part > 0))
            }
        }
        self.rows = rows
        self.gutter = gutter
        self.isDiff = isDiff
    }
}

/// Ящик с командой. Высоту ему задаёт карточка: под всю команду, а если команда выше отведённого места — она прокручивается,
/// и внизу написано, сколько строк ещё не видно.
struct CodeBlockView: View {
    let block: CodeBlock
    @State private var scrolled: CGFloat = 0

    var body: some View {
        GeometryReader { box in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(block.rows) { row in
                        HStack(spacing: 0) {
                            if block.gutter > 0 { marker(row) }
                            // Строка уже разложена по ширине: тексту нельзя ни переносить её, ни обрезать многоточием.
                            Text(row.text).foregroundStyle(row.color).fixedSize()
                        }
                        .frame(height: CardMetrics.codeLine)
                    }
                }
                .font(Font(CardMetrics.codeFont))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .background(ScrollOffsetReader { scrolled = $0 })
            }
            .overlay(alignment: .bottom) {
                more(block.linesBelow(row: Int(((scrolled + box.size.height) / CardMetrics.codeLine).rounded())))
            }
        }
        .padding(CardMetrics.codePad)
        .background(RoundedRectangle(cornerRadius: 12).fill(Look.codeFill))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Look.codeLine))
    }

    @ViewBuilder private func marker(_ row: CodeBlock.Row) -> some View {
        if block.isDiff {
            Text(row.marker).foregroundStyle(row.color).frame(width: block.gutter, alignment: .leading)
        } else {
            Text(row.marker).foregroundStyle(Look.muted.opacity(0.55))
                .frame(width: block.gutter - CodeBlock.numberGap, alignment: .trailing)
                .padding(.trailing, CodeBlock.numberGap)
                .accessibilityHidden(true)
        }
    }

    /// Подпись «ещё N строк» поверх нижнего края: без неё обрезанная команда выглядит как целая.
    @ViewBuilder private func more(_ hidden: Int) -> some View {
        if hidden > 0 {
            HStack(spacing: 4) {
                Spacer()
                Text("ещё \(hidden) \(Self.plural(hidden))")
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(Look.muted)
            .padding(.top, 16)
            .background(LinearGradient(colors: [Look.codeFill.opacity(0), Look.codeFill], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.55)))
            .allowsHitTesting(false)
        }
    }

    private static func plural(_ n: Int) -> String {
        let r10 = n % 10, r100 = n % 100
        if r10 == 1 && r100 != 11 { return "строка" }
        if (2...4).contains(r10) && !(12...14).contains(r100) { return "строки" }
        return "строк"
    }
}

/// Насколько прокручено содержимое. SwiftUI до macOS 15 этого не сообщает (рамка содержимого при прокрутке не пересчитывается),
/// поэтому положение берётся у самой области прокрутки, внутри которой лежит этот вид.
private struct ScrollOffsetReader: NSViewRepresentable {
    let onChange: (CGFloat) -> Void

    func makeNSView(context: Context) -> Probe { Probe(onChange: onChange) }
    func updateNSView(_ view: Probe, context: Context) { view.onChange = onChange }

    final class Probe: NSView {
        var onChange: (CGFloat) -> Void
        private var observer: NSObjectProtocol?

        init(onChange: @escaping (CGFloat) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        deinit { stopObserving() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            guard let clip = enclosingScrollView?.contentView else { return }
            clip.postsBoundsChangedNotifications = true
            observer = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onChange(clip.bounds.minY) }
            }
        }

        private func stopObserving() {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
        }
    }
}
