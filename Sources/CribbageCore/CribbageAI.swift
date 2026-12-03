import Foundation

public enum Difficulty: String, CaseIterable, Identifiable, Sendable {
    case easy = "Easy"
    case hard = "Hard"
    public var id: String { rawValue }
}

/// Expected value of one way to split a six-card hand.
public struct DiscardAnalysis: Sendable, Identifiable, Equatable {
    public let toss: [Card]
    public let keep: [Card]
    /// Average points of the kept four over every possible starter.
    public let handEV: Double
    /// Estimated average crib value of the two tossed cards.
    public let cribEV: Double
    public let isDealer: Bool

    /// Net expected points: crib value counts for you as dealer, against you otherwise.
    public var value: Double { handEV + (isDealer ? cribEV : -cribEV) }
    public var id: String { toss.map { String($0.id) }.sorted().joined(separator: "-") }

    public func matches(_ cards: [Card]) -> Bool { Set(cards) == Set(toss) }
}

/// Evaluation of playing one card during the play.
public struct PlayAnalysis: Sendable, Identifiable, Equatable {
    public struct Threat: Sendable, Equatable {
        public let rank: Rank
        public let items: [ScoreItem]
        public var points: Int { items.reduce(0) { $0 + $1.points } }

        public var summary: String {
            let article = rank == .ace || rank == .eight ? "an" : "a"
            let what = items.map { item -> String in
                switch item.kind {
                case .pair: "a pair"
                case .pairRoyal: "a pair royal"
                case .doublePairRoyal: "a double pair royal"
                case .run: "a run of \(item.cards.count)"
                case .thirtyOne: "31"
                default: item.title.lowercased()
                }
            }.joined(separator: " + ")
            return "\(article) \(rank.label) gives them \(what) (\(points))"
        }
    }

    public let card: Card
    /// Points this card scores right now.
    public let scoring: [ScoreItem]
    /// Expected points the opponent scores immediately in reply.
    public let risk: Double
    /// The single reply contributing most to `risk`.
    public let threat: Threat?
    public let notes: [String]
    /// Overall desirability (higher is better).
    public let value: Double

    public var points: Int { scoring.reduce(0) { $0 + $1.points } }
    public var id: Int { card.id }
}

/// Computer opponent and coach. It only uses information a real player would have:
/// its own cards, the starter, and cards that have been played.
public struct CribbageAI: Sendable {
    public var difficulty: Difficulty

    public init(difficulty: Difficulty = .hard) {
        self.difficulty = difficulty
    }

    // MARK: - Discarding

    public func chooseDiscard<R: RandomNumberGenerator>(hand: [Card], isDealer: Bool, using rng: inout R) -> [Card] {
        precondition(hand.count == 6, "Discard choice needs a six-card hand")
        switch difficulty {
        case .hard:
            return analyzeDiscards(hand: hand, isDealer: isDealer, samples: 300, using: &rng)[0].toss
        case .easy:
            var best: (score: Double, toss: [Card])?
            for (toss, keep) in Self.splits(of: hand) {
                let score = Double(Scoring.handPoints(keep, starter: nil, isCrib: false)) + Double.random(in: 0..<2, using: &rng)
                if best == nil || score > best!.score { best = (score, toss) }
            }
            return best!.toss
        }
    }

    /// All fifteen discards ranked best first.
    public func analyzeDiscards<R: RandomNumberGenerator>(hand: [Card], isDealer: Bool, samples: Int = 300, using rng: inout R) -> [DiscardAnalysis] {
        precondition(hand.count == 6, "Discard analysis needs a six-card hand")
        let unknown = Card.fullDeck.filter { !hand.contains($0) }

        // Common random samples (two other crib cards + starter) shared by every option,
        // so options are compared against the same luck.
        var cribSamples: [(Card, Card, Card)] = []
        for _ in 0..<samples {
            let a = Int.random(in: 0..<unknown.count, using: &rng)
            var b = a, c = a
            while b == a { b = Int.random(in: 0..<unknown.count, using: &rng) }
            while c == a || c == b { c = Int.random(in: 0..<unknown.count, using: &rng) }
            cribSamples.append((unknown[a], unknown[b], unknown[c]))
        }

        var results: [DiscardAnalysis] = []
        for (toss, keep) in Self.splits(of: hand) {
            let handTotal = unknown.reduce(0) { $0 + Scoring.handPoints(keep, starter: $1, isCrib: false) }
            var cribTotal = 0
            for (o1, o2, s) in cribSamples {
                cribTotal += Scoring.handPoints(toss + [o1, o2], starter: s, isCrib: true)
            }
            results.append(DiscardAnalysis(toss: toss, keep: keep,
                                           handEV: Double(handTotal) / Double(unknown.count),
                                           cribEV: Double(cribTotal) / Double(max(1, cribSamples.count)),
                                           isDealer: isDealer))
        }
        // Stable sort keeps the enumeration order for ties.
        return results.enumerated().sorted { a, b in
            a.element.value != b.element.value ? a.element.value > b.element.value : a.offset < b.offset
        }.map(\.element)
    }

