import Foundation

/// Что переносится вместе со значком, когда его тянут по ряду. Это обычный текст: свой тип данных, не объявленный
/// системе, до приёмника не доходит (проверено на macOS 27.2). Метка отличает значок от чужого текста.
public enum DockDrag {
    private static let marker = "topbar-tile:"

    public static func payload(_ tileId: String) -> String { marker + tileId }

    public static func tileId(from text: String) -> String? {
        text.hasPrefix(marker) ? String(text.dropFirst(marker.count)) : nil
    }
}
