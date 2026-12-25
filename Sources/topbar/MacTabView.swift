import SwiftUI
import TopbarCore

/// Вкладка «Mac»: процессор, память, батарея, диск, сеть и программы, грузящие процессор. Что не прочиталось, — прочерк.
struct MacTabView: View {
    @ObservedObject var stats: MacStatsModel
    let onClean: () -> Void

    var body: some View {
        let s = stats.snapshot
        VStack(alignment: .leading, spacing: 5) {
            meter("Процессор", s.cpu.map { "\(Int(($0 * 100).rounded()))%" }, share: s.cpu, color: Color(red: 0.35, green: 0.65, blue: 1.0))
            meter("Память", s.memory.map { MacStats.memoryText(used: $0.used, total: $0.total) },
                  share: s.memory.map { Double($0.used) / Double($0.total) }, color: Color(red: 0.71, green: 0.55, blue: 0.96))
            // На Mac без батареи строки нет вовсе.
            if let battery = s.battery {
                meter("Батарея", "\(battery.percent)%" + (battery.isPluggedIn ? " · от сети" : ""),
                      share: Double(battery.percent) / 100, color: Color(red: 0.42, green: 0.77, blue: 0.49))
            }
            meter("Диск", s.disk.map { MacStats.diskText(free: $0.free) },
                  share: s.disk.map { 1 - Double($0.free) / Double($0.total) }, color: Color(white: 0.56))
            row("Выгружено на диск", s.swap.map { Cleanup.sizeText($0) }, muted: true)
            row("Сеть", s.network.map { "↓ \(MacStats.rateText($0.down))   ↑ \(MacStats.rateText($0.up))" }, muted: true)
            Text("Грузят процессор").font(.system(size: 11)).foregroundStyle(Look.muted).padding(.top, 5)
            if let apps = s.apps {
                ForEach(apps, id: \.name) { row($0.name, "\(Int($0.percent.rounded()))%") }
            } else {
                row("—", nil)
            }
            Button("Почистить…", action: onClean).buttonStyle(QuietButtonStyle(compact: true)).frame(maxWidth: .infinity).padding(.top, 6)
        }
        .font(.system(size: 12))
        .monospacedDigit()
    }

    private func row(_ title: String, _ value: String?, muted: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(muted ? Look.muted : Color(white: 0.9)).lineLimit(1)
            Spacer(minLength: 0)
            Text(value ?? "—").fontWeight(.semibold).lineLimit(1).fixedSize()
        }
    }

    private func meter(_ title: String, _ value: String?, share: Double?, color: Color) -> some View {
        VStack(spacing: 3) {
            row(title, value, muted: true)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.14))
                    Capsule().fill(color).frame(width: space.size.width * min(max(share ?? 0, 0), 1))
                }
            }
            .frame(height: 4)
        }
        .accessibilityElement(children: .combine)
    }
}
