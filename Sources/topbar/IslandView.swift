import AppKit
import SwiftUI
import TopbarCore

extension SessionStatus {
    var color: Color {
        switch self {
        case .waitingPermission: return Color(red: 1.0, green: 0.70, blue: 0.25)
        case .working: return Color(red: 0.35, green: 0.65, blue: 1.0)
        case .done: return Color(red: 0.27, green: 0.78, blue: 0.47)
        case .idle: return Color(white: 0.58)
        }
    }

    var label: String {
        switch self {
        case .waitingPermission: return "ждёт разрешения"
        case .working: return "работает"
        case .done: return "готово"
        case .idle: return "простаивает"
        }
    }
}

/// Точка статуса. Мигание «ждёт» рисует Core Animation в отдельном процессе системы: анимация на SwiftUI
/// держала бы приложение на ~3% процессора всё время ожидания.
struct StatusDot: View {
    let status: SessionStatus

    var body: some View {
        Group {
            if status == .waitingPermission {
                PulsingDot(color: NSColor(status.color))
            } else {
                Circle().fill(status.color)
            }
        }
        .frame(width: 8, height: 8)
        .accessibilityHidden(true)
    }
}

struct PulsingDot: NSViewRepresentable {
    let color: NSColor

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 8, height: 8))
        view.wantsLayer = true
        view.layer?.cornerRadius = 4
        view.layer?.backgroundColor = color.cgColor
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1.0
            pulse.toValue = 0.35
            pulse.duration = 0.8
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            view.layer?.add(pulse, forKey: "pulse")
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

struct IslandView: View {
    @ObservedObject var model: IslandViewModel

    var body: some View {
        let outline = IslandOutline(figure: model.figure)
        ZStack(alignment: .topLeading) {
            outline.fill(Color.black)
            if model.mode != .collapsed {
                // Тонкая кромка только по бокам и снизу: сверху остров должен сливаться с вырезом. Линия вдвое толще видимой:
                // наружную половину срезает сама фигура.
                outline.stroke(LinearGradient(colors: [.clear, .white.opacity(0.10)], startPoint: .top, endPoint: .bottom), lineWidth: 2)
            }
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipShape(outline)
        .foregroundStyle(.white)
    }

    @ViewBuilder private var content: some View {
        switch model.mode {
        case .hidden: EmptyView()
        case .collapsed: placed(CollapsedView(model: model), appears: .easeOut(duration: 0.16).delay(0.18), leaves: 0.08)
        case .list: placed(ListView(model: model), appears: .easeOut(duration: 0.18), leaves: 0.14)
        case .card:
            if let card = model.presenter.currentCard {
                placed(CardView(model: model, card: card), appears: .easeOut(duration: 0.18), leaves: 0.14).id(model.mode)
            }
        }
    }

    /// Раскрытое содержимое гаснет раньше, чем фигура его срежет, а слова в ушах проступают, когда остров почти встал
    /// на место: иначе при сворачивании список и слова видны друг поверх друга.
    private func placed(_ view: some View, appears: Animation, leaves: Double) -> some View {
        view
            .frame(width: model.size.width, height: model.size.height, alignment: .top)
            .offset(x: model.contentX, y: model.topInset)
            // Уходящий вид SwiftUI без явного порядка кладёт под остальные, то есть под чёрную фигуру: список пропадал сразу,
            // и сворачивалась пустая чёрная панель.
            .zIndex(1)
            .transition(Look.reduceMotion ? .identity : .asymmetric(insertion: .opacity.animation(appears),
                                                                   removal: .opacity.animation(.easeOut(duration: leaves))))
    }
}

struct CollapsedView: View {
    @ObservedObject var model: IslandViewModel

