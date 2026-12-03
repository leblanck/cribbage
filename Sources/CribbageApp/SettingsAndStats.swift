import CribbageCore
import SwiftUI

// MARK: - Settings (⌘,)

struct SettingsView: View {
    @Bindable var controller: GameController

    var body: some View {
        Form {
            Section("Game") {
                Picker("Computer difficulty", selection: $controller.difficulty) {
                    ForEach(Difficulty.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Sound effects", isOn: $controller.soundOn)
            }
            Section {
                Toggle("Coach mode", isOn: $controller.coachEnabled)
                Toggle("Suggest discards", isOn: $controller.coachDiscards)
                    .disabled(!controller.coachEnabled)
                    .padding(.leading, 16)
                Toggle("Pegging hints", isOn: $controller.coachPegging)
                    .disabled(!controller.coachEnabled)
                    .padding(.leading, 16)
            } header: {
                Text("Coach")
            } footer: {
                Text("The coach uses the same analysis as the Hard computer: discards are ranked by expected points over every possible starter, and plays by points now versus the computer's likely reply. It only uses information you can see.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Statistics window

struct StatsView: View {
    let controller: GameController
    @State private var confirmReset = false

    var body: some View {
        let s = controller.stats
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text("Statistics").font(.custom("Georgia", size: 26).weight(.bold))
                Spacer()
                Button("Reset…", role: .destructive) { confirmReset = true }
                    .disabled(s == PlayerStatistics())
            }

            HStack(spacing: 12) {
                tile("Games", "\(s.gamesPlayed)")
                tile("Won", "\(s.wins)")
                tile("Win rate", s.winRate.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                tile("Streak", streak(s))
            }

            group("Record") {
                row("Wins / losses", "\(s.wins) – \(s.losses)")
                row("Longest win streak", "\(s.longestWinStreak)")
                row("Average margin", s.averageMargin.map { String(format: "%+.1f", $0) } ?? "—")
                row("Skunks given", "\(s.skunksGiven)" + (s.doubleSkunksGiven > 0 ? " (+\(s.doubleSkunksGiven) double)" : ""))
                row("Times skunked", "\(s.skunksTaken)" + (s.doubleSkunksTaken > 0 ? " (+\(s.doubleSkunksTaken) double)" : ""))
            }

            group("Hands") {
                row("Hands counted", "\(s.handsCounted)")
                row("Average hand", s.averageHand.map { String(format: "%.1f", $0) } ?? "—")
                row("Average crib", s.averageCrib.map { String(format: "%.1f", $0) } ?? "—")
                row("Zero hands (“nineteens”)", "\(s.zeroHands)")
                HStack {
                    Text("Best hand").foregroundStyle(.secondary)
                    Spacer()
                    if let best = s.bestHand {
                        HStack(spacing: 3) {
                            ForEach(best.cards, id: \.self) { CardChip(card: $0) }
                            Text("+").foregroundStyle(.secondary)
                            CardChip(card: best.starter)
                            Text("\(best.points)\(best.isCrib ? " (crib)" : "")").fontWeight(.bold).padding(.leading, 4)
                        }
                    } else {
                        Text("—")
                    }
                }
            }

            Text("Games abandoned with New Game aren't counted.")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .padding(24)
        .frame(width: 460)
        .confirmationDialog("Reset all statistics?", isPresented: $confirmReset) {
            Button("Reset Statistics", role: .destructive) { controller.resetStats() }
        } message: {
            Text("This can't be undone.")
        }
    }

    private func streak(_ s: PlayerStatistics) -> String {
        if s.currentStreak > 0 { return "W\(s.currentStreak)" }
        if s.currentStreak < 0 { return "L\(-s.currentStreak)" }
        return "—"
    }

    private func tile(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.custom("Georgia", size: 24).weight(.bold)).monospacedDigit()
            Text(label.uppercased()).font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5)))
    }

    private func group(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.5).foregroundStyle(.secondary)
            VStack(spacing: 7) { content() }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.35)))
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium).monospacedDigit()
        }
    }
}
