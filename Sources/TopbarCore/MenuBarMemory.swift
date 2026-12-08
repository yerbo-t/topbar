/// Память списка значков для macOS 27: спрятанные значки система приложениям не отдаёт (и ни одного, пока строка меню
/// спрятана полноэкранным окном), а список и ряд закреплённых должны их показывать и нажимать.
public enum MenuBarMemory {
    /// `found` — что отдал «Универсальный доступ» сейчас, `remembered` — что видели развёрнутым в прошлый раз. `shown` —
    /// что показать (запомненное, но не найденное — как спрятанное), `remembered` — что помнить дальше: свёрнутый или
    /// пустой снимок память не меняет.
    public static func merge(found: [MenuBarEntry], remembered: [MenuBarEntry], isCollapsed: Bool,
                             running: Set<String>) -> (shown: [MenuBarEntry], remembered: [MenuBarEntry]) {
        guard isCollapsed || found.isEmpty else { return (found, found) }
        let present = Set(found.map(\.id))
        let missing = remembered.filter { !present.contains($0.id) && running.contains($0.bundleId) }.map { entry in
            var hidden = entry
            hidden.visibility = .pushedOff
            return hidden
        }
        return (found + missing, remembered)
    }
}
