import CribbageCore
import SwiftUI

extension PlayerID {
    var color: Color { Color(nsColor: Palette.color(self)) }
}

private let serif = "Georgia"

struct ContentView: View {
    let controller: GameController

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .top) {
                TableView(controller: controller)
                PromptPill(controller: controller)
                    .padding(.top, 14)
                ToastLayer(events: controller.game.events)
                if controller.game.phase == .gameOver {
                    GameOverCard(controller: controller)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            Sidebar(controller: controller)
                .frame(width: 300)
        }
        .frame(minWidth: 1180, minHeight: 740)
        .background(Color.black)
        .animation(.spring(duration: 0.35), value: controller.game.phase)
        .onAppear {
            if controller.game.phase == .notStarted { controller.newGame() }
        }
    }
}

// MARK: - Prompt

struct PromptPill: View {
    let controller: GameController
    private var game: CribbageGame { controller.game }

    var body: some View {
        HStack(spacing: 16) {
            if game.phase == .pegging {
                VStack(spacing: -2) {
                    Text("COUNT").font(.system(size: 9, weight: .bold)).tracking(1.5).foregroundStyle(.secondary)
                    Text("\(game.count)")
                        .font(.custom(serif, size: 30).weight(.bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: game.count)
                }
                .frame(minWidth: 52)
                Divider().frame(height: 34)
            }
            Text(message)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let (label, enabled) = primaryButton {
                Button(label) { controller.primaryAction() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(Color(red: 0.72, green: 0.52, blue: 0.2))
                    .disabled(!enabled)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
        .environment(\.colorScheme, .dark)
        .animation(.snappy, value: message)
    }

    private var message: String {
        switch game.phase {
        case .notStarted: return "Welcome to Cribbage."
        case .discarding:
            if game.hasDiscarded(.human) { return "Waiting for the computer to discard…" }
            let whose = game.dealer == .human ? "your" : "the computer's"
            return "Choose two cards for \(whose) crib (\(controller.selection.count)/2)"
        case .cutting:
            return controller.humanCuts ? "Cut the deck for the starter card — click the deck." : "The computer is cutting the deck…"
        case .pegging:
            if game.turn == .human {
                return controller.humanMustGo ? "You can't play under 31." : "Your play — click a card."
            }
            return "Computer is thinking…"
        case let .counting(stage):
            guard let show = game.lastShow else { return "" }
            let next = stage == .crib ? "" : ""
            return "\(show.title): \(show.total) point\(show.total == 1 ? "" : "s")\(next)"
        case .handOver: return ""
        case .gameOver: return game.winner == .human ? "You win!" : "The computer wins."
        }
    }

    private var primaryButton: (String, Bool)? {
        switch game.phase {
        case .discarding where !game.hasDiscarded(.human): return ("Send to Crib", controller.canDiscard)
        case .cutting where controller.humanCuts: return ("Cut", true)
        case .pegging where controller.humanMustGo: return ("Go", true)
        case let .counting(stage): return (stage == .crib ? "Next Hand" : "Continue", true)
        default: return nil
        }
    }
}

// MARK: - Sidebar

struct Sidebar: View {
    let controller: GameController
    @Environment(\.openWindow) private var openWindow
    private var game: CribbageGame { controller.game }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("CRIBBAGE")
                .font(.custom(serif, size: 20).weight(.bold))
                .tracking(4)
                .foregroundStyle(Color(red: 0.88, green: 0.72, blue: 0.4))
                .frame(maxWidth: .infinity)
                .padding(.top, 6)

            VStack(spacing: 8) {
                ScoreRow(player: .human, game: game)
                ScoreRow(player: .computer, game: game)
            }

            if let starter = game.starter {
                HStack {
                    Text("Starter").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    CardChip(card: starter)
                }
            }

            CoachPanel(controller: controller)

            Group {
                if case .counting = game.phase, let show = game.lastShow {
                    ShowBreakdown(show: show)
                } else {
                    EventLog(events: game.events)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)

            VStack(alignment: .leading, spacing: 8) {
                Picker("Computer", selection: Binding(get: { controller.difficulty }, set: { controller.difficulty = $0 })) {
                    ForEach(Difficulty.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                HStack(spacing: 8) {
                    Button {
                        controller.newGame()
                    } label: {
                        Label("New Game", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity)
                    }
                    Button {
                        controller.soundOn.toggle()
                    } label: {
                        Image(systemName: controller.soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .frame(width: 22)
                    }
                    .help(controller.soundOn ? "Mute sound effects" : "Unmute sound effects")
                    Button {
                        openWindow(id: "stats")
                    } label: {
                        Image(systemName: "chart.bar.fill").frame(width: 22)
                    }
                    .help("Statistics")
                    SettingsLink {
                        Image(systemName: "gearshape.fill").frame(width: 22)
                    }
                    .help("Settings")
                }
                .controlSize(.large)
            }
        }
        .padding(16)
        .background(
            LinearGradient(colors: [Color(red: 0.11, green: 0.09, blue: 0.08), Color(red: 0.07, green: 0.06, blue: 0.05)],
                           startPoint: .top, endPoint: .bottom)
        )
        .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.08)).frame(width: 1) }
        .environment(\.colorScheme, .dark)
    }
}

struct ScoreRow: View {
    let player: PlayerID
    let game: CribbageGame

    var body: some View {
        let score = game.score(player)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Circle().fill(player.color).frame(width: 10, height: 10)
                    .shadow(color: player.color.opacity(0.7), radius: 4)
                Text(player == .human ? "You" : "Computer").font(.system(size: 14, weight: .semibold))
                if game.phase != .notStarted, game.dealer == player {
                    Text("DEALER")
                        .font(.system(size: 9, weight: .heavy)).tracking(1)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(.white.opacity(0.14)))
                }
                Spacer()
                Text("\(score)")
                    .font(.custom(serif, size: 28).weight(.bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: score)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule().fill(player.color.gradient)
                        .frame(width: geo.size.width * CGFloat(score) / 121)
                        .animation(.spring(duration: 0.6), value: score)
                    // Skunk lines at 61 and 91.
                    ForEach([61, 91], id: \.self) { mark in
                        Rectangle().fill(.white.opacity(0.25)).frame(width: 1)
                            .offset(x: geo.size.width * CGFloat(mark) / 121)
                    }
                }
            }
            .frame(height: 5)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(game.turn == player && game.phase == .pegging ? player.color.opacity(0.7) : .clear, lineWidth: 1.5))
    }
}

