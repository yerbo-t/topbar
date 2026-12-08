import Foundation
import TopbarCore

enum TileConfigFile {
    static func load(_ path: String) -> SystemDockTileConfig? {
        FileManager.default.contents(atPath: path).flatMap { try? JSONDecoder().decode(SystemDockTileConfig.self, from: $0) }
    }
}
