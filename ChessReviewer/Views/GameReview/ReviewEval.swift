import Foundation

/// The review screen's evaluation-bar inputs, as pure functions.
///
/// The records carry mover-relative centipawns, so the views flip the sign
/// into White's frame; these functions own that arithmetic (and the mate
/// scale) so it is unit-testable instead of tangled in view state.
enum ReviewEval {
    /// The evaluation of the position on the board, from White's
    /// perspective: the played move's resulting position during playback,
    /// or the pre-move position while a training pause is up.
    ///
    /// - `lineEvalScore` / `lineFen`: an explored step's own engine result
    ///   (raw search score, from the position's side-to-move frame) and its
    ///   FEN. Takes precedence when present.
    /// - `paused`: a training pause is showing the PRE-move position, so
    ///   the paused ply's assessment contributes its BEFORE evaluation.
    /// - `trainingAssessment`: the paused ply's assessment (nil-aware: a
    ///   training pause without an assessment reads 0, matching the view's
    ///   original guard).
    /// - `assessment`: the current main-line ply's assessment (playback).
    static func evalCp(
        lineEvalScore: Int32?,
        lineFen: String?,
        paused: Bool,
        trainingAssessment: MoveAssessment?,
        assessment: MoveAssessment?
    ) -> Int {
        if let score = lineEvalScore, let fen = lineFen {
            // The search score is from the position's side-to-move
            // perspective; flip it to White's frame for the bar.
            return sideToMove(fen) == "w" ? Int(score) : -Int(score)
        }
        let chosen = paused ? trainingAssessment : assessment
        guard let a = chosen else { return 0 }
        let cp = paused ? a.evalBeforeCp : a.evalAfterCp
        return a.color == "w" ? Int(cp) : -Int(cp)
    }

    /// Moves until mate for the position on screen, for the bar's "M3"
    /// label: explored positions carry the engine's mate distance directly;
    /// game-line assessments carry it inside the normalized ±9000+ scale.
    ///
    /// - `lineMode`: an explored step is on screen. Its mate distance is
    ///   the only source then — a step still searching (nil/0) reports no
    ///   mate rather than falling back to the main line's assessment.
    static func mateIn(
        lineMode: Bool,
        lineEvalMate: Int32?,
        paused: Bool,
        assessment: MoveAssessment?
    ) -> Int? {
        if lineMode {
            guard let mate = lineEvalMate, mate != 0 else { return nil }
            return Int(abs(mate))
        }
        guard !paused, let a = assessment else { return nil }
        let cp = Int(a.evalAfterCp)
        guard abs(cp) >= 9000 else { return nil }
        let mate = abs(cp) - 9000
        // 0 means "mated in 0" — the position on screen is already
        // checkmate; there is no count to show and the bar renders a
        // plain "M" for that.
        return mate > 0 ? mate : nil
    }

    /// Maps the evaluation to the bar's white share with a logistic curve;
    /// mate-scale values saturate the bar at either end.
    static func whiteShare(centipawns: Int) -> Double {
        1.0 / (1.0 + exp(-Double(centipawns) / 300.0))
    }

    /// The FEN's side to move ("w"/"b"); defaults to "w" when unreadable.
    static func sideToMove(_ fen: String) -> String {
        fen.split(separator: " ").dropFirst().first.map(String.init) ?? "w"
    }

    /// Win share (0...1) for the side TO MOVE, given that side's own
    /// search result. The sigmoid of a side-relative score IS that side's
    /// win share — by the symmetry 1 − sigmoid(−x) = sigmoid(x) — so there
    /// is no frame to flip into and no color to pass: flipping into
    /// White's frame (the first version did) reported the OPPONENT's share
    /// for Black, which is exactly the inversion the puzzle panel showed.
    /// This is the position's own value, which for the best move IS the
    /// value of best play. Mate resolves to 1 (the side to move delivers
    /// it) or 0.
    static func sideWinShare(score: Int32, mate: Int32) -> Double? {
        if mate != 0 { return mate > 0 ? 1 : 0 }
        return whiteShare(centipawns: Int(score))
    }

    /// Display label for a position's evaluation from the side that just
    /// moved ("+1.2", "-0.4", "+M3"), given the raw search result of the
    /// resulting position — whose side to move is the OPPONENT, so the score
    /// and the mate sign both flip into the mover's frame.
    static func evalLabel(afterScore: Int32, afterMate: Int32) -> String {
        if afterMate != 0 {
            let n = max(abs(Int(afterMate)), 1)
            return afterMate < 0 ? "+M\(n)" : "-M\(n)"
        }
        return evalLabel(moverCp: -afterScore)
    }

    /// Display label from a mover-relative, mate-normalised centipawn
    /// value (the stored-analysis form: |cp| >= 9000 encodes a mate in
    /// |cp| - 9000, positive when the mover delivers it).
    static func evalLabel(moverCp: Int32) -> String {
        let cp = Int(moverCp)
        if abs(cp) >= 9000 {
            let n = max(abs(cp) - 9000, 1)
            return cp > 0 ? "+M\(n)" : "-M\(n)"
        }
        return String(format: "%@%.1f", cp >= 0 ? "+" : "-", abs(Double(cp)) / 100.0)
    }

    /// Win share (0...1) for the side that JUST moved, given the resulting
    /// position's search result — whose side-to-move is the OPPONENT, so the
    /// mover's share is the sigmoid of the flipped score (same symmetry as
    /// `sideWinShare`; no color parameter, and none needed — flipping into
    /// White's frame reported the opponent's share for Black). Mate scores
    /// resolve to 1 (the mover delivered the mate) or 0.
    static func moverWinShare(afterScore: Int32, afterMate: Int32) -> Double? {
        if afterMate != 0 { return afterMate < 0 ? 1 : 0 }
        return whiteShare(centipawns: -Int(afterScore))
    }
}