import Testing
@testable import CribbageCore

/// Plays a full game with the AI controlling both seats and checks invariants along the way.
private func simulate(seed: UInt64, difficulty: Difficulty) -> CribbageGame {
    var game = CribbageGame(seed: seed)
    var rng = SeededGenerator(seed: seed &* 31)
    let ai = CribbageAI(difficulty: difficulty)
    game.startNewGame()
    var steps = 0
    while game.phase != .gameOver {
        steps += 1
        precondition(steps < 10_000, "game did not terminate")
        switch game.phase {
        case .discarding:
            for p in PlayerID.allCases where !game.hasDiscarded(p) {
                let toss = ai.chooseDiscard(hand: game.hands[p]!, isDealer: game.dealer == p, using: &rng)
                do { let ok = game.discard(toss, by: p); #expect(ok) }
            }
            #expect(game.crib.count == 4)
        case .cutting:
            do { let ok = game.cutStarter(); #expect(ok) }
        case .pegging:
            let p = game.turn
            #expect(game.count <= 31)
            if game.needsGo(p) {
                do { let ok = game.sayGo(by: p); #expect(ok) }
            } else {
                let card = ai.choosePlay(in: game, for: p, using: &rng)!
                do { let ok = game.play(card, by: p); #expect(ok) }
            }
        case .counting:
            do { let ok = game.advanceCount(); #expect(ok) }
        case .handOver:
            // Every card is accounted for: 4+4 hands, 4 crib, starter, rest in deck.
            #expect(game.deck.count == 52 - 13)
            #expect(game.previousPlays.count == 8)
            do { let ok = game.nextHand(); #expect(ok) }
        case .notStarted, .gameOver:
            break
        }
    }
    return game
}

@Suite struct FullGames {
    @Test(arguments: [1, 2, 3, 4, 5] as [UInt64])
    func hardGamesFinish(seed: UInt64) {
        let game = simulate(seed: seed, difficulty: .hard)
        #expect(game.winner != nil)
        #expect(game.score(game.winner!) == 121)
        #expect(game.score(game.winner!.opponent) < 121)
    }

    @Test(arguments: [10, 11, 12, 13, 14, 15, 16, 17] as [UInt64])
    func easyGamesFinish(seed: UInt64) {
        let game = simulate(seed: seed, difficulty: .easy)
        #expect(game.winner != nil)
    }

    @Test func hardBeatsEasyMoreOftenThanNot() {
        var hardWins = 0
        let games = 30
        for seed in 0..<UInt64(games) {
            var game = CribbageGame(seed: seed + 100)
            var rng = SeededGenerator(seed: seed)
            let hard = CribbageAI(difficulty: .hard), easy = CribbageAI(difficulty: .easy)
            func ai(_ p: PlayerID) -> CribbageAI { p == .computer ? hard : easy }
            game.startNewGame()
            while game.phase != .gameOver {
                switch game.phase {
                case .discarding:
                    for p in PlayerID.allCases where !game.hasDiscarded(p) {
                        game.discard(ai(p).chooseDiscard(hand: game.hands[p]!, isDealer: game.dealer == p, using: &rng), by: p)
                    }
                case .cutting: game.cutStarter()
                case .pegging:
                    let p = game.turn
                    if game.needsGo(p) { game.sayGo(by: p) } else { game.play(ai(p).choosePlay(in: game, for: p, using: &rng)!, by: p) }
                case .counting: game.advanceCount()
                case .handOver: game.nextHand()
                default: break
                }
            }
            if game.winner == .computer { hardWins += 1 }
        }
        #expect(hardWins > games / 2, "hard AI won only \(hardWins)/\(games)")
    }
}

@Suite struct PeggingRules {
    @Test func illegalActionsAreRejected() {
        var game = CribbageGame(seed: 42)
        game.startNewGame(firstDealer: .computer)
        let hand = game.hands[.human]!
        do { let ok = game.discard([hand[0]], by: .human); #expect(!ok) }
        do { let ok = game.play(hand[0], by: .human); #expect(!ok) }
        do { let ok = game.discard([hand[0], hand[1]], by: .human); #expect(ok) }
        do { let ok = game.discard([hand[2], hand[3]], by: .human); #expect(!ok) }
    }

    @Test func nonDealerLeads() {
        var game = CribbageGame(seed: 7)
        game.startNewGame(firstDealer: .human)
        for p in PlayerID.allCases { game.discard(Array(game.hands[p]!.prefix(2)), by: p) }
        game.cutStarter()
        if game.phase == .pegging { #expect(game.turn == .computer) }
    }
}
