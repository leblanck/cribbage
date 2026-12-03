import CribbageCore
import Foundation
import Observation

/// Owns the game state, drives the computer opponent with natural pauses, and keeps the 3D table in sync.
@Observable
@MainActor
final class GameController {
    private(set) var game = CribbageGame()
    private(set) var selection: [Card] = []
    private(set) var hovered: Int?

    var difficulty: Difficulty {
        didSet { UserDefaults.standard.set(difficulty.rawValue, forKey: "difficulty") }
    }

    private(set) var stats = Storage.loadStats()

    // Coach settings (persisted).
    var coachEnabled: Bool { didSet { UserDefaults.standard.set(coachEnabled, forKey: "coachEnabled") } }
    var coachDiscards: Bool { didSet { UserDefaults.standard.set(coachDiscards, forKey: "coachDiscards") } }
    var coachPegging: Bool { didSet { UserDefaults.standard.set(coachPegging, forKey: "coachPegging") } }
    @ObservationIgnored private var discardCache: (key: String, analysis: [DiscardAnalysis])?

    @ObservationIgnored let table = TableScene()
    @ObservationIgnored private var aiTask: Task<Void, Never>?
    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    @ObservationIgnored private var lastSoundedEvent = -1

    var soundOn: Bool {
        get { !muted }
        set { muted = !newValue; SoundEngine.shared.isMuted = muted }
    }
    private var muted = SoundEngine.shared.isMuted

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: ["coachEnabled": true, "coachDiscards": true, "coachPegging": true])
        difficulty = defaults.string(forKey: "difficulty").flatMap(Difficulty.init(rawValue:)) ?? .hard
        coachEnabled = defaults.bool(forKey: "coachEnabled")
        coachDiscards = defaults.bool(forKey: "coachDiscards")
        coachPegging = defaults.bool(forKey: "coachPegging")

        // Resume an unfinished game from last time, placing everything without animation.
        if let saved = Storage.loadGame() {
            game = saved.game
            lastSoundedEvent = saved.lastProcessedEvent
            refreshTable(animated: false)
            scheduleComputer()
        }
    }

    private var ai: CribbageAI { CribbageAI(difficulty: difficulty) }

    // MARK: Derived state for the UI

    var playable: Set<Card> { Set(game.playableCards(for: .human)) }

    var interactiveCards: Set<Card> {
        switch game.phase {
        case .discarding where !game.hasDiscarded(.human): Set(game.hands[.human]!)
        case .pegging where game.turn == .human: playable
        default: []
        }
    }

    var canDiscard: Bool { game.phase == .discarding && !game.hasDiscarded(.human) && selection.count == 2 }
    var humanCuts: Bool { game.phase == .cutting && game.nonDealer == .human }
    var humanMustGo: Bool { game.needsGo(.human) }

    // MARK: Actions

    func newGame() {
        aiTask?.cancel()
        var fresh = CribbageGame(seed: UInt64.random(in: 0...UInt64.max, using: &rng))
        fresh.startNewGame()
        selection = []
        hovered = nil
        lastSoundedEvent = -1
        // Gather everything back to the deck first so the deal animates from it.
        table.update(TableInput(game: CribbageGame(seed: 0)), animated: true)
        game = fresh
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            self?.gameChanged()
        }
    }

    func cardClicked(_ id: Int?) {
        guard let id, let card = Card(id: id) else { return }
        switch game.phase {
        case .discarding:
            guard !game.hasDiscarded(.human), game.hands[.human]!.contains(card) else { return }
            if let i = selection.firstIndex(of: card) {
                selection.remove(at: i)
            } else {
                if selection.count == 2 { selection.removeFirst() }
                selection.append(card)
            }
            SoundEngine.shared.play(.select)
            refreshTable()
        case .cutting:
            if humanCuts, game.deck.contains(card) { cut() }
        case .pegging:
            guard game.turn == .human, playable.contains(card) else { return }
            game.play(card, by: .human)
            gameChanged()
        default:
            break
        }
    }

    func hover(_ id: Int?) {
        let newValue = id.flatMap { Card(id: $0) }.flatMap { interactiveCards.contains($0) ? $0.id : nil }
        guard newValue != hovered else { return }
        hovered = newValue
        refreshTable()
    }

    func isClickable(_ id: Int?) -> Bool {
        guard let id, let card = Card(id: id) else { return false }
        if humanCuts { return game.deck.contains(card) }
        return interactiveCards.contains(card)
    }

    func selectDiscard(_ cards: [Card]) {
        guard game.phase == .discarding, !game.hasDiscarded(.human), cards.allSatisfy({ game.hands[.human]!.contains($0) }) else { return }
        selection = cards
        SoundEngine.shared.play(.select)
        refreshTable()
    }

    func resetStats() {
        stats = PlayerStatistics()
        Storage.saveStats(stats)
    }

    // MARK: Coach

    /// All fifteen discards for the human's current six cards, ranked (only while choosing).
    var discardAdvice: [DiscardAnalysis]? {
        guard coachEnabled, coachDiscards, game.phase == .discarding, !game.hasDiscarded(.human) else { return nil }
        return humanDiscardAnalysis()
    }

    /// How the human's discard compared with the best one, shown for the rest of the hand.
    var discardReview: (rank: Int, chosen: DiscardAnalysis, best: DiscardAnalysis)? {
        guard coachEnabled, coachDiscards, game.hasDiscarded(.human) else { return nil }
        switch game.phase {
        case .cutting, .pegging: break
        default: return nil
        }
        guard let analysis = humanDiscardAnalysis(),
              let index = analysis.firstIndex(where: { $0.matches(game.discards[.human]!) }) else { return nil }
        return (index + 1, analysis[index], analysis[0])
    }

    /// Ranked options for the human's play when it's their turn.
    var playAdvice: [PlayAnalysis]? {
        guard coachEnabled, coachPegging, game.phase == .pegging, game.turn == .human, !playable.isEmpty else { return nil }
        return CribbageAI(difficulty: .hard).analyzePlays(in: game, for: .human)
    }

    private func humanDiscardAnalysis() -> [DiscardAnalysis]? {
        let six = (game.hands[.human]! + game.discards[.human]!).sorted(by: Card.displayOrder)
        guard six.count == 6 else { return nil }
        let key = "\(game.handNumber)-\(game.dealer)-" + six.map { String($0.id) }.joined(separator: ",")
        if let cache = discardCache, cache.key == key { return cache.analysis }
        // Seed from the cards so the advice is stable for a given hand.
        var seeded = SeededGenerator(seed: six.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.id)) &* 1099511628211 })
        let analysis = CribbageAI(difficulty: .hard).analyzeDiscards(hand: six, isDealer: game.dealer == .human, samples: 800, using: &seeded)
        discardCache = (key, analysis)
        return analysis
    }

    func confirmDiscard() {
        guard canDiscard else { return }
        game.discard(selection, by: .human)
        selection = []
        gameChanged()
    }

    func cut() {
        guard game.phase == .cutting else { return }
        game.cutStarter()
        gameChanged()
    }

    func sayGo() {
        guard humanMustGo else { return }
        game.sayGo(by: .human)
        gameChanged()
    }

    func continueShow() {
        guard case .counting = game.phase else { return }
        game.advanceCount()
        if game.phase == .handOver { game.nextHand() }
        gameChanged()
    }

    /// Performs whatever the primary button currently represents (bound to Return).
    func primaryAction() {
        switch game.phase {
        case .discarding: confirmDiscard()
        case .cutting: if humanCuts { cut() }
        case .pegging: if humanMustGo { sayGo() }
        case .counting: continueShow()
        case .gameOver, .notStarted: newGame()
        case .handOver: break
        }
    }

    // MARK: Sync & computer turns

    private func refreshTable(animated: Bool = true) {
        table.update(TableInput(game: game, selection: selection, playable: playable,
                                interactive: interactiveCards, hovered: hovered), animated: animated)
    }

    private func gameChanged() {
        if let hovered, let card = Card(id: hovered), !interactiveCards.contains(card) { self.hovered = nil }
        refreshTable()
        processNewEvents()
        persist()
        scheduleComputer()
    }

    private func persist() {
        if game.phase == .gameOver || game.phase == .notStarted {
            Storage.clearGame()
        } else {
            Storage.saveGame(Storage.SavedGame(game: game, lastProcessedEvent: lastSoundedEvent))
        }
    }

    /// Plays sounds and records statistics for events that haven't been handled yet.
    private func processNewEvents() {
        let fresh = game.events.filter { $0.id > lastSoundedEvent }
        lastSoundedEvent = game.events.last?.id ?? lastSoundedEvent
        var statsChanged = false
        for event in fresh {
            if let stage = event.showStage, let show = game.lastShow, show.stage == stage {
                stats.recordShow(show)
                statsChanged = true
            }
            if event.kind == .win {
                stats.recordGame(game)
                statsChanged = true
            }
        }
        if statsChanged { Storage.saveStats(stats) }

        var delay = 0.0
        for event in fresh {
            switch event.kind {
            case .score:
                SoundEngine.shared.play(event.player == .human ? .scoreYou : .scoreComputer, after: delay)
                delay += 0.25
            case .go:
                SoundEngine.shared.play(.go, after: delay)
                delay += 0.25
            case .win:
                SoundEngine.shared.play(event.player == .human ? .win : .lose, after: delay + 0.5)
            case .info, .play:
                break
            }
        }
    }

    private func scheduleComputer() {
        aiTask?.cancel()
        let delay: Int
        switch game.phase {
        case .discarding where !game.hasDiscarded(.computer): delay = 900
        case .cutting where game.nonDealer == .computer: delay = 1000
        case .pegging where game.turn == .computer: delay = game.needsGo(.computer) ? 800 : 950
        default: return
        }
        aiTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled else { return }
            self?.computerAct()
        }
    }

    private func computerAct() {
        switch game.phase {
        case .discarding where !game.hasDiscarded(.computer):
            let toss = ai.chooseDiscard(hand: game.hands[.computer]!, isDealer: game.dealer == .computer, using: &rng)
            game.discard(toss, by: .computer)
        case .cutting where game.nonDealer == .computer:
            game.cutStarter()
        case .pegging where game.turn == .computer:
            if game.needsGo(.computer) {
                game.sayGo(by: .computer)
            } else if let card = ai.choosePlay(in: game, for: .computer, using: &rng) {
                game.play(card, by: .computer)
            }
        default:
            return
        }
        gameChanged()
    }
}
