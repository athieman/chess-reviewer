import Foundation

/// One of the player's brilliant moves across their analyzed library —
/// the raw material for the Brilliant gallery.
struct BrilliantMoveEntry: Identifiable {
    var id: String { "\(game.id)#\(ply)" }
    let game: GameRecord
    /// 1-based ply of the brilliant move in the game.
    let ply: Int
    /// The move's SAN.
    let san: String
    /// The engine's celebration-grade explanation of why the sacrifice was
    /// sound. Nil on analyses stored before explanations existed.
    let explanation: String?
}

/// Collection of the player's own brilliant moves. Pure over the analysis
/// records so the filtering and ordering are unit-tested; the IO shell lives
/// in `AppModel.brilliantMoves`.
enum BrilliantMoves {
    /// Every ply classified Brilliant that the PLAYER played (the opponent's
    /// brilliants are not "your" moves), newest games first, chronological
    /// within a game.
    static func collect(
        _ results: [(game: GameRecord, analysis: GameAnalysis)],
        username: String
    ) -> [BrilliantMoveEntry] {
        var entries: [BrilliantMoveEntry] = []
        for (game, analysis) in results {
            guard let playerColor = game.color(of: username)?.lowercased() else { continue }
            for ply in analysis.plies {
                guard ply.classification == .brilliant,
                      ply.color.lowercased() == playerColor,
                      ply.ply >= 1 else { continue }
                entries.append(BrilliantMoveEntry(
                    game: game,
                    ply: Int(ply.ply),
                    san: ply.san,
                    explanation: ply.explanation))
            }
        }
        entries.sort { lhs, rhs in
            let l = lhs.game.endTime ?? .distantPast
            let r = rhs.game.endTime ?? .distantPast
            if l != r { return l > r }
            return lhs.ply < rhs.ply
        }
        return entries
    }
}