import Foundation
import IOKit

/// Запрет сна от закрытой крышки. Ставится в `IOPMrootDomain` без прав администратора — тем же признаком, каким пользуется
/// служба питания; `pmset disablesleep` потребовал бы пароль. Признак один на систему и сам не снимается, когда программа
/// завершилась, поэтому его обязательно снимать при выходе.
@MainActor
final class LidAwake {
    /// Номер вызова `kPMSetClamshellSleepState` у `RootDomainUserClient`.
    private static let setClamshellSleepState: UInt32 = 12
    private var connection: io_connect_t = 0
    private var timer: Timer?

    var isOn: Bool { timer != nil }

    /// false — система не дала поставить запрет.
    func turnOn() -> Bool {
        guard !isOn else { return true }
        guard open(), send(disablesSleep: true) else { return false }
        // Служба питания может сбросить общий признак по своим причинам: подтверждаем, как в пробе 2026-12-09.
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.send(disablesSleep: true) }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        return true
    }

    func turnOff() {
        guard isOn else { return }
        timer?.invalidate()
        timer = nil
        // Сон выключен ещё и через `pmset disablesleep` — тогда запрет не наш, и снимать его нельзя.
        if !isSleepDisabledBySystem { _ = send(disablesSleep: false) }
    }

    private func open() -> Bool {
        if connection != 0 { return true }
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        return IOServiceOpen(root, mach_task_self_, 0, &connection) == KERN_SUCCESS
    }

    private func send(disablesSleep: Bool) -> Bool {
        var input: [UInt64] = [disablesSleep ? 1 : 0]
        return IOConnectCallScalarMethod(connection, Self.setClamshellSleepState, &input, 1, nil, nil) == KERN_SUCCESS
    }

    private var isSleepDisabledBySystem: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "SleepDisabled" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool ?? false
    }
}