    var body: some View {
        let ears = model.ears
        let notchW = model.geometry?.notchWidth ?? 200
        let mediaOnly = model.presenter.mediaActive && model.presenter.summaryChips.isEmpty
        let awakeOnly = model.presenter.isKeepingAwake && !model.presenter.mediaActive && model.presenter.summaryChips.isEmpty
        HStack(spacing: 0) {
            if awakeOnly {
                awakeSign.frame(width: ears.leftWidth).clipped()
                Spacer().frame(width: notchW)
                // Слева меню приложения вплотную к вырезу — знак справа; иначе справа пустая «крышка».
                awakeSign.opacity(ears.leftWidth == 0 ? 1 : 0).frame(width: ears.rightWidth).clipped()
            } else if mediaOnly, ears.leftWidth == 0 {
                // Меню приложения вплотную к вырезу: обложка справа, слева ничего не накрываем.
                Spacer().frame(width: notchW)
                ArtworkView(image: model.artwork, size: 18, radius: 5).frame(width: ears.rightWidth)
            } else if mediaOnly {
                ArtworkView(image: model.artwork, size: 20, radius: 5).frame(width: ears.leftWidth)
                Spacer().frame(width: notchW)
                EqualizerView(playing: model.nowPlaying?.playing ?? false).frame(width: 14, height: 12)
                    .frame(width: ears.rightWidth).clipped()
            } else {
                // Слова прижаты к внешним краям ушей с одинаковым отступом: уши одной ширины, а слова разной длины, и прижатые
                // к вырезу они стояли криво относительно чёрной фигуры (слева отступ втрое больше, чем справа).
                ear(ears.left, style: ears.style, alignment: .leading, width: ears.leftWidth)
                Spacer().frame(width: notchW)
                rightEar(ears)
            }
        }
        .frame(height: model.geometry?.notchHeight ?? 32)
        .contentShape(Rectangle())
        .onTapGesture { model.toggleList() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(awakeOnly ? "Mac не уснёт с закрытой крышкой"
                            : model.presenter.summaryText.isEmpty ? (model.nowPlaying?.title ?? "Сессии Claude Code") : model.presenter.summaryText)
        .accessibilityAddTraits(.isButton)
    }

    private var awakeSign: some View {
        Image(systemName: Look.awakeSymbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Look.awake)
    }

    /// Правое ухо: пункты сводки и, если играет музыка, а слева уже слова, обложка трека (на паузе приглушена).
    @ViewBuilder private func rightEar(_ ears: EarLayout) -> some View {
        let playing = model.nowPlaying?.playing ?? false
        if !ears.showsMedia {
            ear(ears.right, style: ears.style, alignment: .trailing, width: ears.rightWidth)
        } else if ears.right.isEmpty {
            ArtworkView(image: model.artwork, size: 18, radius: 5).opacity(playing ? 1 : 0.55)
                .frame(width: ears.rightWidth)
        } else {
            HStack(spacing: 0) {
                ear(ears.right, style: ears.style, alignment: .trailing, width: ears.rightWidth - EarLayout.mediaSlot)
                ArtworkView(image: model.artwork, size: 18, radius: 5).opacity(playing ? 1 : 0.55)
                    .frame(width: EarLayout.mediaSlot, alignment: .leading)
            }
            .frame(width: ears.rightWidth)
        }
    }

    private func ear(_ chips: [SummaryChip], style: EarStyle, alignment: Alignment, width: CGFloat) -> some View {
        HStack(spacing: style == .dots ? 6 : 10) {
            ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                HStack(spacing: style == .full ? 6 : 4) {
                    StatusDot(status: chip.status)
                    switch style {
                    case .full: Text(chip.text).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    case .compact, .merged: Text("\(chip.count)").font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    case .dots: EmptyView()
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .fixedSize()
        .frame(width: width, alignment: alignment)
        .clipped()
    }
}

struct ListView: View {
    @ObservedObject var model: IslandViewModel

    var body: some View {
        let m = IslandListLayout.self
        let layout = model.listLayout
        HStack(alignment: .top, spacing: m.gap) {
            if layout.hasSide { SidePanelView(model: model, showsCollapse: !layout.hasList).riseIn(0) }
            if layout.hasList {
                // Лимиты и шапка стоят над прокруткой: сводка и «Свернуть» видны всегда.
                VStack(spacing: 0) {
                    if let usage = model.usage { UsageRow(usage: usage) }
                    header
                    if layout.scrolls {
                        ScrollView(.vertical, showsIndicators: false) { projects }
                    } else {
                        projects
                    }
                }
                .frame(width: m.listWidth, height: layout.listViewport, alignment: .top)
            }
        }
        .padding(.horizontal, m.pad).padding(.top, m.pad).padding(.bottom, m.bottomPad)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ForEach(Array(model.presenter.listSummaryChips.enumerated()), id: \.offset) { _, chip in
                HStack(spacing: 6) {
                    StatusDot(status: chip.status)
                    Text(chip.text).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            // Со всеми четырьмя статусами шапка впритык: уступают слова сводки, а не подписи кнопок.
            HStack(spacing: 6) {
                AwakeButton(model: model)
                Button("Свернуть") { model.collapse() }.buttonStyle(QuietButtonStyle(compact: true))
            }
            .fixedSize()
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Color(white: 0.85))
        .padding(.leading, 14).padding(.trailing, 8).padding(.bottom, 4)
        .frame(height: IslandListLayout.headerHeight)
    }

    private var projects: some View {
        VStack(spacing: IslandListLayout.groupGap) {
            ForEach(Array(model.groups.enumerated()), id: \.element.id) { index, group in
                ProjectBlock(group: group, onOpen: { model.rowTapped($0) }, onClose: { model.close($0) }).riseIn(index + 1)
            }
        }
    }
}

/// Переключатель «не спать с закрытой крышкой»: стоит рядом со «Свернуть», где бы та ни была.
struct AwakeButton: View {
    @ObservedObject var model: IslandViewModel

    var body: some View {
        let isOn = model.presenter.isKeepingAwake
        Button { model.setKeepingAwake(!isOn) } label: {
            HStack(spacing: 4) {
                Image(systemName: Look.awakeSymbol)
                Text("Не спать")
            }
        }
        .buttonStyle(QuietButtonStyle(compact: true, isOn: isOn))
        .help(isOn ? "Mac не уснёт с закрытой крышкой. Нажмите, чтобы выключить" : "Не засыпать, когда крышка закрыта")
        .accessibilityLabel("Не спать с закрытой крышкой")
        .accessibilityValue(isOn ? "включено" : "выключено")
    }
}

/// Сессии одного проекта: имя проекта слева один раз, на высоте первой строки, справа строки сессий.
struct ProjectBlock: View {
    static let gutter: CGFloat = 116
    let group: ProjectGroup
    let onOpen: (Session) -> Void
    let onClose: (Session) -> Void

    var body: some View {
        let first = group.sessions.first.map(\.isLarge) == true ? IslandListLayout.largeRow : IslandListLayout.compactRow
        HStack(alignment: .top, spacing: 0) {
            Text(group.project)
                .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color(white: 0.8)).lineLimit(1)
                .padding(.leading, 14).padding(.trailing, 6)
                .frame(width: Self.gutter, height: first, alignment: .leading)
                .help(group.root)
            VStack(spacing: 0) {
                ForEach(group.sessions) { row in
                    SessionRow(row: row, onOpen: { onOpen(row.session) }, onClose: { onClose(row.session) })
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.04)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Проект \(group.project)")
    }
}

struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 14).fill(configuration.isPressed ? Color(white: 0.16) : Color.clear))
            .contentShape(Rectangle())
    }
}

/// Строка сессии: нажатие ведёт к сессии. Под курсором вместо точки статуса — крест: первое нажатие спрашивает «Закрыть?»,
/// второе закрывает; увёл курсор — вопрос снимается. Крест лежит поверх строки, а не внутри её кнопки: вложенная кнопка
/// делила бы нажатие со строкой.
struct SessionRow: View {
    let row: GroupedSession
    let onOpen: () -> Void
    let onClose: () -> Void
    @State private var hovering = false
    @State private var isArmed = false

    var body: some View {
        Button(action: onOpen) { RowView(row: row, hovering: hovering, isArmed: isArmed) }
            .buttonStyle(RowButtonStyle())
            .overlay(alignment: .leading) {
                if hovering {
                    Button { if isArmed { onClose() } else { isArmed = true } } label: { closeLabel }
                        .buttonStyle(.plain)
                        .padding(.leading, RowView.leading - 7)
                        .accessibilityLabel(isArmed ? "Подтвердить: закрыть сессию" : "Закрыть сессию")
                }
            }
            .onHover { inside in
                hovering = inside
                if !inside { isArmed = false }
            }
    }

    @ViewBuilder private var closeLabel: some View {
        if isArmed {
            Text("Закрыть?")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: RowView.armedSlot + 4, height: 22)
                .background(Capsule().fill(Color.red.opacity(0.85)))
        } else {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(Look.muted)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
    }
}

struct RowView: View {
    /// Место под «Закрыть?» вместо точки статуса: подпись не наезжает на имя сессии.
    static let armedSlot: CGFloat = 70
    static let leading: CGFloat = 12
    let row: GroupedSession
    let hovering: Bool
    let isArmed: Bool

    private var session: Session { row.session }

    var body: some View {
        HStack(spacing: row.isLarge ? 12 : 10) {
            if isArmed {
                Color.clear.frame(width: Self.armedSlot, height: 8)
            } else {
                StatusDot(status: session.status).opacity(hovering ? 0 : 1)
            }
            if row.isLarge {
                twoLines
                Spacer(minLength: 8)
            } else {
                oneLine
            }
            Text(statusWord)
                .font(.system(size: 11.5))
                .foregroundStyle(session.status == .idle ? Look.muted : session.status.color)
                .lineLimit(1).fixedSize()
        }
        .padding(.leading, Self.leading).padding(.trailing, 14)
        .frame(height: row.isLarge ? IslandListLayout.largeRow : IslandListLayout.compactRow)
        // Строке, которой нужно внимание (ждёт разрешения), — заметная подсветка, остальным — только под курсором.
        .background(RoundedRectangle(cornerRadius: row.isLarge ? 14 : 11)
            .fill(session.status == .waitingPermission ? Look.hot : (hovering ? Color.white.opacity(0.05) : .clear)))
        .accessibilityElement(children: .combine)
    }

    /// Сессии нужен владелец: крупно имя, рядом ветка, ниже — что она делает или о чём спрашивает.
    private var twoLines: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(row.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                if let branch = row.branch {
                    Text(branch).font(.system(size: 12)).foregroundStyle(Look.muted).lineLimit(1).fixedSize()
                }
            }
            Text(row.detail).font(.system(size: 11.5)).foregroundStyle(Look.muted).lineLimit(1)
        }
    }

