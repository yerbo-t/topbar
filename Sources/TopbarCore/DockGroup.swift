import Foundation

public struct DockGroup: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var apps: [DockApp]
    public init(id: String, name: String, apps: [DockApp]) { self.id = id; self.name = name; self.apps = apps }
}
