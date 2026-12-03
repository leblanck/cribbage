import Foundation

public enum PlayerID: Int, CaseIterable, Sendable, Hashable, Codable, CodingKeyRepresentable {
    case human, computer

    public var opponent: PlayerID { self == .human ? .computer : .human }
    public var name: String { self == .human ? "You" : "Computer" }
    public var possessive: String { self == .human ? "Your" : "Computer's" }

    /// Conjugates a verb for this player: "You play" / "Computer plays".
    func verb(_ base: String) -> String { self == .human ? base : base + "s" }
}

public enum CountStage: Int, Sendable, Hashable, Codable {
    case nonDealerHand, dealerHand, crib
}

public enum Phase: Equatable, Sendable, Codable {
    case notStarted
    case discarding
    case cutting
    case pegging
    case counting(CountStage)
    case handOver
    case gameOver
}

public struct PlayedCard: Hashable, Sendable, Codable {
    public let player: PlayerID
    public let card: Card
}

public struct ShowResult: Sendable, Equatable, Codable {
    public let stage: CountStage
    public let player: PlayerID
    public let cards: [Card]
    public let starter: Card
    public let items: [ScoreItem]
    public var total: Int { items.reduce(0) { $0 + $1.points } }
    public var title: String { stage == .crib ? "\(player.possessive) crib" : "\(player.possessive) hand" }
}

public struct GameEvent: Identifiable, Sendable, Equatable, Codable {
    public enum Kind: Sendable, Codable { case info, play, go, score, win }
    public let id: Int
    public let kind: Kind
    public let player: PlayerID?
    public let text: String
    public let points: Int
    /// Set on the event recording a hand or crib count, so observers can react to each show exactly once.
    public var showStage: CountStage?
}

/// The complete rules engine for a two-player, six-card game of cribbage to 121.
///
/// It is a value type with no timing or UI concerns: callers drive it by
/// invoking actions (`discard`, `cutStarter`, `play`, `sayGo`, `advanceCount`, `nextHand`)
/// and reading back the state.
public struct CribbageGame: Sendable, Codable {
    public static let winningScore = 121

    public private(set) var phase: Phase = .notStarted
    public private(set) var scores: [PlayerID: Int] = [.human: 0, .computer: 0]
    /// Score before the most recent award; this is where the back peg sits.
    public private(set) var previousScores: [PlayerID: Int] = [.human: 0, .computer: 0]
    public private(set) var dealer: PlayerID = .computer
    public private(set) var deck: [Card] = []
    /// Cards dealt to each player; four kept cards once discarding is done (used for the show).
    public private(set) var hands: [PlayerID: [Card]] = [.human: [], .computer: []]
    /// Cards each player still holds during the play.
    public private(set) var pegHands: [PlayerID: [Card]] = [.human: [], .computer: []]
    public private(set) var discards: [PlayerID: [Card]] = [.human: [], .computer: []]
    public private(set) var crib: [Card] = []
    public private(set) var starter: Card?
    public private(set) var count = 0
    /// Cards played since the count last reset to zero.
    public private(set) var currentPlays: [PlayedCard] = []
    /// Cards played in earlier counts this hand.
    public private(set) var previousPlays: [PlayedCard] = []
    public private(set) var turn: PlayerID = .human
    public private(set) var lastPlayer: PlayerID?
    public private(set) var goSaid: Set<PlayerID> = []
    public private(set) var winner: PlayerID?
    public private(set) var lastShow: ShowResult?
    public private(set) var events: [GameEvent] = []
    public private(set) var handNumber = 0

    private var rng: SeededGenerator
    private var nextEventID = 0

    public init(seed: UInt64 = UInt64.random(in: 0...UInt64.max)) {
        rng = SeededGenerator(seed: seed)
    }

    public var nonDealer: PlayerID { dealer.opponent }
    public func score(_ p: PlayerID) -> Int { scores[p, default: 0] }
    public func hasDiscarded(_ p: PlayerID) -> Bool { discards[p, default: []].count == 2 }

    // MARK: - Game setup

