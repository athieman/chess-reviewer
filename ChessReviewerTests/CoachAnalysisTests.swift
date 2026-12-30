import XCTest
@testable import ChessReviewer

/// Coach aggregation: the player's own mistake-blunder landscape by phase,
/// time control, and opening family, plus the recent-vs-older trend and the
/// insight sentences built from them.
final class CoachAnalysisTests: XCTestCase {
    private func assessment(ply: UInt32, color: String,
                            classification: MoveClassification?) -> MoveAssessment {
        MoveAssessment(
            ply: ply, color: color, uci: "e2e4", san: "e4",
            evalBeforeCp: 0, evalAfterCp: 0, cpLoss: 0,
            classification: classification, bestUci: nil, bestSan: nil, explanation: nil)
    }

    private func analysis(
        plies: [MoveAssessment],
        accuracyWhite: Double? = nil,
        accuracyBlack: Double? = nil
    ) -> GameAnalysis {
        GameAnalysis(
            engineInfo: "test", analyzedAtMs: 0, plies: plies,
            accuracyWhite: accuracyWhite, accuracyBlack: accuracyBlack,
            countsWhite: [:], countsBlack: [:],
            keyMoments: [], theoryDeviationPly: nil)
    }

    /// A game with `bad` mistake/blunder plies and enough clean plies to
    /// clear the phase floor (the opening phase covers plies 1...40).
    private func game(
        id: String,
        white: String,
        black: String,
        moves: [String] = ["e4", "e5", "Nf3", "Nc6"],
        endTime: Date? = nil,
        timeControl: String? = nil
    ) -> GameRecord {
        GameRecord(
            id: id, platform: .lichess, white: white, black: black,
            result: .whiteWin, timeControl: timeControl, endTime: endTime,
            pgnMoves: moves)
    }

    func testEmptyLibraryProducesEmptySummary() {
        let summary = CoachAnalysis.summarize([], username: "alice")
        XCTAssertEqual(summary.gamesAnalyzed, 0)
        XCTAssertNil(summary.avgAccuracy)
        XCTAssertNil(summary.mistakeBlunderRate)
        XCTAssertTrue(summary.insights.isEmpty)
    }

    func testOverallAndPhaseRatesExcludeBookMoves() {
        let alice = "alice"
        // Alice is white. 10 judged moves in the opening phase (plies <= 40):
        // 2 mistakes, 1 blunder, 7 clean; plus a book move that must not count.
        var plies: [MoveAssessment] = [
            assessment(ply: 1, color: "w", classification: .book),
        ]
        for i in 0..<2 { plies.append(assessment(ply: UInt32(3 + i * 2), color: "w", classification: .mistake)) }
        plies.append(assessment(ply: 7, color: "w", classification: .blunder))
        for i in 0..<7 { plies.append(assessment(ply: UInt32(9 + i * 2), color: "w", classification: .good)) }
        // Opponent plies are ignored entirely.
        plies.append(assessment(ply: 5, color: "b", classification: .blunder))

        let g = game(id: "g1", white: alice, black: "bob")
        let summary = CoachAnalysis.summarize(
            [(g, analysis(plies: plies, accuracyWhite: 88, accuracyBlack: 70))],
            username: alice)

        XCTAssertEqual(summary.gamesAnalyzed, 1)
        XCTAssertEqual(summary.avgAccuracy ?? 0, 88, accuracy: 0.001)
        // 10 judged white moves, 3 bad -> 30 per 100.
        XCTAssertEqual(summary.mistakeBlunderRate ?? 0, 30, accuracy: 0.001)
        // One phase, the opening (10 >= minPhaseMoves? No: 10 < 40, so no
        // phase slice is reported — the floor guards against noise).
        XCTAssertTrue(summary.phases.isEmpty)
    }

    func testPhaseSlicesRespectTheMoveFloor() {
        let alice = "alice"
        // 40 opening-phase judged moves, 8 bad -> exactly at the floor.
        var plies: [MoveAssessment] = []
        for i in 0..<8 { plies.append(assessment(ply: UInt32(1 + i * 4), color: "w", classification: .mistake)) }
        for i in 0..<32 { plies.append(assessment(ply: UInt32(2 + i), color: "w", classification: .good)) }
        let g = game(id: "g1", white: alice, black: "bob")
        let summary = CoachAnalysis.summarize([(g, analysis(plies: plies))], username: alice)
        XCTAssertEqual(summary.phases.count, 1)
        XCTAssertEqual(summary.phases.first?.name, "Opening")
        XCTAssertEqual(summary.phases.first?.mistakeBlunderRate ?? 0, 20, accuracy: 0.001)
    }