struct CardChip: View {
    let card: Card
    var body: some View {
        Text(card.description)
            .font(.system(size: 12, weight: .bold, design: .serif))
            .foregroundStyle(card.suit.isRed ? Color(red: 0.78, green: 0.1, blue: 0.14) : Color(white: 0.1))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.97)))
    }
}

struct ShowBreakdown: View {
    let show: ShowResult

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(show.title).font(.custom(serif, size: 17).weight(.bold))
                Spacer()
                Text("\(show.total)").font(.custom(serif, size: 22).weight(.bold)).foregroundStyle(show.player.color)
            }
            HStack(spacing: 4) {
                ForEach(show.cards, id: \.self) { CardChip(card: $0) }
                Text("+").foregroundStyle(.secondary)
                CardChip(card: show.starter)
            }
            Divider()
            if show.items.isEmpty {
                Text("Nineteen — no points.").foregroundStyle(.secondary).font(.callout)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(show.items.enumerated()), id: \.offset) { _, item in
                        HStack(spacing: 6) {
                            Text(item.title).font(.system(size: 12, weight: .medium)).frame(width: 82, alignment: .leading)
                            HStack(spacing: 2) { ForEach(item.cards, id: \.self) { CardChip(card: $0) } }
                            Spacer(minLength: 2)
                            Text("+\(item.points)").font(.system(size: 12, weight: .bold)).monospacedDigit()
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.05)))
    }
}

struct EventLog: View {
    let events: [GameEvent]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("LOG").font(.system(size: 10, weight: .bold)).tracking(1.5).foregroundStyle(.secondary)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(events.suffix(80)) { event in
                            HStack(alignment: .top, spacing: 6) {
                                Circle().fill(event.player?.color ?? .gray).frame(width: 6, height: 6).padding(.top, 5)
                                Text(event.text)
                                    .font(.system(size: 12, weight: event.kind == .score || event.kind == .win ? .semibold : .regular))
                                    .foregroundStyle(event.kind == .play ? .secondary : .primary)
                                Spacer(minLength: 0)
                                if event.points > 0 {
                                    Text("+\(event.points)").font(.system(size: 11, weight: .bold)).foregroundStyle(event.player?.color ?? .primary)
                                }
                            }
                            .id(event.id)
                        }
                    }
                }
                .onChange(of: events.last?.id) { _, id in
                    withAnimation { proxy.scrollTo(id, anchor: .bottom) }
                }
                .onAppear {
                    // Show the latest entries straight away, e.g. after resuming a saved game.
                    DispatchQueue.main.async { proxy.scrollTo(events.last?.id, anchor: .bottom) }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.05)))
    }
}

// MARK: - Toasts for scoring and "Go"

struct ToastLayer: View {
    let events: [GameEvent]
    @State private var shown: GameEvent?
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        VStack {
            Spacer()
            if let shown {
                HStack(spacing: 10) {
                    if shown.points > 0 {
                        Text("+\(shown.points)").font(.custom(serif, size: 24).weight(.bold)).foregroundStyle(shown.player?.color ?? .white)
                    }
                    Text(shown.text).font(.system(size: 15, weight: .semibold))
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .environment(\.colorScheme, .dark)
                .shadow(radius: 10)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(shown.id)
            }
            Spacer().frame(height: 250)
        }
        .allowsHitTesting(false)
        .animation(.spring(duration: 0.35), value: shown?.id)
        .onChange(of: events.last?.id) { _, _ in
            guard let event = events.last(where: { $0.kind == .score || $0.kind == .go }),
                  event.id > (shown?.id ?? -1), events.suffix(4).contains(event) else { return }
            if case .score = event.kind, event.text.contains("hand:") || event.text.contains("crib:") { return }
            shown = event
            hideTask?.cancel()
            hideTask = Task {
                try? await Task.sleep(for: .seconds(1.8))
                if !Task.isCancelled { shown = nil }
            }
        }
    }
}

// MARK: - Game over

struct GameOverCard: View {
    let controller: GameController

    var body: some View {
        let game = controller.game
        let human = game.winner == .human
        VStack(spacing: 14) {
            Text(human ? "You win!" : "Computer wins")
                .font(.custom(serif, size: 38).weight(.bold))
                .foregroundStyle(human ? Color(red: 0.95, green: 0.8, blue: 0.45) : .white)
            Text("\(game.score(.human)) – \(game.score(.computer))")
                .font(.custom(serif, size: 22)).monospacedDigit()
            switch game.skunk {
            case .double: Text(human ? "Double skunk! 🦨🦨" : "You were double-skunked.").foregroundStyle(.secondary)
            case .single: Text(human ? "Skunk! 🦨" : "You were skunked.").foregroundStyle(.secondary)
            case .none: EmptyView()
            }
            Button("Play Again") { controller.newGame() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(Color(red: 0.72, green: 0.52, blue: 0.2))
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 48).padding(.vertical, 32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.15)))
        .shadow(color: .black.opacity(0.5), radius: 30)
        .environment(\.colorScheme, .dark)
    }
}