    public mutating func startNewGame(firstDealer: PlayerID? = nil) {
        let seedCarry = rng
        self = CribbageGame(seed: 0)
        rng = seedCarry

        if let firstDealer {
            dealer = firstDealer
        } else {
            // Cut for deal: low card deals; ties re-cut.
            var cutDeck = Card.fullDeck.shuffled(using: &rng)
            var humanCut: Card
            var computerCut: Card
            repeat {
                if cutDeck.count < 2 { cutDeck = Card.fullDeck.shuffled(using: &rng) }
                humanCut = cutDeck.removeLast()
                computerCut = cutDeck.removeLast()
            } while humanCut.rank == computerCut.rank
            dealer = humanCut.rank < computerCut.rank ? .human : .computer
            log(.info, nil, "Cut for deal: you \(humanCut), computer \(computerCut). \(dealer.name) \(dealer.verb("deal")) first.")
        }
        startHand()
    }

    private mutating func startHand() {
        handNumber += 1
        deck = Card.fullDeck.shuffled(using: &rng)
        hands = [.human: [], .computer: []]
        pegHands = [.human: [], .computer: []]
        discards = [.human: [], .computer: []]
        crib = []
        starter = nil
        count = 0
        currentPlays = []
        previousPlays = []
        goSaid = []
        lastPlayer = nil
        lastShow = nil

        for _ in 0..<6 {
            for p in [nonDealer, dealer] { hands[p]!.append(deck.removeFirst()) }
        }
        for p in PlayerID.allCases { hands[p]!.sort(by: Card.displayOrder) }
        phase = .discarding
        log(.info, nil, "Hand \(handNumber) — \(dealer.name) \(dealer.verb("deal")).")
    }

    // MARK: - Discarding

    @discardableResult
    public mutating func discard(_ cards: [Card], by p: PlayerID) -> Bool {
        guard phase == .discarding, !hasDiscarded(p), cards.count == 2, Set(cards).count == 2,
              cards.allSatisfy({ hands[p]!.contains($0) }) else { return false }
        hands[p]!.removeAll { cards.contains($0) }
        discards[p] = cards
        crib += cards
        if hasDiscarded(.human), hasDiscarded(.computer) { phase = .cutting }
        return true
    }

    // MARK: - The cut

    @discardableResult
    public mutating func cutStarter() -> Bool {
        guard phase == .cutting else { return false }
        let index = deck.count > 8 ? Int.random(in: 4..<(deck.count - 4), using: &rng) : 0
        let card = deck.remove(at: index)
        starter = card
        phase = .pegging
        log(.info, nonDealer, "\(nonDealer.name) \(nonDealer.verb("cut")) — the starter is \(card).")
        if card.rank == .jack {
            award(dealer, [ScoreItem(.heels, 2, [card])])
        }
        guard phase == .pegging else { return true }
        pegHands = hands
        turn = nonDealer
        resolvePegging()
        return true
    }

    // MARK: - The play

    public func canPlay(_ p: PlayerID) -> Bool {
        pegHands[p, default: []].contains { count + $0.value <= 31 }
    }

    public func playableCards(for p: PlayerID) -> [Card] {
        guard phase == .pegging, turn == p else { return [] }
        return pegHands[p, default: []].filter { count + $0.value <= 31 }
    }

    /// True when it's `p`'s turn, they hold cards, but none fit under 31 — they must announce "Go".
    public func needsGo(_ p: PlayerID) -> Bool {
        phase == .pegging && turn == p && !canPlay(p) && !pegHands[p, default: []].isEmpty
    }

    @discardableResult
    public mutating func play(_ card: Card, by p: PlayerID) -> Bool {
        guard phase == .pegging, turn == p, let index = pegHands[p]!.firstIndex(of: card),
              count + card.value <= 31 else { return false }
        pegHands[p]!.remove(at: index)
        currentPlays.append(PlayedCard(player: p, card: card))
        count += card.value
        lastPlayer = p
        log(.play, p, "\(p.name) \(p.verb("play")) \(card) — \(count)")

        award(p, Scoring.peggingItems(currentPlays.map(\.card)))
        guard phase == .pegging else { return true }

        if count == 31 { endCount() }
        turn = p.opponent
        resolvePegging()
        return true
    }

    @discardableResult
    public mutating func sayGo(by p: PlayerID) -> Bool {
        guard needsGo(p) else { return false }
        goSaid.insert(p)
        log(.go, p, "\(p.name) \(p.verb("say")) “Go”.")
        turn = p.opponent
        resolvePegging()
        return true
    }

