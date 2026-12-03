import CribbageCore
import Foundation

/// JSON persistence for the game in progress and lifetime statistics,
/// stored in ~/Library/Application Support/Cribbage/.
enum Storage {
    struct SavedGame: Codable {
        var version = 1
        var game: CribbageGame
        /// Highest event id already processed (sounds, stats) so a resume doesn't replay them.
        var lastProcessedEvent: Int
    }

    private static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Cribbage", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static var gameURL: URL { directory.appendingPathComponent("savegame.json") }
    private static var statsURL: URL { directory.appendingPathComponent("statistics.json") }

    static func loadGame() -> SavedGame? {
        guard let data = try? Data(contentsOf: gameURL) else { return nil }
        guard let saved = try? JSONDecoder().decode(SavedGame.self, from: data), saved.version == 1,
              saved.game.phase != .notStarted, saved.game.phase != .gameOver else {
            clearGame() // unreadable or finished: start fresh
            return nil
        }
        return saved
    }

    static func saveGame(_ saved: SavedGame) {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: gameURL, options: .atomic)
    }

    static func clearGame() {
        try? FileManager.default.removeItem(at: gameURL)
    }

    static func loadStats() -> PlayerStatistics {
        guard let data = try? Data(contentsOf: statsURL),
              let stats = try? JSONDecoder().decode(PlayerStatistics.self, from: data) else { return PlayerStatistics() }
        return stats
    }

    static func saveStats(_ stats: PlayerStatistics) {
        guard let data = try? JSONEncoder().encode(stats) else { return }
        try? data.write(to: statsURL, options: .atomic)
    }
}
