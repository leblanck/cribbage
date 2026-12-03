import Foundation

/// Lifetime record for the human player. Pure data so it can be persisted and tested.
public struct PlayerStatistics: Codable, Sendable, Equatable {
    public struct BestHand: Codable, Sendable, Equatable {
        public let points: Int
        public let cards: [Card]
        public let starter: Card
        public let isCrib: Bool
    }

    public var gamesPlayed = 0
    public var wins = 0
    public var losses = 0
    public var skunksGiven = 0
    public var doubleSkunksGiven = 0
    public var skunksTaken = 0
    public var doubleSkunksTaken = 0
    /// Positive for a run of wins, negative for a run of losses.
    public var currentStreak = 0
    public var longestWinStreak = 0
    public var totalMargin = 0

    public var handsCounted = 0
    public var handPoints = 0
    public var cribsCounted = 0
    public var cribPoints = 0
    public var zeroHands = 0
    public var bestHand: BestHand?

    public init() {}

    public var winRate: Double? { gamesPlayed > 0 ? Double(wins) / Double(gamesPlayed) : nil }
    public var averageHand: Double? { handsCounted > 0 ? Double(handPoints) / Double(handsCounted) : nil }
    public var averageCrib: Double? { cribsCounted > 0 ? Double(cribPoints) / Double(cribsCounted) : nil }
    public var averageMargin: Double? { gamesPlayed > 0 ? Double(totalMargin) / Double(gamesPlayed) : nil }

    /// Records one of the human's hand or crib counts.
    public mutating func recordShow(_ show: ShowResult) {
        guard show.player == .human else { return }
        if show.stage == .crib {
            cribsCounted += 1
            cribPoints += show.total
        } else {
            handsCounted += 1
            handPoints += show.total
            if show.total == 0 { zeroHands += 1 }
        }
        if show.total > (bestHand?.points ?? -1) {
            bestHand = BestHand(points: show.total, cards: show.cards, starter: show.starter, isCrib: show.stage == .crib)
        }
    }

    /// Records a finished game.
    public mutating func recordGame(_ game: CribbageGame) {
        guard let winner = game.winner else { return }
        gamesPlayed += 1
        let margin = game.score(.human) - game.score(.computer)
        totalMargin += margin
        if winner == .human {
            wins += 1
            currentStreak = max(currentStreak, 0) + 1
            longestWinStreak = max(longestWinStreak, currentStreak)
            switch game.skunk {
            case .single: skunksGiven += 1
            case .double: doubleSkunksGiven += 1
            case .none: break
            }
        } else {
            losses += 1
            currentStreak = min(currentStreak, 0) - 1
            switch game.skunk {
            case .single: skunksTaken += 1
            case .double: doubleSkunksTaken += 1
            case .none: break
            }
        }
    }
}
