import SwiftUI
import TopbarCore

/// Чистильщик на всю левую панель: что найдено, отметки, подтверждение вторым нажатием и итог.
struct CleanerView: View {
    @ObservedObject var cleaner: CleanerModel

    var body: some View {
        switch cleaner.state {
        case .closed: EmptyView()
        case .scanning: wait("Смотрю, что занимает память и диск…", canLeave: true)
        case .cleaning: wait("Чищу… это может занять несколько минут.", canLeave: false)
        case .failed(let reason): VStack(alignment: .leading) { back; Spacer(); note(reason).frame(maxWidth: .infinity); Spacer() }
        case .found(let found): list(found)
        case .done(let summary): done(summary)
        }
    }

    private var back: some View {
        Button("‹ Назад") { cleaner.close() }.buttonStyle(QuietButtonStyle(compact: true))
    }

    private func wait(_ text: String, canLeave: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if canLeave { back }
            Spacer()
            Text(text).font(.system(size: 12)).foregroundStyle(Look.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            Spacer()
        }
    }

    private func list(_ found: CleanerModel.Findings) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            back
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    heading("ПАМЯТЬ")
                    ForEach(found.groups) { group in
                        row(.processes(group.kind), group.kind.title,
                            group.kind == .typeCheckLive ? "\(group.count) шт · сессии не закроются, но проверка типов может не подняться до их перезапуска"
                                : "\(group.count) шт · старейший \(Cleanup.ageText(group.oldestAge))",
                            Cleanup.sizeText(found.groupBytes[group.kind] ?? 0))
                    }
                    if !found.sessions.isEmpty {
                        heading("СЕССИИ CLAUDE СТАРШЕ СУТОК")
                        ForEach(found.sessions) { session in
                            row(.session(session.id), session.title, "открыта \(Cleanup.ageText(session.process.age))", Cleanup.sizeText(session.bytes))
                        }
                    }
                    if found.groups.isEmpty, found.sessions.isEmpty { note("Забытых процессов нет.") }
                    heading("ДИСК")
                    if found.cacheBytes > 0 {
                        row(.caches, "Кеши программ", found.caches.map { ($0.path as NSString).lastPathComponent }.joined(separator: ", "),
                            Cleanup.sizeText(found.cacheBytes))
                    }
                    ForEach(found.notes, id: \.self) { note($0) }
                    if found.hasPnpm { row(.pnpm, "Хранилище pnpm", "только ненужное ни одному проекту", "") }
                    if !found.containers.isEmpty {
                        row(.containers, "Остановленные контейнеры", "\(found.containers.count) шт · стоят дольше суток, тома не трогаю", "")
                    }
                }
            }
            Button { cleaner.clean() } label: {
                Text(cleaner.isConfirming ? "Точно? Нажмите ещё раз" : action(found))
                    .font(.system(size: 12.5, weight: .bold)).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 9).fill(cleaner.isConfirming ? Look.removed : Color(red: 0.17, green: 0.42, blue: 0.89)))
                    .contentShape(RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .disabled(cleaner.selected.isEmpty)
            .opacity(cleaner.selected.isEmpty ? 0.4 : 1)
        }
    }

    private func action(_ found: CleanerModel.Findings) -> String {
        var memory: UInt64 = 0
        for group in found.groups where cleaner.selected.contains(.processes(group.kind)) { memory += found.groupBytes[group.kind] ?? 0 }
        for session in found.sessions where cleaner.selected.contains(.session(session.id)) { memory += session.bytes }
        let disk = cleaner.selected.contains(.caches) ? found.cacheBytes : 0
        let parts = [memory > 0 ? "\(Cleanup.sizeText(memory)) памяти" : nil, disk > 0 ? "\(Cleanup.sizeText(disk)) диска" : nil].compactMap { $0 }
        return parts.isEmpty ? "Очистить" : "Освободить " + parts.joined(separator: " и ")
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Look.muted).padding(.top, 6)
    }

    private func note(_ text: String) -> some View { Text(text).font(.system(size: 12)).foregroundStyle(Look.muted) }

    private func row(_ item: CleanerModel.Item, _ title: String, _ subtitle: String, _ size: String) -> some View {
        let isOn = cleaner.selected.contains(item)
        return Button { cleaner.toggle(item) } label: {
            HStack(spacing: 8) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isOn ? Color(red: 0.35, green: 0.65, blue: 1.0) : Look.muted)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12)).lineLimit(1)
                    Text(subtitle).font(.system(size: 10.5)).foregroundStyle(Look.muted).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Text(size).font(.system(size: 12, weight: .semibold)).monospacedDigit().fixedSize()
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.06)))
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func done(_ summary: CleanerModel.Summary) -> some View {
        VStack(spacing: 8) {
            Spacer()
            Text("✓ \(Cleanup.sizeText(summary.memory))").font(.system(size: 28, weight: .bold))
            Text("памяти освобождено, на диске +\(Cleanup.sizeText(UInt64(max(0, summary.disk))))")
                .font(.system(size: 12)).foregroundStyle(Look.muted).multilineTextAlignment(.center)
            ForEach(summary.problems, id: \.self) { problem in
                Text(problem).font(.system(size: 11)).foregroundStyle(Look.removed).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Готово") { cleaner.close() }.buttonStyle(QuietButtonStyle(compact: true)).padding(.top, 6)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