    /// Работает или простаивает: всё в одну линию, имя не шире половины строки. Ветка видна целиком, действие занимает
    /// остаток; когда ему остаётся меньше слова, остаётся одна ветка.
    @ViewBuilder private var oneLine: some View {
        Text(row.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            .frame(maxWidth: 210, alignment: .leading).fixedSize(horizontal: true, vertical: false)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                if let branch = row.branch { branchText(branch).fixedSize() }
                Text(row.detail).font(.system(size: 11.5)).foregroundStyle(Color(white: 0.58)).lineLimit(1)
                    .frame(minWidth: 0, idealWidth: row.detail.isEmpty ? 0 : 70, maxWidth: .infinity, alignment: .leading)
            }
            branchText(row.branch ?? "")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func branchText(_ branch: String) -> some View {
        Text(branch).font(.system(size: 12)).foregroundStyle(Look.muted).lineLimit(1)
    }

    /// Статус словами; когда сессия ждёт ответа на вопрос Claude, а не разрешения, так и сказано.
    private var statusWord: String {
        if session.status == .waitingPermission, session.queue.first?.toolName == PermissionPolicy.questionTool { return "ждёт ответа" }
        return session.status.label
    }
}

/// Размеры карточки разрешения: по ним и рисуется вид, и считается высота острова.
enum CardMetrics {
    static let width: CGFloat = 480
    static let hPad: CGFloat = 20
    static var inner: CGFloat { width - 2 * hPad }
    static let top: CGFloat = 8
    static let titleLine: CGFloat = 17
    static let contextLine: CGFloat = 16
    static let afterHeader: CGFloat = 14
    static let questionLine: CGFloat = 17
    static let purposeGap: CGFloat = 3
    static let purposeLine: CGFloat = 15
    static let beforeCode: CGFloat = 10
    static let codePad: CGFloat = 10
    static let codeLine: CGFloat = 16
    static let beforeActions: CGFloat = 14
    static let actions: CGFloat = 34
    static let bottom: CGFloat = 16
    /// Ящик команды растёт под всю команду, пока карточка не выше этой доли экрана; дальше команда прокручивается.
    static let screenShare: CGFloat = 0.6
    static let minCodeRows = 10

