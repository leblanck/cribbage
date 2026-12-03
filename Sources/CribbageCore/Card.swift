import Foundation

public enum Suit: Int, CaseIterable, Sendable, Hashable, Codable {
    case clubs, diamonds, hearts, spades

    public var symbol: String { ["♣", "♦", "♥", "♠"][rawValue] }
    public var name: String { ["Clubs", "Diamonds", "Hearts", "Spades"][rawValue] }
    public var isRed: Bool { self == .diamonds || self == .hearts }
}

public enum Rank: Int, CaseIterable, Sendable, Hashable, Comparable, Codable {
    case ace = 1, two, three, four, five, six, seven, eight, nine, ten, jack, queen, king

    /// Counting value: face cards are worth 10, aces 1.
    public var value: Int { Swift.min(rawValue, 10) }

    public var label: String {
        switch self {
        case .ace: "A"
        case .jack: "J"
        case .queen: "Q"
        case .king: "K"
        default: String(rawValue)
        }
    }

    public static func < (lhs: Rank, rhs: Rank) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct Card: Hashable, Sendable, Identifiable, CustomStringConvertible, Codable {
    public let rank: Rank
    public let suit: Suit

    public init(rank: Rank, suit: Suit) {
        self.rank = rank
        self.suit = suit
    }

    public init?(id: Int) {
        guard (0..<52).contains(id), let suit = Suit(rawValue: id / 13), let rank = Rank(rawValue: id % 13 + 1) else { return nil }
        self.init(rank: rank, suit: suit)
    }

    public var id: Int { suit.rawValue * 13 + rank.rawValue - 1 }
    public var value: Int { rank.value }
    public var description: String { rank.label + suit.symbol }

    public static let fullDeck: [Card] = Suit.allCases.flatMap { suit in
        Rank.allCases.map { Card(rank: $0, suit: suit) }
    }

    /// Sort order used for displaying hands.
    public static func displayOrder(_ a: Card, _ b: Card) -> Bool {
        a.rank == b.rank ? a.suit.rawValue < b.suit.rawValue : a.rank < b.rank
    }
}

/// Small deterministic RNG (SplitMix64) so games can be replayed from a seed.
public struct SeededGenerator: RandomNumberGenerator, Sendable, Codable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
