import SwiftUI
import TopbarCore

/// Окошко по щелчку на значок: время для таймера или приложения группы.
struct TileChoices: View {
    @ObservedObject var model: TileModel
    /// Просьба к topbar.
    let ask: (TileAction) -> Void
    /// Аргумент — вернуть ли вперёд прежнюю программу: после выбора приложения впереди должно быть оно.
    let close: (_ returningFocus: Bool) -> Void
    private static let minutes = [1, 5, 10, 15, 25, 30, 45, 60]

    var body: some View {
        Group {
            switch model.config.kind {
            case .timer: timer
            case .group: apps
            case .profile: profiles
            case .claude: sessions
            case .limits: limits
            case .music: music
            case .events: events
            case .weather: weather
            case .command: command
            }
        }
        .padding(14)
        .background(.regularMaterial)
    }

    private var timer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.timer.state == .idle ? "Таймер" : model.timer.state == .finished ? "Время вышло" : model.timer.text(now: model.now))
                .font(.system(size: 20, weight: .semibold)).monospacedDigit()
            ForEach([Self.minutes.prefix(4), Self.minutes.suffix(4)], id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { minutes in
                        Button("\(minutes)") { model.start(minutes: minutes); close(true) }.frame(maxWidth: .infinity)
                            .accessibilityLabel("Запустить на \(minutes) мин")
                    }
                }
            }
            Button("Секундомер") { model.startStopwatch(); close(true) }
            if model.timer.state != .idle {
                HStack {
                    if model.timer.state != .finished {
                        Button(model.timer.isPaused ? "Продолжить" : "Пауза") { model.togglePause() }
                    }
                    Button("Сбросить") { model.reset() }
                }
            }
        }
        .controlSize(.large)
        .frame(width: 220)
    }

    private var profiles: some View {
        VStack(alignment: .leading, spacing: 2) {
            heading("Профиль")
            ForEach(model.state.profiles, id: \.id) { profile in
                TileRow(isOn: profile.id == model.state.activeProfileId) { close(true); ask(.selectProfile(id: profile.id)) } label: {
                    Circle().fill(Self.color(profile.color)).frame(width: 12, height: 12)
                    Text(profile.name)
                }
            }
            Divider().padding(.vertical, 4)
            TileRow(isOn: false) { close(false); ask(.configure) } label: {
                Image(systemName: "slider.horizontal.3").frame(width: 12)
                Text("Настроить…")
            }
        }
        .frame(width: 230)
    }

    private var sessions: some View {
        VStack(alignment: .leading, spacing: 2) {
            heading("Сессии Claude")
            if model.state.sessions.isEmpty { Text("Сейчас ни одной.").foregroundStyle(.secondary).padding(.horizontal, 8) }
            ForEach(model.state.sessions.prefix(10), id: \.id) { session in
                TileRow(isOn: false) { close(false); ask(.openSession(id: session.id)) } label: {
                    Circle().fill(Self.color(session.state)).frame(width: 9, height: 9)
                    Text(session.title).lineLimit(1)
                    Spacer(minLength: 12)
                    Text(session.note).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize()
                }
            }
        }
        .frame(width: 320)
    }

    struct LimitLine: Identifiable {
        let title: String, used: String, reset: String, part: Double, level: ClaudeUsage.Level
        var id: String { title }
    }

    static func limitLines(_ usage: ClaudeUsage?, now: Double) -> [LimitLine] {
        [("5 часов", usage?.fiveHour), ("Неделя", usage?.sevenDay)].compactMap { title, window in
            window.map { LimitLine(title: title, used: $0.percentText, reset: $0.resetText(now: now), part: min(1, $0.used / 100), level: $0.level) }
        }
    }

    private var limits: some View {
        let lines = Self.limitLines(model.state.limits, now: Date().timeIntervalSince1970)
        return VStack(alignment: .leading, spacing: 10) {
            heading("Лимиты Claude")
            if lines.isEmpty { Text("Пока неизвестны: их присылает Claude Code.").foregroundStyle(.secondary).padding(.horizontal, 8) }
            ForEach(lines) { line in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(line.title)
                        Spacer()
                        Text(line.used).monospacedDigit().fontWeight(.semibold)
                    }
                    Capsule().fill(.quaternary).frame(height: 6).overlay(alignment: .leading) {
                        GeometryReader { area in Capsule().fill(Self.color(line.level)).frame(width: max(6, area.size.width * line.part)) }
                    }
                    Text(line.reset).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
            }
        }
        .frame(width: 250)
    }

    @ViewBuilder private var music: some View {
        if let music = model.state.music {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    if let cover = model.artwork {
                        Image(nsImage: cover).resizable().scaledToFill().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(music.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                        if let artist = music.artist { Text(artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 26) {
                    key("backward.fill", "Предыдущий", .musicPrevious)
                    key(music.isPlaying ? "pause.fill" : "play.fill", music.isPlaying ? "Пауза" : "Играть", .musicToggle)
                    key("forward.fill", "Следующий", .musicNext)
                }
            }
            .frame(width: 250)
        } else {
            Text("Сейчас ничего не играет.").foregroundStyle(.secondary).frame(width: 220)
        }
    }

    /// Неделя по дням. Высота считается один раз, поэтому событий не больше десяти и без ленивых списков.
    private var events: some View {
        let now = Date()
        let agenda = model.state.agenda
        let days = DockAgenda.days(Array(DockAgenda.upcoming(agenda?.events ?? [], now: now).prefix(10)), now: now, calendar: .current, locale: Self.locale)
        return VStack(alignment: .leading, spacing: 10) {
            heading("Календарь")
            if agenda?.access != .granted {
                Text(agenda?.access == .denied ? "Доступ к календарю закрыт. Открой его в настройках macOS." : "Нужен доступ к календарю.")
                    .foregroundStyle(.secondary).padding(.horizontal, 8).fixedSize(horizontal: false, vertical: true)
                Button(agenda?.access == .denied ? "Открыть настройки" : "Дать доступ") { close(false); ask(.askCalendar) }.padding(.horizontal, 8)
            } else if days.isEmpty {
                Text("На этой неделе событий нет.").foregroundStyle(.secondary).padding(.horizontal, 8)
            }
            ForEach(days) { day in
                VStack(alignment: .leading, spacing: 6) {
                    Text(day.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach(day.events) { event in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2).fill(Self.color(event.color ?? "#8e8e93")).frame(width: 3, height: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                                Text(DockAgenda.when(event, now: now, calendar: .current, locale: Self.locale)).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
            TileRow(isOn: false) { close(false); TileModel.openCalendar() } label: {
                Image(systemName: "calendar").frame(width: 12)
                Text("Открыть Календарь")
            }
        }
        .frame(width: 270)
    }

    @ViewBuilder private var weather: some View {
        if let weather = model.state.weather {
            let now = Date().timeIntervalSince1970
            VStack(alignment: .leading, spacing: 10) {
                heading(weather.city)
                if let report = weather.report {
                    let condition = WeatherCondition(code: report.code, isDay: report.isDay)
                    HStack(spacing: 12) {
                        Image(systemName: condition.symbol).symbolRenderingMode(.multicolor).font(.system(size: 34))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(WeatherReport.degrees(report.temperature)).font(.system(size: 26, weight: .semibold)).monospacedDigit()
                            Text(condition.text).font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("ощущается \(WeatherReport.degrees(report.feelsLike))")
                            Text("влажность \(report.humidity)%")
                        }
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    HStack(spacing: 0) {
                        ForEach(report.hours(after: now, count: 6), id: \.time) { hour in
                            VStack(spacing: 4) {
                                Text(Self.clock(hour.time, offset: report.utcOffset)).font(.system(size: 11)).foregroundStyle(.secondary)
                                Image(systemName: WeatherCondition(code: hour.code, isDay: hour.isDay).symbol).symbolRenderingMode(.multicolor)
                                Text(WeatherReport.degrees(hour.temperature)).font(.system(size: 12)).monospacedDigit()
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    Divider()
                    ForEach(report.days, id: \.time) { day in
                        HStack {
                            Text(Self.weekday(day.time, offset: report.utcOffset)).frame(width: 34, alignment: .leading)
                            Image(systemName: WeatherCondition(code: day.code, isDay: true).symbol).symbolRenderingMode(.multicolor).frame(width: 24)
                            Spacer()
                            Text("\(WeatherReport.degrees(day.low))  \(WeatherReport.degrees(day.high))").monospacedDigit()
                        }
                        .font(.system(size: 12)).padding(.horizontal, 8)
                    }
                } else {
                    Text(weather.isFailing ? "Нет связи со службой погоды." : "Прогноз загружается.").foregroundStyle(.secondary).padding(.horizontal, 8)
                }
                TileRow(isOn: false) { close(false); ask(.chooseCity) } label: {
                    Image(systemName: "mappin.and.ellipse").frame(width: 12)
                    Text("Другой город…")
                }
            }
            .frame(width: 290)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                heading("Погода")
                Text("Город выбирается в настройках Dock.").foregroundStyle(.secondary).padding(.horizontal, 8)
                TileRow(isOn: false) { close(false); ask(.chooseCity) } label: {
                    Image(systemName: "mappin.and.ellipse").frame(width: 12)
                    Text("Выбрать город…")
                }
            }
            .frame(width: 240)
        }
    }

    /// Ответ команды целиком, по строке: длинная обрезается, а не переносится, чтобы окошко не росло без конца.
    private var command: some View {
        let result = model.command
        return VStack(alignment: .leading, spacing: 10) {
            heading(model.config.name)
            if let lines = result?.lines, !lines.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line.isEmpty ? " " : line).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.tail)
                    }
                }
                .textSelection(.enabled)
                .opacity(result?.failure == nil ? 1 : 0.55)
                .padding(.horizontal, 8)
            } else if result?.failure == nil {
                Text(result?.isRunning == true ? "Команда выполняется…" : "Ответа ещё не было.").foregroundStyle(.secondary).padding(.horizontal, 8)
            }
            if let failure = result?.failure {
                Text(failure).font(.system(size: 12)).foregroundStyle(.red).lineLimit(3).padding(.horizontal, 8).fixedSize(horizontal: false, vertical: true)
            }
            if let time = result?.time {
                Text("ответ в \(Self.clock(time, offset: TimeZone.current.secondsFromGMT()))").font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 8)
            }
            TileRow(isOn: false) { ask(.runCommand(id: model.config.commandId ?? "")) } label: {
                Image(systemName: "arrow.clockwise").frame(width: 12)
                Text(result?.isRunning == true ? "Выполняется…" : "Обновить")
            }
            .disabled(result?.isRunning == true)
            TileRow(isOn: false) { close(false); ask(.editCommand(id: model.config.commandId ?? "")) } label: {
                Image(systemName: "slider.horizontal.3").frame(width: 12)
                Text("Изменить…")
            }
        }
        .frame(width: 320)
    }

    static let locale = Locale(identifier: "ru_RU")

    /// Часы и дни прогноза — по времени города, а не Mac.
    static func clock(_ time: Double, offset: Int) -> String { format(time, offset: offset, "HHmm") }
    static func weekday(_ time: Double, offset: Int) -> String { format(time, offset: offset, "EEE") }

    private static func format(_ time: Double, offset: Int, _ template: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: offset)
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: Date(timeIntervalSince1970: time))
    }

    private func key(_ symbol: String, _ title: String, _ action: TileAction) -> some View {
        Button { ask(action) } label: { Image(systemName: symbol).font(.system(size: 20)).frame(width: 44, height: 36).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(title)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .semibold)).padding(.horizontal, 8).padding(.bottom, 4)
    }

    private static func color(_ hex: String) -> Color {
        TileColor(hex: hex).map { Color(red: $0.red, green: $0.green, blue: $0.blue) } ?? .gray
    }

    private static func color(_ state: SessionStatus) -> Color {
        switch state {
        case .waitingPermission: .orange
        case .done: .green
        case .working: .blue
        case .idle: .gray
        }
    }

    private static func color(_ level: ClaudeUsage.Level) -> Color {
        switch level {
        case .normal: .green
        case .high: .orange
        case .critical: .red
        }
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.config.name).font(.system(size: 13, weight: .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(76), spacing: 8), count: min(4, max(1, model.config.apps.count))), spacing: 10) {
                ForEach(model.config.apps, id: \.bundleId) { app in
                    Button { model.open(app); close(false) } label: {
                        VStack(spacing: 4) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 48, height: 48)
                            Text(app.name).font(.system(size: 11)).lineLimit(1)
                        }
                        .frame(width: 76).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .fixedSize()
    }
}

/// Строка окошка: подсвечивается под указателем, как пункт меню.
private struct TileRow<Label: View>: View {
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                label
                if isOn { Spacer(); Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
            }
            .font(.system(size: 13))
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(isHovered ? 0.12 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