    func testTimeControlSlicesAndInsight() {
        let alice = "alice"
        var pairs: [(game: GameRecord, analysis: GameAnalysis)] = []
        // Three blitz games, 40 judged opening moves each, 12 bad (30%).
        for i in 0..<3 {
            var plies: [MoveAssessment] = []
            for j in 0..<12 { plies.append(assessment(ply: UInt32(1 + j * 3), color: "w", classification: .blunder)) }
            for j in 0..<28 { plies.append(assessment(ply: UInt32(2 + j), color: "w", classification: .good)) }
            pairs.append((game(id: "b\(i)", white: alice, black: "x", timeControl: "180+2"),
                          analysis(plies: plies)))
        }
        // Three rapid games, 40 judged moves each, 4 bad (10%).
        for i in 0..<3 {
            var plies: [MoveAssessment] = []
            for j in 0..<4 { plies.append(assessment(ply: UInt32(1 + j * 9), color: "w", classification: .mistake)) }
            for j in 0..<36 { plies.append(assessment(ply: UInt32(2 + j), color: "w", classification: .good)) }
            pairs.append((game(id: "r\(i)", white: alice, black: "x", timeControl: "600+5"),
                          analysis(plies: plies)))
        }
        let summary = CoachAnalysis.summarize(pairs, username: alice)
        XCTAssertEqual(summary.gamesAnalyzed, 6)
        // Overall: 48 bad / 240 moves = 20%.
        XCTAssertEqual(summary.mistakeBlunderRate ?? 0, 20, accuracy: 0.001)
        XCTAssertEqual(summary.timeControls.first?.name, "Blitz")
        XCTAssertEqual(summary.timeControls.first?.mistakeBlunderRate ?? 0, 30, accuracy: 0.001)
        // The blitz gap (30 vs 20 overall) clears the +3 insight threshold.
        XCTAssertTrue(summary.insights.contains { $0.contains("Blitz") },
                      "\(summary.insights)")
    }

    func testTrendComparesRecentTwentyAgainstOlder() {
        let alice = "alice"
        var pairs: [(game: GameRecord, analysis: GameAnalysis)] = []
        let day = Date(timeIntervalSince1970: 0)
        // 25 games, chronological. Games 6..25 (the recent 20) are sloppy:
        // 8 bad out of 40; games 1..5 are clean: 0 bad out of 40.
        for i in 0..<25 {
            var plies: [MoveAssessment] = []
            let bad = i >= 5 ? 8 : 0
            for j in 0..<bad { plies.append(assessment(ply: UInt32(1 + j * 4), color: "w", classification: .mistake)) }
            for j in 0..<(40 - bad) { plies.append(assessment(ply: UInt32(1 + j), color: "w", classification: .good)) }
            pairs.append((game(id: "g\(i)", white: alice, black: "x",
                               endTime: day.addingTimeInterval(TimeInterval(i) * 86_400)),
                          analysis(plies: plies)))
        }
        let summary = CoachAnalysis.summarize(pairs, username: alice)
        // Recent 20: 8/40 = 20%; older 5: 0%.
        XCTAssertEqual(summary.recentRate ?? 0, 20, accuracy: 0.001)
        XCTAssertEqual(summary.olderRate ?? 0, 0, accuracy: 0.001)
        XCTAssertTrue(summary.insights.contains { $0.contains("sloppier") },
                      "\(summary.insights)")
    }

    func testOpeningSlicesUseAnalyzedGamesOnly() {
        let alice = "alice"
        // Two games in the e4 family (analyzed, sloppy) and one unanalyzed.
        func sloppyPlies() -> [MoveAssessment] {
            var plies: [MoveAssessment] = []
            for j in 0..<8 { plies.append(assessment(ply: UInt32(1 + j * 4), color: "w", classification: .blunder)) }
            for j in 0..<32 { plies.append(assessment(ply: UInt32(2 + j), color: "w", classification: .good)) }
            return plies
        }
        let pairs: [(game: GameRecord, analysis: GameAnalysis)] = [
            (game(id: "a", white: alice, black: "x", moves: ["e4", "e5"]), analysis(plies: sloppyPlies())),
            (game(id: "b", white: alice, black: "x", moves: ["e4", "c5"]), analysis(plies: sloppyPlies())),
            (game(id: "c", white: alice, black: "x", moves: ["e4", "e6"]), analysis(plies: [])),
        ]
        let summary = CoachAnalysis.summarize(pairs, username: alice)
        // Only the two analyzed games back an opening slice; game "c" has no
        // judged moves and contributes nothing.
        for slice in summary.openings {
            XCTAssertLessThanOrEqual(slice.games, 2)
        }
        XCTAssertEqual(summary.gamesAnalyzed, 3)
    }
}