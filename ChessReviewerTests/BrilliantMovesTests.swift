import XCTest
@testable import ChessReviewer

/// The Brilliant gallery's collector: player-own brilliant plies only,
/// newest games first, chronological within a game, explanations carried
/// through.
final class BrilliantMovesTests: XCTestCase {
    private func assessment(ply: UInt32, color: String,
                            classification: MoveClassification,
                            explanation: String? = nil) -> MoveAssessment {
        MoveAssessment(
            ply: ply, color: color, uci: "e2e4", san: "Nf3",
            evalBeforeCp: 0, evalAfterCp: 0, cpLoss: 0,
            classification: classification, bestUci: "e2e4", bestSan: "e4",
            explanation: explanation)
    }

    private func analysis(plies: [MoveAssessment]) -> GameAnalysis {
        GameAnalysis(
            engineInfo: "test", analyzedAtMs: 0, plies: plies,
            accuracyWhite: nil, accuracyBlack: nil,
            countsWhite: [:], countsBlack: [:],
            keyMoments: [], theoryDeviationPly: nil)
    }

    private let day = Date(timeIntervalSince1970: 1_700_000_000)

    func testCollectsOnlyPlayersOwnBrilliants() {
        let alice = "alice"
        let game = GameRecord(id: "g1", platform: .lichess, white: "alice", black: "bob",
                              result: .whiteWin, endTime: day, pgnMoves: ["e4"])
        let a = analysis(plies: [
            assessment(ply: 5, color: "w", classification: .brilliant,
                       explanation: "sound sacrifice"),
            // The opponent's brilliant is not "alice's" move.
            assessment(ply: 6, color: "b", classification: .brilliant),
            // Other classifications never enter the gallery.
            assessment(ply: 7, color: "w", classification: .blunder),
            assessment(ply: 8, color: "w", classification: .best),
        ])
        let entries = BrilliantMoves.collect([(game, a)], username: alice)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.ply, 5)
        XCTAssertEqual(entries.first?.explanation, "sound sacrifice")
        XCTAssertEqual(entries.first?.id, "g1#5")
    }

    func testOrdersNewestGamesFirstAndChronologicalWithin() {
        let alice = "alice"
        let old = GameRecord(id: "old", platform: .lichess, white: alice, black: "bob",
                             result: .whiteWin,
                             endTime: day, pgnMoves: ["e4"])
        let fresh = GameRecord(id: "fresh", platform: .lichess, white: alice, black: "bob",
                               result: .whiteWin,
                               endTime: day.addingTimeInterval(86_400), pgnMoves: ["d4"])
        let oldAnalysis = analysis(plies: [
            assessment(ply: 21, color: "w", classification: .brilliant),
            assessment(ply: 9, color: "w", classification: .brilliant),
        ])
        let freshAnalysis = analysis(plies: [
            assessment(ply: 13, color: "w", classification: .brilliant),
        ])
        // Input order deliberately scrambled.
        let entries = BrilliantMoves.collect(
            [(old, oldAnalysis), (fresh, freshAnalysis)], username: alice)
        XCTAssertEqual(entries.map(\.game.id), ["fresh", "old", "old"])
        // Within the old game: chronological despite input order.
        XCTAssertEqual(entries.dropFirst(1).map(\.ply), [9, 21])
    }

    func testGamesWithoutPlayerColorAreSkipped() {
        let alice = "alice"
        // Alice is not in this game at all.
        let game = GameRecord(id: "g1", platform: .lichess, white: "bob", black: "carol",
                              result: .whiteWin, endTime: day, pgnMoves: ["e4"])
        let a = analysis(plies: [
            assessment(ply: 5, color: "w", classification: .brilliant),
        ])
        XCTAssertTrue(BrilliantMoves.collect([(game, a)], username: alice).isEmpty)
    }
}