    static let questionFont = NSFont.systemFont(ofSize: 13.5, weight: .medium)
    static let purposeFont = NSFont.systemFont(ofSize: 12)
    static let codeFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

    /// Сколько строк займёт текст в ширину карточки (не больше `limit`).
    static func lines(_ text: String, font: NSFont, limit: Int) -> Int {
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        return min(limit, max(1, Int(ceil(width / inner))))
    }
}

/// Тихая кнопка (третий уровень после «Разрешить» и «Отклонить»): мягкая подложка видна всегда, чтобы было понятно,
/// что это кнопка, а не подпись; под курсором светлеет.
struct QuietButtonStyle: ButtonStyle {
    /// Ниже и мельче — для подвала списка.
    var compact = false
    /// Переключатель включён: подпись и подложка цвета режима.
    var isOn = false

    func makeBody(configuration: Configuration) -> some View { QuietButton(configuration: configuration, compact: compact, isOn: isOn) }

    private struct QuietButton: View {
        let configuration: ButtonStyleConfiguration
        let compact: Bool
        let isOn: Bool
        @State private var hovering = false

        var body: some View {
            let pressed = configuration.isPressed
            configuration.label
                .font(.system(size: compact ? 11 : 12, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, compact ? 8 : 9).padding(.vertical, compact ? 5 : 10)
                .foregroundStyle(isOn ? Look.awake : Color(white: hovering || pressed ? 0.95 : 0.74))
                .background(RoundedRectangle(cornerRadius: 11).fill((isOn ? Look.awake : .white).opacity(pressed ? 0.15 : hovering ? 0.10 : 0.055)))
                .contentShape(RoundedRectangle(cornerRadius: 11))
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.15), value: hovering)
        }
    }
}

struct CardView: View {
    @ObservedObject var model: IslandViewModel
    /// Своя, а не текущая из модели: после ответа текущей уже нет, а этой ещё надо погаснуть.
    let card: (request: PermissionRequest, session: Session)

