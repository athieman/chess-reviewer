import Foundation

/// Aggregation of the PLAYER's own analyzed games for the Coach screen:
/// where the games are actually lost — phase, time control, opening family —
/// plus a recent-vs-older trend and plain-language insights. Pure over the
/// analysis records so the maths is unit-tested (same shape as
/// [`ScoutAnalysis`], which answers the same questions about an opponent).
enum CoachAnalysis {
    /// One slice of the game (a time control or opening family) with the
    /// player's mistake+blunder rate inside it.
    struct SliceStat: Identifiable {
        var id: String { name }
        var name: String
        /// Analyzed games in the slice.
        var games: Int
        /// Mistakes + blunders per 100 of the player's non-book moves here.
        var mistakeBlunderRate: Double
    }

    struct Summary {
        var gamesAnalyzed = 0
        /// Average game accuracy across the analyzed games, or nil.
        var avgAccuracy: Double?
        /// Mistakes + blunders per 100 non-book moves, overall.
        var mistakeBlunderRate: Double?
        /// Per-phase slices (opening/middlegame/endgame), smallest first.
        var phases: [ScoutAnalysis.PhaseStat] = []
        /// Time-control slices with enough games to mean anything, worst
        /// mistake-blunder rate first.
        var timeControls: [SliceStat] = []
        /// Opening-family slices, worst mistake-blunder rate first.
        var openings: [SliceStat] = []
        /// The player's rate over their most recent analyzed games.
        var recentRate: Double?
        /// The player's rate over everything older.
        var olderRate: Double?
        /// Plain-language findings, most actionable first. Empty when there
        /// is not enough data to say anything honest.
        var insights: [String] = []
    }

    /// A slice needs at least this many games (or phase moves) before the
    /// Coach names it — a 1-game sample is noise, not a weakness.
    static let minSliceGames = 3
    /// Phase slices are measured in moves, not games; this is the floor.
    static let minPhaseMoves = 40

    /// Summarize the player's analyzed games. `results` pairs each game with
    /// its analysis; games without a player color or with no analyzed moves
    /// are skipped.
    static func summarize(
        _ results: [(game: GameRecord, analysis: GameAnalysis)],
        username: String
    ) -> Summary {
        var summary = Summary()
        var accuracies: [Double] = []
        var nonBookMoves = 0
        var badMoves = 0
        var phaseMoves: [ScoutAnalysis.Phase: Int] = [:]
        var phaseBad: [ScoutAnalysis.Phase: Int] = [:]
        // Per-slice tallies: name -> (games, moves, bad).
        var tcGames: [String: Int] = [:]
        var tcMoves: [String: Int] = [:]
        var tcBad: [String: Int] = [:]
        var opGames: [String: Int] = [:]
        var opMoves: [String: Int] = [:]
        var opBad: [String: Int] = [:]
        // Chronological (game, badMoves, nonBookMoves) for the trend split.
        var timeline: [(endTime: Date?, moves: Int, bad: Int)] = []

        for (game, analysis) in results {
            guard let color = game.color(of: username)?.lowercased() else { continue }
            summary.gamesAnalyzed += 1

            if color == "w", let acc = analysis.accuracyWhite {
                accuracies.append(acc)
            } else if color == "b", let acc = analysis.accuracyBlack {
                accuracies.append(acc)
            }

            var gameMoves = 0
            var gameBad = 0
            for ply in analysis.plies where ply.color.lowercased() == color {
                guard let classification = ply.classification else { continue }
                if classification == .book { continue }
                gameMoves += 1
                let phase = ScoutAnalysis.Phase.phase(forPly: Int(ply.ply))
                phaseMoves[phase, default: 0] += 1
                if classification == .mistake || classification == .blunder {
                    gameBad += 1
                    phaseBad[phase, default: 0] += 1
                }
            }
            nonBookMoves += gameMoves
            badMoves += gameBad
            timeline.append((game.endTime, gameMoves, gameBad))

            let tc = TimeControlCategory.category(of: game).label
            tcGames[tc, default: 0] += 1
            tcMoves[tc, default: 0] += gameMoves
            tcBad[tc, default: 0] += gameBad
        }

        // Opening families: the player's own view of their openings, with the
        // analyzed games inside each family tallied the same way.
        let families = OpeningFamilies.build(
            games: results.map(\.game), username: username)
        let analyzedByID = Dictionary(
            results.map { ($0.game.id, $0) }, uniquingKeysWith: { first, _ in first })
        for family in families {
            let title = family.dominantOpening ?? family.title
            var moves = 0
            var bad = 0
            var games = 0
            for game in family.games {
                guard let entry = analyzedByID[game.id] else { continue }
                games += 1
                for ply in entry.analysis.plies
                    where ply.color.lowercased() == (game.color(of: username)?.lowercased() ?? "") {
                    guard let classification = ply.classification, classification != .book else { continue }
                    moves += 1
                    if classification == .mistake || classification == .blunder { bad += 1 }
                }
            }
            guard games > 0, moves > 0 else { continue }
            opGames[title, default: 0] += games
            opMoves[title, default: 0] += moves
            opBad[title, default: 0] += bad
        }

        guard summary.gamesAnalyzed > 0 else { return summary }
        if !accuracies.isEmpty {
            summary.avgAccuracy = accuracies.reduce(0, +) / Double(accuracies.count)
        }
        if nonBookMoves > 0 {
            summary.mistakeBlunderRate = Double(badMoves) / Double(nonBookMoves) * 100
        }
        summary.phases = ScoutAnalysis.Phase.allCases.compactMap { phase in
            let moves = phaseMoves[phase] ?? 0
            guard moves >= minPhaseMoves else { return nil }
            return ScoutAnalysis.PhaseStat(
                name: phase.rawValue,
                moves: moves,
                mistakeBlunderRate: Double(phaseBad[phase] ?? 0) / Double(moves) * 100)
        }
        summary.timeControls = sliceStats(
            names: Array(tcGames.keys), games: tcGames, moves: tcMoves, bad: tcBad)
            .filter { $0.games >= minSliceGames }
        summary.openings = sliceStats(
            names: Array(opGames.keys), games: opGames, moves: opMoves, bad: opBad)
            .filter { $0.games >= minSliceGames }

        // Trend: the 20 most recent analyzed games (chronologically) against
        // everything older. Only games with an end time order reliably; ones
        // without sort to the front (oldest) rather than being dropped.
        if timeline.count > minSliceGames {
            let ordered = timeline.sorted { lhs, rhs in
                (lhs.endTime ?? .distantPast) < (rhs.endTime ?? .distantPast)
            }
            let recent = Array(ordered.suffix(20))
            let older = Array(ordered.dropLast(min(recent.count, 20)))
            summary.recentRate = rate(recent)
            summary.olderRate = rate(older)
        }

        summary.insights = buildInsights(summary)
        return summary
    }