    private static func splits(of hand: [Card]) -> [(toss: [Card], keep: [Card])] {
        var result: [(toss: [Card], keep: [Card])] = []
        for i in 0..<hand.count {
            for j in (i + 1)..<hand.count {
                result.append(([hand[i], hand[j]], hand.indices.filter { $0 != i && $0 != j }.map { hand[$0] }))
            }
        }
        return result
    }

    // MARK: - Pegging

    public func choosePlay<R: RandomNumberGenerator>(in game: CribbageGame, for p: PlayerID, using rng: inout R) -> Card? {
        let playable = game.playableCards(for: p)
        guard let first = playable.first else { return nil }
        if playable.count == 1 { return first }

        switch difficulty {
        case .easy:
            let sequence = game.currentPlays.map(\.card)
            let scored = playable.map { ($0, Scoring.peggingPoints(sequence + [$0])) }
            if let best = scored.max(by: { $0.1 < $1.1 }), best.1 > 0 { return best.0 }
            return playable.randomElement(using: &rng)
        case .hard:
            return analyzePlays(in: game, for: p).first?.card
        }
    }

    /// Every legal card for `p`, ranked best first.
    public func analyzePlays(in game: CribbageGame, for p: PlayerID) -> [PlayAnalysis] {
        let playable = game.playableCards(for: p)
        let sequence = game.currentPlays.map(\.card)
        let unseen = game.unseenCards(for: p)
        var rankCounts = [Int](repeating: 0, count: 14)
        for card in unseen { rankCounts[card.rank.rawValue] += 1 }
        let opponentCards = game.pegHands[p.opponent, default: []].count
        let myRemaining = game.pegHands[p, default: []]

        var results: [PlayAnalysis] = []
        for card in playable {
            let newSequence = sequence + [card]
            let newCount = game.count + card.value
            let scoring = Scoring.peggingItems(newSequence)
            var value = Double(scoring.reduce(0) { $0 + $1.points })
            var notes: [String] = []

            var risk = 0.0
            var threat: PlayAnalysis.Threat?
            if newCount < 31, opponentCards > 0 {
                (risk, threat) = expectedReply(to: newSequence, count: newCount, rankCounts: rankCounts,
                                               unseenTotal: unseen.count, opponentCards: opponentCards)
                value -= 0.9 * risk
            }
            if newCount == 31 {
                notes.append("Resets the count — they lead next.")
            }
            if sequence.isEmpty {
                if card.value < 5 {
                    value += 0.4
                    notes.append("Leading under 5: no fifteen can be made off it.")
                }
                if myRemaining.filter({ $0.rank == card.rank }).count >= 2 {
                    value += 0.3
                    notes.append("Leading from a pair: if they pair you, you can make a pair royal.")
                }
            }
            // Hold on to low cards: they win gos and 31s later in the count.
            value += Double(card.value) * 0.03
            let rest = myRemaining.filter { $0 != card }
            if newCount < 31, !rest.isEmpty, !rest.contains(where: { newCount + $0.value <= 31 }) {
                value -= 0.2
                notes.append("Leaves you unable to follow — likely a go for them.")
            }
            if newCount == 5 || newCount == 21 {
                notes.append("Count of \(newCount) invites a ten-card.")
            }
            results.append(PlayAnalysis(card: card, scoring: scoring, risk: risk, threat: threat, notes: notes, value: value))
        }
        return results.enumerated().sorted { a, b in
            a.element.value != b.element.value ? a.element.value > b.element.value : a.offset < b.offset
        }.map(\.element)
    }

    /// Expected points the opponent scores immediately in reply, assuming they hold each
    /// unseen rank with hypergeometric probability and play their best scoring card.
    private func expectedReply(to sequence: [Card], count: Int, rankCounts: [Int], unseenTotal: Int,
                               opponentCards: Int) -> (Double, PlayAnalysis.Threat?) {
        guard unseenTotal > 0 else { return (0, nil) }
        var options: [(rank: Rank, items: [ScoreItem], points: Int, probability: Double)] = []
        for r in 1...13 where rankCounts[r] > 0 {
            guard let rank = Rank(rawValue: r), count + rank.value <= 31 else { continue }
            let items = Scoring.peggingItems(sequence + [Card(rank: rank, suit: .clubs)])
            let points = items.reduce(0) { $0 + $1.points }
            guard points > 0 else { continue }
            var noneHeld = 1.0
            for i in 0..<opponentCards {
                let remaining = Double(unseenTotal - i)
                guard remaining > 0 else { break }
                noneHeld *= max(0, Double(unseenTotal - rankCounts[r] - i)) / remaining
            }
            options.append((rank, items, points, 1 - noneHeld))
        }
        options.sort { $0.points > $1.points }
        var expected = 0.0
        var noBetter = 1.0
        var biggest: (contribution: Double, threat: PlayAnalysis.Threat)?
        for option in options {
            let contribution = noBetter * option.probability * Double(option.points)
            expected += contribution
            if contribution > (biggest?.contribution ?? 0) {
                biggest = (contribution, PlayAnalysis.Threat(rank: option.rank, items: option.items))
            }
            noBetter *= 1 - option.probability
        }
        return (expected, biggest?.threat)
    }
}