    var body: some View {
        // Гаснущая карточка нажатий не принимает: её кнопка ответила бы уже на следующий запрос.
        cardBody.allowsHitTesting(model.presenter.currentCardId == card.request.requestId)
    }

    @ViewBuilder private var cardBody: some View {
        if let questions = card.request.questions {
            questionBody(card, questions: questions)
        } else {
            let label = model.label(for: card.session)
            VStack(alignment: .leading, spacing: 0) {
                Spacer().frame(height: (model.geometry?.notchHeight ?? 32) + CardMetrics.top)
                header(label, card)
                Spacer().frame(height: CardMetrics.afterHeader)
                // Что именно разрешается — словами; под этим пояснение, которое Claude сам написал к запросу.
                Text(card.request.question)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(Color(white: 0.94))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let purpose = card.request.purpose {
                    Text(purpose)
                        .font(.system(size: 12))
                        .foregroundStyle(Look.muted)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, CardMetrics.purposeGap)
                }
                Spacer().frame(height: CardMetrics.beforeCode)
                CodeBlockView(block: model.codeBlock(for: card.request))
                Spacer().frame(height: CardMetrics.beforeActions)
                // Как в диалогах macOS: справа ответ, слева действия «не сейчас». Не влезает имя приложения — короче.
                ViewThatFits(in: .horizontal) {
                    actions(card.session, open: card.session.hostApp.map { "Открыть в \($0)" } ?? "Открыть сессию")
                    actions(card.session, open: "Открыть")
                }
                .frame(height: CardMetrics.actions)
            }
            .padding(.horizontal, CardMetrics.hPad)
            .padding(.bottom, CardMetrics.bottom)
            .riseIn(0)
        }
    }

    /// Шапка: крупно имя сессии, под ним проект · ветка · приложение; справа — очередь и субагент, если есть.
    func header(_ label: SessionLabel, _ card: (request: PermissionRequest, session: Session)) -> some View {
        let context = (label.context + [card.session.hostApp].compactMap { $0 }).joined(separator: " · ")
        let total = model.presenter.queuedBehindCurrent + 1
        return HStack(alignment: .top, spacing: 10) {
            StatusDot(status: .waitingPermission).padding(.top, 5)
            VStack(alignment: .leading, spacing: 0) {
                Text(label.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    .frame(height: CardMetrics.titleLine)
                if !context.isEmpty {
                    Text(context).font(.system(size: 11.5)).foregroundStyle(Look.muted).lineLimit(1)
                        .frame(height: CardMetrics.contextLine)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                if total > 1 {
                    Text("1 из \(total)").font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Look.muted)
                        .frame(height: CardMetrics.titleLine)
                        .accessibilityLabel("Запрос 1 из \(total)")
                }
                if let agent = card.request.agentType {
                    Text("субагент \(agent)").font(.system(size: 11.5)).foregroundStyle(Look.muted).lineLimit(1)
                        .frame(height: CardMetrics.contextLine)
                }
            }
        }
    }

    private func actions(_ session: Session, open: String) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Button(open) { model.jump(to: session) }
                    .buttonStyle(QuietButtonStyle())
                    .help("Перейти к сессии и ответить там")
                Button("Позже") { model.dismissCard() }
                    .buttonStyle(QuietButtonStyle())
                    .help("Убрать карточку: запрос подождёт ответа в терминале")
            }
            Spacer(minLength: 10)
            HStack(spacing: 8) {
                Button("Отклонить") { model.decide(allow: false) }
                    .buttonStyle(PillButtonStyle(kind: .neutral)).fixedSize()
                Button("Разрешить") { model.decide(allow: true) }
                    .buttonStyle(PillButtonStyle(kind: .allow)).fixedSize()
            }
        }
    }
}
