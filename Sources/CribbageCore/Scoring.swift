import Foundation

public enum ScoreKind: String, Sendable, Hashable, Codable {
    case fifteen, thirtyOne, pair, pairRoyal, doublePairRoyal, run, flush, nobs, heels, go, lastCard
}

public struct ScoreItem: Hashable, Sendable, Codable {
    public let kind: ScoreKind
    public let points: Int
    public let cards: [Card]

    public init(_ kind: ScoreKind, _ points: Int, _ cards: [Card]) {
        self.kind = kind
        self.points = points
        self.cards = cards.sorted(by: Card.displayOrder)
    }

    public var title: String {
        switch kind {
        case .fifteen: "Fifteen"
        case .thirtyOne: "Thirty-one"
        case .pair: "Pair"
        case .pairRoyal: "Pair royal"
        case .doublePairRoyal: "Double pair royal"
        case .run: "Run of \(cards.count)"
        case .flush: "Flush"
        case .nobs: "His nobs"
        case .heels: "His heels"
        case .go: "Go"
        case .lastCard: "Last card"
        }
    }
}

public enum Scoring {
    // MARK: - The show (hand / crib counting)

    /// Itemised score for a hand of four cards plus the starter.
    public static func handItems(_ hand: [Card], starter: Card?, isCrib: Bool) -> [ScoreItem] {
        let all = hand + (starter.map { [$0] } ?? [])
        var items: [ScoreItem] = []

        // Fifteens: every distinct combination summing to 15.
        let n = all.count
        for mask in 1..<(1 << n) {
            var sum = 0
            var subset: [Card] = []
            for i in 0..<n where mask & (1 << i) != 0 {
                sum += all[i].value
                subset.append(all[i])
            }
            if sum == 15 { items.append(ScoreItem(.fifteen, 2, subset)) }
        }

        // Pairs: every pair of matching ranks.
        for i in 0..<n {
            for j in (i + 1)..<n where all[i].rank == all[j].rank {
                items.append(ScoreItem(.pair, 2, [all[i], all[j]]))
            }
        }

        // Runs: maximal sequences of consecutive ranks, multiplied out.
        var byRank: [Int: [Card]] = [:]
        for card in all { byRank[card.rank.rawValue, default: []].append(card) }
        var r = 1
        while r <= 13 {
            guard byRank[r] != nil else { r += 1; continue }
            var end = r
            while end + 1 <= 13, byRank[end + 1] != nil { end += 1 }
            let length = end - r + 1
            if length >= 3 {
                var combos: [[Card]] = [[]]
                for rank in r...end {
                    combos = combos.flatMap { combo in byRank[rank]!.map { combo + [$0] } }
                }
                for combo in combos { items.append(ScoreItem(.run, length, combo)) }
            }
            r = end + 1
        }

        // Flush: four in the hand (not the crib), five with the starter.
        if hand.count == 4, let suit = hand.first?.suit, hand.allSatisfy({ $0.suit == suit }) {
            if let starter, starter.suit == suit {
                items.append(ScoreItem(.flush, 5, all))
            } else if !isCrib {
                items.append(ScoreItem(.flush, 4, hand))
            }
        }

        // His nobs: jack in hand of the starter's suit.
        if let starter, let jack = hand.first(where: { $0.rank == .jack && $0.suit == starter.suit }) {
            items.append(ScoreItem(.nobs, 1, [jack]))
        }

        return items
    }

    /// Fast allocation-light total, used heavily by the AI.
    public static func handPoints(_ hand: [Card], starter: Card?, isCrib: Bool) -> Int {
        var values = [Int](repeating: 0, count: 5)
        var counts = [Int](repeating: 0, count: 15)
        var n = 0
        for card in hand {
            values[n] = card.value
            counts[card.rank.rawValue] += 1
            n += 1
        }
        if let starter {
            values[n] = starter.value
            counts[starter.rank.rawValue] += 1
            n += 1
        }

        var total = 0
        for mask in 1..<(1 << n) {
            var sum = 0
            for i in 0..<n where mask & (1 << i) != 0 { sum += values[i] }
            if sum == 15 { total += 2 }
        }

        var r = 1
        while r <= 13 {
            let c = counts[r]
            if c >= 2 { total += c * (c - 1) } // C(c,2) pairs * 2 points
            r += 1
        }

        r = 1
        while r <= 13 {
            if counts[r] == 0 { r += 1; continue }
            var end = r
            var multiplier = 1
            while end <= 13, counts[end] > 0 {
                multiplier *= counts[end]
                end += 1
            }
            let length = end - r
            if length >= 3 { total += length * multiplier }
            r = end
        }

        if hand.count == 4 {
            let suit = hand[0].suit
            if hand.allSatisfy({ $0.suit == suit }) {
                if let starter, starter.suit == suit { total += 5 } else if !isCrib { total += 4 }
            }
        }
        if let starter, hand.contains(where: { $0.rank == .jack && $0.suit == starter.suit }) { total += 1 }
        return total
    }

    // MARK: - The play (pegging)

    /// Points earned by the last card in `sequence` (the cards played since the count last reset).
    public static func peggingItems(_ sequence: [Card]) -> [ScoreItem] {
        guard let last = sequence.last else { return [] }
        var items: [ScoreItem] = []
        let count = sequence.reduce(0) { $0 + $1.value }
        if count == 15 { items.append(ScoreItem(.fifteen, 2, sequence)) }
        if count == 31 { items.append(ScoreItem(.thirtyOne, 2, sequence)) }

        var same = 1
        var i = sequence.count - 2
        while i >= 0, sequence[i].rank == last.rank {
            same += 1
            i -= 1
        }
        let matching = Array(sequence.suffix(same))
        switch same {
        case 2: items.append(ScoreItem(.pair, 2, matching))
        case 3: items.append(ScoreItem(.pairRoyal, 6, matching))
        case 4: items.append(ScoreItem(.doublePairRoyal, 12, matching))
        default: break
        }

        if sequence.count >= 3 {
            for length in stride(from: sequence.count, through: 3, by: -1) {
                let tail = sequence.suffix(length)
                let ranks = Set(tail.map(\.rank.rawValue))
                if ranks.count == length, let lo = ranks.min(), let hi = ranks.max(), hi - lo == length - 1 {
                    items.append(ScoreItem(.run, length, Array(tail)))
                    break
                }
            }
        }
        return items
    }

    public static func peggingPoints(_ sequence: [Card]) -> Int {
        peggingItems(sequence).reduce(0) { $0 + $1.points }
    }
}
