import XCTest
@testable import TopbarCore

final class MacStatsTests: XCTestCase {
    func testCPULoadIsShareOfBusyTicks() {
        XCTAssertEqual(MacStats.cpuLoad(from: .init(busy: 100, idle: 100), to: .init(busy: 130, idle: 170)), 0.3)
    }

    func testCPULoadSurvivesCounterOverflow() {
        XCTAssertEqual(MacStats.cpuLoad(from: .init(busy: UInt32.max - 9, idle: 0), to: .init(busy: 10, idle: 60)), 0.25)
    }

    func testSameSnapshotGivesNoLoad() {
        XCTAssertNil(MacStats.cpuLoad(from: .init(busy: 1, idle: 1), to: .init(busy: 1, idle: 1)))
    }

    func testRatesCountOnlyPhysicalInterfaces() {
        let before: [String: MacStats.Traffic] = ["en0": .init(received: 0, sent: 0), "utun3": .init(received: 0, sent: 0)]
        let after: [String: MacStats.Traffic] = ["en0": .init(received: 4000, sent: 1000), "utun3": .init(received: 9000, sent: 9000),
                                                 "en5": .init(received: 500, sent: 500)]
        XCTAssertEqual(MacStats.rates(from: before, to: after, seconds: 2), .init(down: 2000, up: 500),
                       "туннель и только что появившийся интерфейс не считаются")
    }

    func testMemoryUsedIsAppWiredAndCompressed() {
        XCTAssertEqual(MacStats.memoryUsed(internalPages: 10, purgeable: 2, wired: 3, compressed: 1, pageSize: 16384), 12 * 16384)
    }

    func testHelpersAreSummedIntoTheirApp() {
        let ps = """
          5,4 /Applications/Музыка.app/Contents/Frameworks/Музыка Helper.app/Contents/MacOS/Музыка Helper
          2.0 /Applications/Музыка.app/Contents/MacOS/Музыка
          6.4 /usr/libexec/sysmond
         90.0 ps
          0.1 /sbin/launchd
        """
        let top = MacStats.topApps(ps: ps)
        XCTAssertEqual(top.map(\.name), ["Музыка", "sysmond"])
        XCTAssertEqual(top.first?.percent ?? 0, 7.4, accuracy: 0.001)
    }

    func testTexts() {
        XCTAssertEqual(MacStats.rateText(4_200_000), "4,2 МБ/с")
        XCTAssertEqual(MacStats.rateText(310_000), "310 КБ/с")
        XCTAssertEqual(MacStats.memoryText(used: 22_548_578_304, total: 34_359_738_368), "21,0 из 32 ГБ")
        XCTAssertEqual(MacStats.diskText(free: 214_300_000_000), "свободно 214 ГБ")
    }

    func testDefaultTabDependsOnPins() {
        XCTAssertEqual(IslandTab.resolve(stored: nil, hasPins: true), .icons)
        XCTAssertEqual(IslandTab.resolve(stored: nil, hasPins: false), .mac)
        XCTAssertEqual(IslandTab.resolve(stored: "icons", hasPins: false), .icons)
    }
}
