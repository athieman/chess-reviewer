import SwiftUI

/// The "find the better move" panel shown under the board during a training
/// pause: the question while the user is thinking, then the three-move
/// comparison (the guess, the best move, and the move played in the game —
/// each classified, with win shares, like the puzzle panel) after a guess.
struct TrainingPanelView: View {
    let session: TrainingSession
    /// Precomputed question text — it depends on the game and player
    /// context, which live on the review screen.
    let questionText: String
    let onSkip: () -> Void
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch session.phase {
            case .asking:
                Label("Try to find a better move.", systemImage: "figure.wave")
                    .font(.headline)
                Text(questionText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

            case .result:
                if session.rows.isEmpty {
                    // The engine is still searching the guess's position.
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Evaluating…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    // The three moves side by side: the guess, the best, and
                    // the one played in the game — classified, with win
                    // shares from the player's side.
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(session.rows) { row in
                            evaluationRow(row)
                        }
                    }
                }
            }

            HStack {
                if case .asking = session.phase {
                    Button("Skip") { onSkip() }
                        .font(.subheadline)
                } else {
                    Spacer()
                    Button {
                        onContinue()
                    } label: {
                        Text("Continue").bold()
                    }
                    .buttonStyle(.borderedProminent)
                    .font(.subheadline)
                }
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.gold.opacity(0.25), lineWidth: 1))
    }

    /// One row of the three-move comparison: title, move, classification,
    /// the position's evaluation after the move (the "what if" number),
    /// and the win share from the player's side.
    private func evaluationRow(_ row: TrainingMoveRow) -> some View {
        HStack(spacing: 8) {
            Text(row.title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
            Text(row.san)
                .font(.subheadline.weight(.medium))
            if let classification = row.classification {
                classificationChip(classification)
            }
            Spacer()
            if let postEval = row.postEval {
                Text(postEval)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if let win = row.win {
                Text("Win \(Int((win * 100).rounded()))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    /// A classification chip in the review screen's visual language.
    private func classificationChip(_ classification: MoveClassification) -> some View {
        Text(classification.symbol.isEmpty
             ? classification.label
             : "\(classification.symbol) \(classification.label)")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(classification.tint.opacity(0.15), in: Capsule())
            .foregroundStyle(classification.tint)
    }

}