    /// Advances automatic pegging transitions until a player has a decision to make.
    private mutating func resolvePegging() {
        while phase == .pegging {
            if pegHands[.human]!.isEmpty, pegHands[.computer]!.isEmpty {
                if !currentPlays.isEmpty, let last = lastPlayer {
                    award(last, [ScoreItem(.lastCard, 1, [currentPlays.last!.card])])
                    guard phase == .pegging else { return }
                }
                endCount()
                enterCounting(.nonDealerHand)
                return
            }

            let p = turn
            if canPlay(p) { return }

            if !canPlay(p.opponent) {
                // Nobody can play: the last player to lay a card pegs one for the go.
                let last = lastPlayer ?? p
                if !currentPlays.isEmpty {
                    award(last, [ScoreItem(.go, 1, [currentPlays.last!.card])])
                    guard phase == .pegging else { return }
                }
                endCount()
                turn = last.opponent
                continue
            }

            if pegHands[p]!.isEmpty || goSaid.contains(p) {
                turn = p.opponent
                continue
            }
            return // p has cards that don't fit and must say "Go".
        }
    }

    private mutating func endCount() {
        previousPlays += currentPlays
        currentPlays = []
        count = 0
        goSaid = []
    }

    // MARK: - The show

    private mutating func enterCounting(_ stage: CountStage) {
        guard let starter else { return }
        phase = .counting(stage)
        let player = stage == .nonDealerHand ? nonDealer : dealer
        let cards = stage == .crib ? crib : hands[player]!
        let items = Scoring.handItems(cards, starter: starter, isCrib: stage == .crib)
        let show = ShowResult(stage: stage, player: player, cards: cards, starter: starter, items: items)
        lastShow = show
        if show.total > 0 {
            award(player, points: show.total, text: "\(show.title): \(show.total)", showStage: stage)
        } else {
            log(.info, player, "\(show.title): nineteen (zero).", showStage: stage)
        }
    }

    /// Moves from one show stage to the next.
    @discardableResult
    public mutating func advanceCount() -> Bool {
        guard case let .counting(stage) = phase else { return false }
        switch stage {
        case .nonDealerHand: enterCounting(.dealerHand)
        case .dealerHand: enterCounting(.crib)
        case .crib: phase = .handOver
        }
        return true
    }

    @discardableResult
    public mutating func nextHand() -> Bool {
        guard phase == .handOver else { return false }
        dealer = dealer.opponent
        startHand()
        return true
    }

    // MARK: - Information for AI

    /// Cards `p` has not seen: everything except their own cards, the starter and cards played.
    public func unseenCards(for p: PlayerID) -> [Card] {
        var known = Set(hands[p, default: []] + discards[p, default: []])
        known.formUnion(pegHands[p, default: []])
        if let starter { known.insert(starter) }
        known.formUnion((currentPlays + previousPlays).map(\.card))
        return Card.fullDeck.filter { !known.contains($0) }
    }

    // MARK: - Results

    public enum Skunk: Sendable { case none, single, double }

    public var skunk: Skunk {
        guard let winner else { return .none }
        let loserScore = score(winner.opponent)
        if loserScore <= 60 { return .double }
        if loserScore <= 90 { return .single }
        return .none
    }

    // MARK: - Scoring helpers

    private mutating func award(_ p: PlayerID, _ items: [ScoreItem]) {
        let points = items.reduce(0) { $0 + $1.points }
        guard points > 0 else { return }
        let description = items.map { "\($0.title.lowercased()) for \($0.points)" }.joined(separator: ", ")
        award(p, points: points, text: "\(p.name): \(description.prefix(1).uppercased() + description.dropFirst())")
    }

    private mutating func award(_ p: PlayerID, points: Int, text: String, showStage: CountStage? = nil) {
        guard points > 0, phase != .gameOver else { return }
        previousScores[p] = scores[p]!
        scores[p] = min(Self.winningScore, scores[p]! + points)
        log(.score, p, text, points: points, showStage: showStage)
        if scores[p]! >= Self.winningScore {
            winner = p
            phase = .gameOver
            log(.win, p, p == .human ? "You win!" : "Computer wins.")
        }
    }

    private mutating func log(_ kind: GameEvent.Kind, _ player: PlayerID?, _ text: String, points: Int = 0, showStage: CountStage? = nil) {
        events.append(GameEvent(id: nextEventID, kind: kind, player: player, text: text, points: points, showStage: showStage))
        nextEventID += 1
    }
}
