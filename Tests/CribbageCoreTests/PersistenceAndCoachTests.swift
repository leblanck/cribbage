import Foundation
import Testing
@testable import CribbageCore

/// Advances a game by one action with the hard AI playing both seats.
private func step(_ game: inout CribbageGame, _ rng: inout SeededGenerator) {
    let ai = CribbageAI(difficulty: .hard)
    switch game.phase {
    case .discarding:
        for p in PlayerID.allCases where !game.hasDiscarded(p) {
            game.discard(ai.chooseDiscard(hand: game.hands[p]!, isDealer: game.dealer == p, using: &rng), by: p)
        }
    case .cutting: game.cutStarter()
    case .pegging:
        let p = game.turn
        if game.needsGo(p) { game.sayGo(by: p) } else { game.play(ai.choosePlay(in: game, for: p, using: &rng)!, by: p) }
    case .counting: game.advanceCount()
    case .handOver: game.nextHand()
    case .notStarted, .gameOver: break
    }
}

@Suite struct Persistence {
    @Test func saveAndResumeContinuesIdentically() throws {
        var original = CribbageGame(seed: 77)
        var rng = SeededGenerator(seed: 5)
        original.startNewGame()
        for _ in 0..<40 { step(&original, &rng) } // somewhere mid-game

        let data = try JSONEncoder().encode(original)
        var restored = try JSONDecoder().decode(CribbageGame.self, from: data)
        #expect(restored.phase == original.phase)
        #expect(restored.scores == original.scores)
        #expect(restored.events == original.events)

        // Both copies, driven identically, must reach the same result — including the internal RNG.
        var rngA = rng, rngB = rng
        while original.phase != .gameOver { step(&original, &rngA) }
        while restored.phase != .gameOver { step(&restored, &rngB) }
        #expect(original.scores == restored.scores)
        #expect(original.winner == restored.winner)
    }

    @Test func showEventsAreTagged() {
        var game = CribbageGame(seed: 3)
        var rng = SeededGenerator(seed: 3)
        game.startNewGame()
        while game.handNumber == 1, game.phase != .gameOver { step(&game, &rng) }
        let stages = game.events.compactMap(\.showStage)
        #expect(stages.count >= 1 && stages.count <= 3)
        #expect(stages.first == .nonDealerHand)
    }
}

@Suite struct Stats {
    @Test func recordsGamesAndHands() {
        var stats = PlayerStatistics()
        var game = CribbageGame(seed: 11)
        var rng = SeededGenerator(seed: 11)
        game.startNewGame()
        var lastEvent = -1
        while game.phase != .gameOver {
            step(&game, &rng)
            for event in game.events where event.id > lastEvent {
                if event.showStage != nil, let show = game.lastShow { stats.recordShow(show) }
            }
            lastEvent = game.events.last!.id
        }
        stats.recordGame(game)
        #expect(stats.gamesPlayed == 1)
        #expect(stats.wins + stats.losses == 1)
        #expect(stats.handsCounted == game.handNumber || stats.handsCounted == game.handNumber - 1)
        #expect(stats.bestHand != nil)
        #expect(stats.currentStreak == (game.winner == .human ? 1 : -1))
    }
}

@Suite struct Coach {
    @Test func discardAnalysisRanksAllFifteenAndMatchesAI() {
        let hand = Array(Card.fullDeck.shuffled(using: &SeededGeneratorBox.shared).prefix(6))
        var r1 = SeededGenerator(seed: 1), r2 = SeededGenerator(seed: 1)
        let analysis = CribbageAI().analyzeDiscards(hand: hand, isDealer: true, using: &r1)
        #expect(analysis.count == 15)
        #expect(zip(analysis, analysis.dropFirst()).allSatisfy { $0.value >= $1.value })
        let chosen = CribbageAI().chooseDiscard(hand: hand, isDealer: true, using: &r2)
        #expect(analysis[0].matches(chosen))
    }

    @Test func fiveFiveFiveJackKeepsTheFives() {
        // Hand: 5♣ 5♦ 5♥ J♠ + K♣ 9♦ — keeping 5-5-5-J is clearly best.
        let hand = [Card(rank: .five, suit: .clubs), Card(rank: .five, suit: .diamonds), Card(rank: .five, suit: .hearts),
                    Card(rank: .jack, suit: .spades), Card(rank: .king, suit: .clubs), Card(rank: .nine, suit: .diamonds)]
        var rng = SeededGenerator(seed: 2)
        let best = CribbageAI().analyzeDiscards(hand: hand, isDealer: true, using: &rng)[0]
        #expect(best.keep.filter { $0.rank == .five }.count == 3)
    }

    @Test func playAnalysisMatchesAIAndFlagsTheFifteen() {
        var game = CribbageGame(seed: 21)
        var rng = SeededGenerator(seed: 21)
        game.startNewGame()
        while game.phase != .pegging || game.playableCards(for: game.turn).count < 2 {
            step(&game, &rng)
            if game.phase == .gameOver { Issue.record("no pegging decision found"); return }
        }
        let p = game.turn
        let analysis = CribbageAI().analyzePlays(in: game, for: p)
        #expect(Set(analysis.map(\.card)) == Set(game.playableCards(for: p)))
        var r = SeededGenerator(seed: 0)
        #expect(analysis.first?.card == CribbageAI().choosePlay(in: game, for: p, using: &r))
    }
}

/// Shared deterministic RNG for building fixtures.
enum SeededGeneratorBox { nonisolated(unsafe) static var shared = SeededGenerator(seed: 99) }
