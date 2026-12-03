import CribbageCore
import SwiftUI

private let gold = Color(red: 0.88, green: 0.72, blue: 0.4)

private func fmt(_ v: Double) -> String { String(format: "%.1f", v) }
private func signed(_ v: Double) -> String { (v >= 0 ? "+" : "−") + String(format: "%.1f", abs(v)) }

/// Sidebar panel showing the coach's discard ranking, discard review, or pegging hints.
struct CoachPanel: View {
    let controller: GameController

    var body: some View {
        if let advice = controller.discardAdvice {
            panel { DiscardAdviceView(controller: controller, advice: advice) }
        } else if let advice = controller.playAdvice, advice.count > 1 {
            panel { PlayAdviceView(advice: advice) }
        } else if let review = controller.discardReview {
            panel { DiscardReviewView(review: review) }
        }
    }

    private func panel(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "graduationcap.fill").font(.system(size: 10))
                Text("COACH").font(.system(size: 10, weight: .bold)).tracking(1.5)
            }
            .foregroundStyle(gold)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(gold.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(gold.opacity(0.25)))
    }
}

private struct DiscardAdviceView: View {
    let controller: GameController
    let advice: [DiscardAnalysis]

    var body: some View {
        let selected = controller.selection.count == 2 ? advice.firstIndex { $0.matches(controller.selection) } : nil
        VStack(alignment: .leading, spacing: 6) {
            Text("Best discards — expected points").font(.caption).foregroundStyle(.secondary)
            ForEach(Array(advice.prefix(4).enumerated()), id: \.element.id) { index, option in
                row(index: index, option: option, isSelected: selected == index)
            }
            if let selected, selected >= 4 {
                Divider().opacity(0.5)
                row(index: selected, option: advice[selected], isSelected: true)
                Text("\(signed(advice[selected].value - advice[0].value)) vs. the best option")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func row(index: Int, option: DiscardAnalysis, isSelected: Bool) -> some View {
        Button {
            controller.selectDiscard(option.toss)
        } label: {
            HStack(spacing: 6) {
                Text("\(index + 1)").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary).frame(width: 14)
                HStack(spacing: 2) { ForEach(option.toss, id: \.self) { CardChip(card: $0) } }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(fmt(option.value)).font(.system(size: 13, weight: .bold)).monospacedDigit()
                    Text("hand \(fmt(option.handEV)) · crib \(signed(option.isDealer ? option.cribEV : -option.cribEV))")
                        .font(.system(size: 9)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? gold.opacity(0.18) : .white.opacity(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? gold.opacity(0.6) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Select \(option.toss.map(\.description).joined(separator: " ")) to throw")
    }
}

private struct DiscardReviewView: View {
    let review: (rank: Int, chosen: DiscardAnalysis, best: DiscardAnalysis)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if review.rank == 1 {
                Label("You found the best discard.", systemImage: "checkmark.seal.fill")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
            } else {
                HStack(spacing: 4) {
                    Text("Your discard").font(.system(size: 12))
                    ForEach(review.chosen.toss, id: \.self) { CardChip(card: $0) }
                    Text("#\(review.rank) of 15").font(.system(size: 12, weight: .semibold))
                }
                HStack(spacing: 4) {
                    Text("Best was").font(.system(size: 12)).foregroundStyle(.secondary)
                    ForEach(review.best.toss, id: \.self) { CardChip(card: $0) }
                    Text("(\(signed(review.chosen.value - review.best.value)) pts)").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct PlayAdviceView: View {
    let advice: [PlayAnalysis]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(advice.enumerated()), id: \.element.id) { index, option in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: index == 0 ? "star.fill" : "circle")
                            .font(.system(size: index == 0 ? 10 : 5))
                            .foregroundStyle(index == 0 ? gold : .secondary)
                            .frame(width: 12)
                        CardChip(card: option.card)
                        if option.points > 0 {
                            Text("+\(option.points) now").font(.system(size: 11, weight: .bold)).foregroundStyle(.green)
                        }
                        Spacer(minLength: 2)
                        Text(option.risk < 0.05 ? "safe" : "risk \(fmt(option.risk))")
                            .font(.system(size: 11)).monospacedDigit()
                            .foregroundStyle(option.risk >= 0.95 ? Color.orange : .secondary)
                    }
                    if index == 0 || option.risk >= 0.95 {
                        Group {
                            if let threat = option.threat, option.risk >= 0.3 {
                                Text(threat.summary.prefix(1).uppercased() + threat.summary.dropFirst())
                            } else if !option.scoring.isEmpty {
                                Text(option.scoring.map(\.title).joined(separator: " + "))
                            } else if let note = option.notes.first {
                                Text(note)
                            }
                        }
                        .font(.system(size: 10)).foregroundStyle(.secondary).padding(.leading, 18)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
