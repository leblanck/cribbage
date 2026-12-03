import Testing
@testable import CribbageCore

private func c(_ s: String) -> Card {
    // e.g. "5H", "10S", "JD", "AC"
    let suitChar = s.last!
    let rankText = String(s.dropLast())
    let suit: Suit = switch suitChar {
    case "C": .clubs
    case "D": .diamonds
    case "H": .hearts
    default: .spades
    }
    let rank: Rank = switch rankText {
    case "A": .ace
    case "J": .jack
    case "Q": .queen
    case "K": .king
    default: Rank(rawValue: Int(rankText)!)!
    }
    return Card(rank: rank, suit: suit)
}

private func cards(_ s: String) -> [Card] { s.split(separator: " ").map { c(String($0)) } }

private func handScore(_ hand: String, _ starter: String, crib: Bool = false) -> Int {
    let h = cards(hand)
    let st = c(starter)
    let items = Scoring.handItems(h, starter: st, isCrib: crib).reduce(0) { $0 + $1.points }
    let fast = Scoring.handPoints(h, starter: st, isCrib: crib)
    #expect(items == fast, "itemised and fast scorers disagree for \(hand) | \(starter)")
    return fast
}

@Suite struct HandScoring {
    @Test func perfect29() { #expect(handScore("5C 5D 5H JS", "5S") == 29) }
    @Test func nineteenIsZero() { #expect(handScore("2C 4D 6H 8S", "KC") == 0) }
    @Test func doubleRun() { #expect(handScore("4H 4S 5C 6D", "KC") == 14) }
    @Test func doubleDoubleRun() { #expect(handScore("3H 3S 4C 4D", "5C") == 20) }
    @Test func tripleRun() { #expect(handScore("7H 7S 7C 8D", "9C") == 21) }
    @Test func fourCardFlush() { #expect(handScore("2H 4H 6H 8H", "KS") == 4) }
    @Test func fiveCardFlush() { #expect(handScore("2H 4H 6H 8H", "KH") == 5) }
    @Test func cribNeedsFiveForFlush() {
        #expect(handScore("2H 4H 6H 8H", "KS", crib: true) == 0)
        #expect(handScore("2H 4H 6H 8H", "KH", crib: true) == 5)
    }
    @Test func nobs() { #expect(handScore("JH 2C 4S 8D", "KH") == 1) }
    @Test func runOfFive() { #expect(handScore("AH 2C 3S 4D", "5H") == 7) } // run 5 + 15 (1+2+3+4+5)
}

@Suite struct PeggingScoring {
    @Test func fifteen() { #expect(Scoring.peggingPoints(cards("5H KS")) == 2) }
    @Test func pairRoyal() { #expect(Scoring.peggingPoints(cards("7H 7S 7C")) == 6) }
    @Test func doublePairRoyal() { #expect(Scoring.peggingPoints(cards("2H 2S 2C 2D")) == 12) }
    @Test func runOutOfOrder() { #expect(Scoring.peggingPoints(cards("4H 6S 5C")) == 5) } // run 3 + fifteen
    @Test func runOfFour() { #expect(Scoring.peggingPoints(cards("3H 4S 2C 5D")) == 4) }
    @Test func brokenRun() { #expect(Scoring.peggingPoints(cards("3H 4S 4C 5D")) == 0) }
    @Test func thirtyOne() { #expect(Scoring.peggingPoints(cards("10H KS 5C 6D")) == 2) }
    @Test func pairOnlyCountsAdjacent() { #expect(Scoring.peggingPoints(cards("7H 8S 7C")) == 0) }
}
