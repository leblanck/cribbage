import AppKit
import CribbageCore
import SceneKit
import SwiftUI

@main
enum Main {
    @MainActor static func main() {
        let args = CommandLine.arguments
        if args.contains("--write-demo-save") {
            SnapshotTool.writeDemoSave()
            return
        }
        if let i = args.firstIndex(of: "--coach-snapshot"), i + 1 < args.count {
            SnapshotTool.renderPeggingCoach(output: args[i + 1])
            return
        }
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            let stage = args.firstIndex(of: "--stage").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "pegging"
            SnapshotTool.run(output: args[i + 1], stage: stage)
            return
        }
        CribbageApp.main()
    }
}

struct CribbageApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var controller = GameController()

    var body: some Scene {
        Window("Cribbage", id: "main") {
            ContentView(controller: controller)
        }
        .defaultSize(width: 1440, height: 900)
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Game") { controller.newGame() }.keyboardShortcut("n")
            }
            CommandGroup(after: .newItem) {
                StatsMenuItem()
            }
            CommandMenu("Game") {
                Picker("Difficulty", selection: Binding(get: { controller.difficulty }, set: { controller.difficulty = $0 })) {
                    ForEach(Difficulty.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Sound Effects", isOn: Binding(get: { controller.soundOn }, set: { controller.soundOn = $0 }))
                Toggle("Coach Mode", isOn: Binding(get: { controller.coachEnabled }, set: { controller.coachEnabled = $0 }))
            }
        }

        Window("Statistics", id: "stats") {
            StatsView(controller: controller)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        Settings {
            SettingsView(controller: controller)
        }
    }
}

private struct StatsMenuItem: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Statistics") { openWindow(id: "stats") }.keyboardShortcut("s", modifiers: [.command, .shift])
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Lets `swift run` behave like a proper foreground app even without a bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Renders the 3D table offscreen to a PNG for a scripted game state (used for visual checks).
@MainActor
enum SnapshotTool {
    static func run(output: String, stage: String) {
        var game = CribbageGame(seed: 2024)
        var rng = SeededGenerator(seed: 9)
        let ai = CribbageAI(difficulty: .hard)
        game.startNewGame(firstDealer: .computer)
        var selection: [Card] = []

        if stage == "discard" {
            selection = Array(game.hands[.human]!.prefix(2))
        } else {
            for p in PlayerID.allCases {
                game.discard(ai.chooseDiscard(hand: game.hands[p]!, isDealer: game.dealer == p, using: &rng), by: p)
            }
            game.cutStarter()
            let plays = stage == "pegging" ? 5 : 100
            var n = 0
            while game.phase == .pegging, n < plays {
                let p = game.turn
                if game.needsGo(p) { game.sayGo(by: p) } else { game.play(ai.choosePlay(in: game, for: p, using: &rng)!, by: p) }
                n += 1
            }
            if stage == "crib" { game.advanceCount(); game.advanceCount() }
        }

        let table = TableScene()
        table.update(TableInput(game: game, selection: selection, playable: Set(game.playableCards(for: .human))), animated: false)
        if CommandLine.arguments.contains("--score-labels") {
            // Show what the floating "+N" labels look like, frozen mid-flight.
            table.showScoreLabel(points: 2, for: .human, atScore: game.score(.human), animated: false)
            table.showScoreLabel(points: 12, for: .computer, atScore: game.score(.computer), animated: false)
        }

        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = table.scene
        renderer.pointOfView = table.cameraNode
        let args = CommandLine.arguments
        let size = args.firstIndex(of: "--size").flatMap { i -> CGSize? in
            let parts = args[i + 1].split(separator: "x").compactMap { Double($0) }
            return parts.count == 2 ? CGSize(width: parts[0], height: parts[1]) : nil
        } ?? CGSize(width: 1140, height: 900)
        table.fitCamera(aspect: size.width / size.height)
        let image = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: output))
        print("wrote \(output) — phase \(game.phase), scores \(game.scores)")
    }

    /// Writes a saved game paused at a photogenic moment (mid-game, your turn to peg with choices),
    /// so launching the app opens straight into it. Used for README screenshots.
    static func writeDemoSave() {
        let ai = CribbageAI(difficulty: .hard)
        for seed in UInt64(1)...500 {
            var rng = SeededGenerator(seed: seed)
            var game = CribbageGame(seed: seed)
            game.startNewGame(firstDealer: .computer)
            // Play whole hands until both players are well around the board.
            while game.phase != .gameOver, min(game.score(.human), game.score(.computer)) < 35 || game.phase != .discarding {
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
                default: break
                }
            }
            guard game.phase == .discarding, max(game.score(.human), game.score(.computer)) < 80 else { continue }
            for p in PlayerID.allCases {
                game.discard(ai.chooseDiscard(hand: game.hands[p]!, isDealer: game.dealer == p, using: &rng), by: p)
            }
            game.cutStarter()
            // Advance the play until it's the human's turn with a real choice and cards on the table.
            var steps = 0
            while game.phase == .pegging, steps < 12 {
                if game.turn == .human, game.currentPlays.count >= 2, ai.analyzePlays(in: game, for: .human).count >= 2 { break }
                let p = game.turn
                if game.needsGo(p) { game.sayGo(by: p) } else { game.play(ai.choosePlay(in: game, for: p, using: &rng)!, by: p) }
                steps += 1
            }
            guard game.phase == .pegging, game.turn == .human, game.currentPlays.count >= 2,
                  ai.analyzePlays(in: game, for: .human).count >= 2 else { continue }
            Storage.saveGame(Storage.SavedGame(game: game, lastProcessedEvent: game.events.last?.id ?? -1))
            print("wrote demo save (seed \(seed)): scores \(game.score(.human))–\(game.score(.computer)), count \(game.count)")
            return
        }
        print("no suitable demo position found")
    }

    /// Renders the pegging-hint panel for a scripted position where the human has a real choice.
    static func renderPeggingCoach(output: String) {
        var rng = SeededGenerator(seed: 4)
        let ai = CribbageAI(difficulty: .hard)
        for seed in UInt64(1)...200 {
            var game = CribbageGame(seed: seed)
            game.startNewGame(firstDealer: .computer)
            for p in PlayerID.allCases {
                game.discard(ai.chooseDiscard(hand: game.hands[p]!, isDealer: game.dealer == p, using: &rng), by: p)
            }
            game.cutStarter()
            // Let the computer reply once so there is a count to react to.
            game.play(game.playableCards(for: .human)[0], by: .human)
            guard game.phase == .pegging, game.turn == .computer, let c = ai.choosePlay(in: game, for: .computer, using: &rng) else { continue }
            game.play(c, by: .computer)
            let analysis = ai.analyzePlays(in: game, for: .human)
            guard game.turn == .human, analysis.count >= 3, analysis.contains(where: { $0.risk >= 1 }) else { continue }
            let view = VStack(alignment: .leading, spacing: 8) {
                Text("Count \(game.count) · played: " + game.currentPlays.map(\.card.description).joined(separator: " "))
                    .font(.caption).foregroundStyle(.secondary)
                PlayAdviceView(advice: analysis)
            }
            .padding(12).frame(width: 268).background(Color(white: 0.1)).environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            if let image = renderer.nsImage, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: output))
                print("wrote \(output) — seed \(seed)")
            }
            return
        }
    }
}
