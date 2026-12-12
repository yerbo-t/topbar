import Foundation

public struct DockApp: Codable, Equatable, Hashable, Sendable {
    public var bundleId: String
    public var path: String
    public var name: String
    public init(bundleId: String, path: String, name: String) { self.bundleId = bundleId; self.path = path; self.name = name }
}
