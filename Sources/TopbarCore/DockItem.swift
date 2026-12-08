import Foundation

public struct DockApp: Codable, Equatable, Hashable, Sendable {
    public var bundleId: String
    public var path: String
    public var name: String
    public init(bundleId: String, path: String, name: String) { self.bundleId = bundleId; self.path = path; self.name = name }
    public static let finder = DockApp(bundleId: "com.apple.finder", path: "/System/Library/CoreServices/Finder.app", name: "Finder")
}

public struct DockGroup: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var apps: [DockApp]
    public init(id: String, name: String, apps: [DockApp]) { self.id = id; self.name = name; self.apps = apps }
}

/// Что владелец закрепил в своём Dock.
public enum DockItem: Codable, Equatable, Sendable, Identifiable {
    case app(DockApp)
    case folder(path: String)
    case spacer(id: String)
    case group(DockGroup)
    case music
    case date
    case timer
    case events
    case weather

    public var id: String {
        switch self {
        case .app(let app): "app:\(app.bundleId)"
        case .folder(let path): "folder:\(path)"
        case .spacer(let id): "spacer:\(id)"
        case .group(let group): "group:\(group.id)"
        case .music: "music"
        case .date: "date"
        case .timer: "timer"
        case .events: "events"
        case .weather: "weather"
        }
    }
}
