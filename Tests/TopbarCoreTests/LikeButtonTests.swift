import XCTest
@testable import TopbarCore

final class LikeButtonTests: XCTestCase {
    private func control(_ role: String, _ label: String, _ path: [Int]) -> LikeButton.Control { .init(role: role, label: label, path: path) }

    /// Страница (0) со своими сердечками треков и панель плеера (1): название (1,0), кнопки (1,1,…).
    private lazy var window = [
        control("AXCheckBox", "Нравится", [0, 0]), control("AXStaticText", "Другая песня", [0, 1]),
        control("AXStaticText", "Моя песня", [1, 0]),
        control("AXCheckBox", "Нравится", [1, 1, 0]), control("AXButton", "Предыдущая песня", [1, 1, 1]),
        control("AXButton", "Следующая песня", [1, 1, 3]), control("AXCheckBox", "Не нравится", [1, 1, 4]),
    ]

    func testHeartOfThePlayerBarIsChosen() {
        XCTAssertEqual(LikeButton.find(in: window, title: "Моя песня")?.heart, 3)
        XCTAssertEqual(LikeButton.find(in: window, title: "Моя песня")?.title, 2)
    }

    func testAnotherTrackInTheBarGivesNothing() {
        XCTAssertNil(LikeButton.find(in: window, title: "Новая песня"))
    }

    func testTitleThatIsOnlyOnThePageGivesNothing() {
        XCTAssertNil(LikeButton.find(in: window, title: "Другая песня"), "на странице это чужое сердечко")
    }

    func testTitleFromALongPageDoesNotCountEvenWithoutPageHearts() {
        let page = (0..<50).map { control("AXStaticText", $0 == 7 ? "Прежняя песня" : "строка", [0, $0]) }
        XCTAssertNil(LikeButton.find(in: page + window.dropFirst(2), title: "Прежняя песня"),
                     "панель уже показывает другой трек — сердечко в ней не от этого названия")
    }

    func testWithoutPlayerButtonsThereIsNothing() {
        XCTAssertNil(LikeButton.find(in: Array(window.prefix(3)), title: "Моя песня"))
    }
}
