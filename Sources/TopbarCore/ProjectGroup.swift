import Foundation

/// Сессия в строке раскрытого списка: что написать крупно и что рядом.
public struct GroupedSession: Equatable, Sendable, Identifiable {
    public var session: Session
    /// Имя сессии; без имени — ветка; без ветки — «без имени». Одинаковые в проекте различаются суффиксом « #2».
    public var title: String
    /// Ветка рядом с именем; nil, если ветка уже стоит на месте имени или её нет.
    public var branch: String?

    public var id: String { session.sessionId }
    /// Сессии нужен владелец (ждёт разрешения или ответа, готова): такая строка крупная, в две линии.
    public var isLarge: Bool { session.status == .waitingPermission || session.status == .done }
    /// Что сессия делает сейчас; если ничего — приложение, в котором она открыта.
    public var detail: String { session.currentAction.isEmpty ? (session.hostApp ?? "") : session.currentAction }
}

/// Сессии одной папки проекта в раскрытом списке острова.
public struct ProjectGroup: Equatable, Sendable, Identifiable {
    public var root: String
    public var project: String
    public var sessions: [GroupedSession]

    public var id: String { root }

    /// Проекты — по самой срочной своей сессии, при равенстве по имени; сессии внутри — по срочности, затем по времени появления.
    public static func make(_ sessions: [Session]) -> [ProjectGroup] {
        let groups = Dictionary(grouping: sessions, by: \.projectRoot).map { root, members -> ProjectGroup in
            let ordered = members.sorted {
                if $0.status.urgency != $1.status.urgency { return $0.status.urgency < $1.status.urgency }
                return ($0.firstSeenAt, $0.sessionId) < ($1.firstSeenAt, $1.sessionId)
            }
            return ProjectGroup(root: root, project: members[0].project, sessions: titled(ordered))
        }
        return groups.sorted {
            let a = $0.sessions[0].session.status.urgency, b = $1.sessions[0].session.status.urgency
            if a != b { return a < b }
            return ($0.project, $0.root) < ($1.project, $1.root)
        }
    }

    private static func titled(_ sessions: [Session]) -> [GroupedSession] {
        func base(_ s: Session) -> GroupedSession {
            if let name = s.name, !name.isEmpty { return GroupedSession(session: s, title: name, branch: s.branch) }
            return GroupedSession(session: s, title: s.branch ?? "без имени", branch: nil)
        }
        var seen: [[String]: Int] = [:]
        var number: [String: Int] = [:]
        for s in sessions.sorted(by: { ($0.firstSeenAt, $0.sessionId) < ($1.firstSeenAt, $1.sessionId) }) {
            let row = base(s)
            seen[[row.title, row.branch ?? ""], default: 0] += 1
            number[s.sessionId] = seen[[row.title, row.branch ?? ""]]
        }
        return sessions.map { s in
            var row = base(s)
            if let n = number[s.sessionId], n > 1 { row.title += " #\(n)" }
            return row
        }
    }
}