    /// Mistakes+blunders per 100 non-book moves over a timeline segment, or
    /// nil when it holds no judged moves.
    private static func rate(_ segment: [(endTime: Date?, moves: Int, bad: Int)]) -> Double? {
        let moves = segment.reduce(0) { $0 + $1.moves }
        guard moves > 0 else { return nil }
        let bad = segment.reduce(0) { $0 + $1.bad }
        return Double(bad) / Double(moves) * 100
    }

    private static func sliceStats(
        names: [String],
        games: [String: Int],
        moves: [String: Int],
        bad: [String: Int]
    ) -> [SliceStat] {
        names.compactMap { name in
            guard let m = moves[name], m > 0 else { return nil }
            return SliceStat(
                name: name,
                games: games[name] ?? 0,
                mistakeBlunderRate: Double(bad[name] ?? 0) / Double(m) * 100)
        }
        .sorted { $0.mistakeBlunderRate > $1.mistakeBlunderRate }
    }

    /// The Coach's sentences. Every claim is grounded in a slice that clears
    /// the sample floors and (for comparisons) a real gap over the overall
    /// rate — no insight for a slice that is merely average.
    private static func buildInsights(_ summary: Summary) -> [String] {
        var insights: [String] = []
        let overall = summary.mistakeBlunderRate

        if let phase = summary.phases.max(by: { $0.mistakeBlunderRate < $1.mistakeBlunderRate }),
           let overall, phase.mistakeBlunderRate > overall + 2 {
            insights.append(String(
                format: "Your %.0f%% mistakes-and-blunders rate in the %@ is well above your %.0f%% average — a focus area.",
                arguments: [phase.mistakeBlunderRate, phase.name.lowercased(), overall]))
        }
        if let tc = summary.timeControls.first,
           let overall, tc.mistakeBlunderRate > overall + 3, tc.games >= minSliceGames {
            insights.append(String(
                format: "%@ games are your loosest: %.0f%% mistakes-and-blunders over %d analyzed games.",
                arguments: [tc.name, tc.mistakeBlunderRate, tc.games]))
        }
        if let opening = summary.openings.first,
           let overall, opening.mistakeBlunderRate > overall + 3, opening.games >= minSliceGames {
            insights.append(String(
                format: "You play loosest in the %@ (%.0f%% over %d games). Reviewing a few of those losses could pay off.",
                arguments: [opening.name, opening.mistakeBlunderRate, opening.games]))
        }
        if let recent = summary.recentRate, let older = summary.olderRate {
            let delta = recent - older
            if delta < -1.5 {
                insights.append(String(
                    format: "You're improving: your recent mistakes-and-blunders rate (%.0f%%) is well below your older form (%.0f%%).",
                    arguments: [recent, older]))
            } else if delta > 1.5 {
                insights.append(String(
                    format: "Your recent games are sloppier than your older ones (%.0f%% vs %.0f%%) — worth a closer look at the last few.",
                    arguments: [recent, older]))
            }
        }
        return insights
    }
}