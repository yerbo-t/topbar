import SwiftUI
import TopbarCore

/// Вкладка «Свои» страницы Dock: свои виджеты, их команда, цвет и срок. Название и команда сохраняются только кнопкой —
/// на каждую букву запускалась бы недописанная команда.
struct DockCommandEditor: View {
    @ObservedObject var dock: SystemDockController
    @ObservedObject var commands: DockCommands
    @State private var selectedId: String?
    @State private var draftName = ""
    @State private var draftCommand = ""
    @State private var isConfirmingDelete = false

    var body: some View {
        let all = dock.book.commands
        let selected = all.first { $0.id == selectedId } ?? all.first
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let selected, all.count > 1 {
                    Picker("Виджет", selection: Binding(get: { selected.id }, set: { selectedId = $0 })) { ForEach(all) { Text($0.name).tag($0.id) } }
                        .frame(maxWidth: 230)
                }
                Spacer()
                Button("Новый виджет") { selectedId = dock.addCommand() }
            }
            if let selected {
                form(selected).id(selected.id)
            } else {
                ContentUnavailableView("Своих виджетов пока нет", systemImage: "terminal",
                                       description: Text("Значок показывает ответ твоей команды: остаток на счёте, состояние сервера, что угодно."))
                    .frame(maxWidth: .infinity)
            }
        }
        .onAppear { take(dock.focus) }
        .onChange(of: dock.focus) { _, focus in take(focus) }
    }

    /// Значок своего виджета попросил «Изменить»: выбрать его.
    private func take(_ focus: SystemDockController.Focus?) {
        guard case .command(let id) = focus else { return }
        if dock.book.commands.contains(where: { $0.id == id }) { selectedId = id }
        dock.focus = nil
    }

    private func form(_ command: DockCommand) -> some View {
        let isChanged = draftName != command.name || draftCommand != command.command
        let isInRow = dock.book.contains(DockEntry.widget(.command(command)).id)
        return ScrollViewReader { form in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 16) {
                        TextField("Название", text: $draftName).textFieldStyle(.roundedBorder).frame(maxWidth: 200)
                        Spacer()
                        colors(command)
                    }
                    TextEditor(text: $draftCommand)
                        .font(.system(size: 12, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .frame(height: 52)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                        .overlay(alignment: .topLeading) {
                            if draftCommand.isEmpty {
                                Text("curl -s https://example.com/health").font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.tertiary).padding(.horizontal, 11).padding(.vertical, 6).allowsHitTesting(false)
                            }
                        }
                        .accessibilityLabel("Команда")
                    Text("Идёт в zsh, как в Терминале, не дольше \(CommandOutput.timeLimit) с. Первая строка ответа — крупно на значке, вторая — мелко. Ответ никуда не отправляется.")
                        .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button(isChanged ? "Сохранить и проверить" : "Проверить") {
                            var next = command
                            next.name = draftName
                            next.command = draftCommand
                            dock.saveCommand(next, shouldRun: true)
                            draftName = dock.book.commands.first { $0.id == command.id }?.name ?? draftName
                        }
                        .keyboardShortcut(.defaultAction)
                        .disabled(commands.results[command.id]?.isRunning == true)
                        Button(isInRow ? "Убрать из профиля" : "Поставить в профиль") {
                            dock.edit { book in
                                if isInRow { book.removeEntry(DockEntry.widget(.command(command)).id) } else { book.insert(.widget(.command(command))) }
                            }
                        }
                        Spacer()
                        if isConfirmingDelete {
                            Button("Отмена") { isConfirmingDelete = false }
                            Button("Удалить совсем", role: .destructive) { dock.deleteCommand(command.id); isConfirmingDelete = false }
                        } else {
                            Button("Удалить…") { isConfirmingDelete = true }
                        }
                    }
                    Toggle("Показывать на острове", isOn: Binding(get: { command.showsOnIsland }, set: { dock.setShowsOnIsland(command.id, $0) }))
                        .toggleStyle(.checkbox)
                    // Срок — своей строкой: в правой части страницы рядом с кнопками он не помещается.
                    intervals(command)
                    answer(commands.results[command.id]).id("answer")
                }
            }
            // Ответ пришёл — он виден, даже если ниже края полки.
            .onChange(of: commands.results[command.id]) { _, _ in withAnimation(.easeOut(duration: 0.2)) { form.scrollTo("answer", anchor: .bottom) } }
        }
        .onAppear { draftName = command.name; draftCommand = command.command; isConfirmingDelete = false }
    }

    private func colors(_ command: DockCommand) -> some View {
        HStack(spacing: 6) {
            Text("Цвет").foregroundStyle(.secondary)
            ForEach(SystemDockProfiles.colors, id: \.self) { color in
                Button { change(command) { $0.color = color } } label: {
                    Circle().fill(Color(tile: color)).frame(width: 18, height: 18)
                        .overlay { if color == command.color { Circle().strokeBorder(Color.primary, lineWidth: 2) } }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Цвет \(color)")
                .accessibilityAddTraits(color == command.color ? .isSelected : [])
            }
        }
    }

    private func intervals(_ command: DockCommand) -> some View {
        HStack(spacing: 4) {
            Text("раз в").foregroundStyle(.secondary)
            ForEach(DockCommand.intervals, id: \.self) { seconds in
                Button { change(command) { $0.interval = seconds } } label: {
                    Text(DockCommand.intervalName(seconds)).padding(.horizontal, 8).frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(seconds == command.interval ? 0.16 : 0.06)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Обновлять раз в \(DockCommand.intervalName(seconds))")
                .accessibilityAddTraits(seconds == command.interval ? .isSelected : [])
            }
        }
    }

    /// Последний ответ — то же, что увидит значок.
    @ViewBuilder private func answer(_ result: TileState.CommandResult?) -> some View {
        if let result {
            VStack(alignment: .leading, spacing: 4) {
                if result.isRunning { Text("Выполняется…").foregroundStyle(.secondary) }
                if let failure = result.failure { Text(failure).foregroundStyle(.red).textSelection(.enabled) }
                if !result.lines.isEmpty {
                    let face = CommandOutput.face(result.lines)
                    Text("На значке: \(face.main)\(face.note.map { " · \($0)" } ?? "")").font(.system(size: 12, weight: .semibold))
                    Text(result.lines.joined(separator: "\n")).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(8).textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5))
        }
    }

    /// Цвет и срок меняются сразу: это щелчок, а не набор текста. Недописанные название и команда при этом не сохраняются.
    private func change(_ command: DockCommand, _ body: (inout DockCommand) -> Void) {
        var next = command
        body(&next)
        dock.saveCommand(next, shouldRun: false)
    }
}
