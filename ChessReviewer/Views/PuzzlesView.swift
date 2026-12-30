import SwiftUI

/// Practice from the player's own games: every mistake and blunder the
/// engine found in their analyzed games, with the engine's best move as
/// the answer. Unpracticed puzzles come first; solving one schedules it
/// again after a week.
struct PuzzlesView: View {
    @EnvironmentObject private var model: AppModel
    let profile: PlayerProfile

    @State private var building = false
    @State private var session: [PuzzleRecord] = []
    @State private var showSession = false

    /// When on, the bank list and the practice queue carry only blunders —
    /// mistakes are excluded. A view-level filter: the stored bank keeps
    /// both classifications, so toggling is instant and lossless.
    @AppStorage("puzzlesBlundersOnly") private var blundersOnly = false

    /// The account's puzzles, cached: with ~40k records a filter over the
    /// whole bank on every render (every scroll tick re-reads `body`) is
    /// the difference between smooth and hung. Populated outside `body`
    /// (never mutate @State during view update — that invalidates and
    /// re-renders in a loop) by `refreshCaches`, on load and on changes.
    @State private var cachedMyPuzzles: [PuzzleRecord] = []

    /// Practice queue: never solved or stale (7+ days) first, oldest need
    /// first; the rest (recently solved) after them. Cached alongside
    /// `cachedMyPuzzles` — recomputing two filters + a sort + a shuffle
    /// over 40k records on every render is what made scrolling hang.
    @State private var cachedQueue: [PuzzleRecord] = []

    private var myPuzzles: [PuzzleRecord] { cachedMyPuzzles }
    private var practiceQueue: [PuzzleRecord] { cachedQueue }

    /// (Re)build both caches. Called from `.task` and `.onChange` — never
    /// from inside `body`, because mutating @State during a view update
    /// invalidates the render and can loop.
    private func refreshCaches() {
        let all = model.puzzleBank.filter { $0.profileId == profile.id }
        let puzzles = blundersOnly
            ? all.filter { $0.classification.lowercased() == "blunder" }
            : all
        cachedMyPuzzles = puzzles
        let week: Double = 7 * 24 * 60 * 60
        let now = Date().timeIntervalSince1970
        func lastTouched(_ p: PuzzleRecord) -> Double {
            p.lastSolvedAt.map { $0.timeIntervalSince1970 } ?? 0
        }
        let due = puzzles.filter { now - lastTouched($0) > week }
        let fresh = puzzles.filter { now - lastTouched($0) <= week }
        cachedQueue = due.sorted { lastTouched($0) < lastTouched($1) } + fresh.shuffled()
    }

    var body: some View {
        List {
            Section {
                if building {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Finding your mistakes…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Button {
                        startSession()
                    } label: {
                        Label("Practice (\(practiceQueue.count))", systemImage: "figure.wave")
                    }
                    .disabled(practiceQueue.isEmpty)
                    Button("Rebuild from Analyzed Games") {
                        building = true
                        Task {
                            await model.rebuildPuzzleBank(for: profile)
                            building = false
                        }
                    }
                    .disabled(building || !model.areGamesLoaded(profile))
                    Toggle("Blunders only", isOn: $blundersOnly)
                }
            } footer: {
                Text("Puzzles come from games you've analyzed — analyze more games for more puzzles.")
            }

            Section("From Your Games") {
                if myPuzzles.isEmpty && !building {
                    Text("No puzzles yet. Analyze a few games first.")
                        .foregroundStyle(.secondary)
                }
                // The full bank, newest first — no display cap. List is
                // lazy, so thousands of rows cost nothing until scrolled.
                // Tapping a row plays that puzzle first, then continues
                // through the rest of the queue (the rows used to be inert:
                // only the Practice button did anything).
                ForEach(myPuzzles) { puzzle in
                    Button {
                        startSession(startingFrom: puzzle)
                    } label: {
                        PuzzleRow(puzzle: puzzle)
                    }
                    .contentShape(Rectangle())
                }
            }
        }
        .navigationTitle("Puzzles")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: profile.id) {
            await model.loadPuzzleBank()
            refreshCaches()
        }
        // Keep the caches in step with the bank (rebuilds, solves,
        // profile switches) and with the blunders-only toggle: any change
        // re-filters once, not per render.
        .onChange(of: model.puzzleBank.count) { _ in refreshCaches() }
        .onChange(of: profile.id) { _ in refreshCaches() }
        .onChange(of: blundersOnly) { _ in refreshCaches() }
        .navigationDestination(isPresented: $showSession) {
            PuzzlePlayView(puzzles: session, profile: profile)
        }
    }

    private func startSession() {
        // The whole queue, shuffled — as many puzzles as the user wants.
        // Recently solved ones sit at the back, so the run still leads with
        // the weakest positions.
        session = practiceQueue.shuffled()
        showSession = !session.isEmpty
    }

    /// Start a session beginning with `puzzle` — what tapping a row in
    /// "From Your Games" does — then continue through the rest of the
    /// queue so "Next" keeps the run going.
    private func startSession(startingFrom puzzle: PuzzleRecord) {
        session = [puzzle] + practiceQueue.shuffled().filter { $0.id != puzzle.id }
        showSession = true
    }
}

private struct PuzzleRow: View {
    let puzzle: PuzzleRecord

    /// Precomputed once per row instance: splitting the id on every render
    /// of 40k rows allocates on every scroll tick.
    private let moveLabel: String

    init(puzzle: PuzzleRecord) {
        self.puzzle = puzzle
        self.moveLabel = "Move \(puzzle.id.split(separator: "#").last ?? "") · you played \(puzzle.playedSan)"
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                // Explicit colour: the row is a Button, whose default style
                // would tint the label with the accent colour.
                Text("vs \(puzzle.opponent)")
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                Text(moveLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(puzzle.classification == "blunder" ? "Blunder" : "Mistake")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(
                    (puzzle.classification == "blunder" ? Color.red : Color.orange).opacity(0.15),
                    in: Capsule())
                .foregroundStyle(puzzle.classification == "blunder" ? .red : .orange)
            if puzzle.solvedCount > 0 {
                Text("×\(puzzle.solvedCount)")
                    .font(.caption2)
                    .foregroundStyle(Theme.accent)
            }
        }
    }
}

/// The practice session: one puzzle at a time, board from the player's own
/// side, judged against the engine's recorded best move.
struct PuzzlePlayView: View {
    let puzzles: [PuzzleRecord]
    let profile: PlayerProfile

    @EnvironmentObject private var model: AppModel
    @State private var index = 0
    /// Board interaction mirrors the review screen: tap-select or drag.
    // LazyChessEngine, not a bare ChessEngine(): this default expression
    // re-runs on every re-initialization of the view struct, and on iOS
    // each engine creation copies a ~109 MB NNUE replica (shared memory is
    // sandbox-denied on device). See EnginePool.
    @State private var engine = LazyChessEngine()
    @State private var selectedSquare: String? = nil
    @State private var legalTargets: [String] = []
    @State private var outcome: Outcome? = nil
    /// Why the player's last attempted move was illegal (shown in place of
    /// the "Your move" caption and spoken); nil once they select again.
    @State private var illegalMoveMessage: String? = nil

    // MARK: Post-puzzle analysis state

    /// One explored step of the post-puzzle analysis line: the position
    /// AFTER this move, its search result (side-to-move frame), the engine's
    /// best move there, and how THIS move classified against its parent.
    private struct PostStep: Identifiable {
        let id = UUID()
        let uci: String
        let san: String
        let fen: String
        let score: Int32
        let mate: Int32
        let bestUci: String
        let bestSan: String?
        let classification: MoveClassification?
    }

    /// The position after the guessed move: set when the analysis mode is
    /// entered, nil when the puzzle board is showing. The analysis line
    /// starts with the guess itself as step one.
    @State private var postRootFen: String? = nil
    @State private var postLine: [PostStep] = []
    @State private var postLoading = false
    @State private var postAnalysisFailed = false

    /// Whether the post-puzzle analysis is on screen (entered, loading, or
    /// showing a line).
    private var analyzingPost: Bool { postRootFen != nil }

    /// The reveal sequence: a puzzle opens on the position BEFORE the
    /// opponent's preceding move, waits 300 ms, slides that move in, then
    /// hands the board over with the move's squares highlighted. Puzzles
    /// without the predecessor on record skip straight to ready.
    private enum RevealPhase: Equatable { case setup, sliding, ready }
    @State private var revealPhase: RevealPhase = .ready

    private enum Outcome {
        case computing
        case done(PuzzleEvaluation)
    }

    /// The three-way comparison shown after a puzzle answer: the move the
    /// player guessed, the engine's best move, and the move the player
    /// actually played in the game — each with its classification and win
    /// share from the player's side.
    private struct PuzzleEvaluation {
        let wasBest: Bool
        let guessSan: String
        /// The guess's UCI — the post-puzzle analysis replays it onto the
        /// board to reach the position worth analyzing.
        let guessUci: String
        let guessClassification: MoveClassification?
        let guessWin: Double?
        let bestSan: String
        let bestUci: String
        let bestWin: Double?
        let gameMoveSan: String?
        let gameClassification: MoveClassification?
        let gameWin: Double?
    }

    private var puzzle: PuzzleRecord? {
        guard index >= 0, index < puzzles.count else { return nil }
        return puzzles[index]
    }

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let puzzle {
                VStack(spacing: 12) {
                    Text("Puzzle \(index + 1) of \(puzzles.count) — find the best move")
                        .font(.subheadline.weight(.medium))

                    // Captured-material strips, like the review screen's —
                    // derived from the position itself, since a puzzle
                    // carries no move history. Each side's strip shows the
                    // pieces THAT side has captured, above the board for the
                    // side on top.
                    captureStrip(color: puzzle.color == "b" ? "w" : "b")

                    BoardView(
                        fen: postLine.last?.fen ?? postRootFen ?? boardFen(puzzle),
                        flipped: puzzle.color == "b",
                        lastMove: analyzingPost
                            ? postLastMoveSquares
                            : (revealPhase == .ready ? lastMoveSquares(puzzle) : nil),
                        selectedSquare: selectedSquare,
                        legalTargets: legalTargets,
                        arrow: analyzingPost ? postBestArrow : bestMoveArrow(puzzle),
                        interactive: analyzingPost
                            ? !postLoading
                            : (outcome == nil && revealPhase == .ready),
                        onSquareTap: { square in
                            if analyzingPost { postTap(square) } else { handleTap(square) }
                        },
                        onSquareDrag: { from, to in
                            if analyzingPost { postDrag(from, to) } else { handleDrag(from, to) }
                        },
                        slidingPiece: revealPhase == .sliding
                            ? slideInfo(puzzle) : nil)
                        .aspectRatio(1, contentMode: .fit)

                    captureStrip(color: puzzle.color == "b" ? "b" : "w")

                    if analyzingPost {
                        postAnalysisBar
                        postLineStrip
                    }

                    outcomePanel(puzzle)

                    if outcome == nil, revealPhase == .ready {
                        if let reason = illegalMoveMessage {
                            Text(reason)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                        } else {
                            Text("Your move as \(puzzle.color == "w" ? "White" : "Black").")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Text("🎉").font(.largeTitle)
                    Text("Session complete!")
                        .font(.headline)
                    Button("Done") { dismiss() }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding()
        .navigationTitle("Practice")
        .navigationBarTitleDisplayMode(.inline)
        // Per puzzle (the session view persists across puzzles): reset the
        // board and run the reveal sequence.
        .task(id: puzzle?.id) {
            prepareBoard()
            await runReveal()
        }
    }

    // MARK: Interaction

    private func prepareBoard() {
        guard let puzzle else { return }
        // A new puzzle is a new position: never keep narrating the previous
        // one's verdict. Covers every entry point (Next, tapping a row,
        // restarting the queue) because this runs from the per-puzzle task.
        SpeechManager.shared.stop()
        try? engine.borrowing().setFen(fen: puzzle.fen)
        selectedSquare = nil
        legalTargets = []
        outcome = nil
    }

    /// The reveal timeline: hold the pre-move position 300 ms, slide the
    /// opponent's move in, then hand over the board. Cancelled automatically
    /// when the puzzle changes.
    private func runReveal() async {
        guard let puzzle, puzzle.setupFen != nil,
              let last = puzzle.lastMove, last.count >= 4 else {
            revealPhase = .ready
            return
        }
        revealPhase = .setup
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !Task.isCancelled else { return }
        revealPhase = .sliding
        try? await Task.sleep(nanoseconds: 450_000_000)
        guard !Task.isCancelled else { return }
        revealPhase = .ready
        // The slide is the opponent's move landing: sound it like the
        // review board does — a capture when the destination square was
        // occupied before the move (en passant reads as a quiet move;
        // an acceptable edge).
        if last.count >= 4 {
            let destination = String(last.dropFirst(2).prefix(2))
            let wasOccupied = Fen.placement(puzzle.setupFen ?? "").map { $0[destination] != nil } ?? false
            // The revealed move is the opponent's, and the puzzle position
            // is the board it lands on: if the side to move there is in
            // check, the move delivered it, and the check tone announces it.
            if IllegalMoveExplanation.isKingInCheck(fen: puzzle.fen) {
                SoundManager.shared.play(.check)
            } else {
                SoundManager.shared.play(wasOccupied ? .capture : .move)
            }
        }
    }

    /// The position the board shows during the reveal: the predecessor when
    /// one exists and the move has not landed yet, otherwise the puzzle
    /// position itself.
    private func boardFen(_ puzzle: PuzzleRecord) -> String {
        if revealPhase != .ready,
           let setup = puzzle.setupFen,
           let last = puzzle.lastMove, last.count >= 4 {
            return setup
        }
        return puzzle.fen
    }

    /// The opponent's preceding move as from/to squares, for the post-reveal
    /// highlight.
    private func lastMoveSquares(_ puzzle: PuzzleRecord) -> (from: String, to: String)? {
        guard let last = puzzle.lastMove, last.count >= 4 else { return nil }
        return (String(last.prefix(2)), String(last.dropFirst(2).prefix(2)))
    }

    /// The piece that slides during the reveal: whatever stands on the move's
    /// origin square in the pre-move position.
    private func slideInfo(_ puzzle: PuzzleRecord) -> (character: Character, from: String, to: String)? {
        guard revealPhase == .sliding,
              let setup = puzzle.setupFen,
              let last = puzzle.lastMove, last.count >= 4,
              let squares = lastMoveSquares(puzzle),
              let character = Fen.placement(setup)?[squares.from] else { return nil }
        return (character, squares.from, squares.to)
    }

    private func bestMoveArrow(_ puzzle: PuzzleRecord) -> (from: String, to: String)? {
        guard let outcome, case .done(let evaluation) = outcome,
              !evaluation.wasBest, evaluation.bestUci.count >= 4 else { return nil }
        return (String(evaluation.bestUci.prefix(2)),
                String(evaluation.bestUci.dropFirst(2).prefix(2)))
    }

    private func handleTap(_ square: String) {
        guard outcome == nil, let puzzle else { return }
        if selectedSquare == nil {
            illegalMoveMessage = nil
            try? engine.borrowing().setFen(fen: puzzle.fen)
            let moves = engine.borrowing().legalMovesDetailed().filter { $0.uci.hasPrefix(square) }
            guard !moves.isEmpty else { return }
            selectedSquare = square
            legalTargets = moves.map { String($0.uci.dropFirst(2)) }
            return
        }
        attemptMove(from: selectedSquare!, to: square, puzzle: puzzle)
    }

    private func handleDrag(_ from: String, _ to: String) {
        guard outcome == nil, let puzzle else { return }
        attemptMove(from: from, to: to, puzzle: puzzle)
    }

    /// One side's captured pieces + "+N" chip, from the displayed position
    /// (which tracks the reveal: setup fen mid-slide, puzzle fen after).
    private func captureStrip(color: String) -> some View {
        let info = puzzle.map { CaptureSummarizer.fromPosition(fen: boardFen($0)) }
            ?? CaptureInfo()
        // Centered over the board's width: on iPad the session column is
        // much wider than the board, and edge-aligned Spacers pushed the
        // strips to the far corners instead of keeping them with the board.
        return HStack {
            Spacer(minLength: 0)
            if color == "w" {
                CaptureChips(pieces: info.byWhite, ahead: max(0, info.materialDiff))
            } else {
                CaptureChips(pieces: info.byBlack, ahead: max(0, -info.materialDiff))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    private func attemptMove(from: String, to: String, puzzle: PuzzleRecord) {
        selectedSquare = nil
        legalTargets = []
        try? engine.borrowing().setFen(fen: puzzle.fen)
        let legal = engine.borrowing().legalMovesDetailed()
        let prefix = from + to
        guard let chosen = legal.first(where: { $0.uci.hasPrefix(prefix) }) else {
            // A tap that no piece of this kind could ever reach is a
            // mis-tap, not an attempted move: deselect quietly. Only the
            // pseudo-legal-but-forbidden moves (check, pin, castling,
            // own piece) are worth explaining — otherwise every stray tap
            // earns a lecture about rules the player never meant to break.
            switch IllegalMoveExplanation.classify(
                fen: puzzle.fen, moverColor: puzzle.color,
                from: from, to: to, legalUCIs: legal.map(\.uci)) {
            case .legal, .geometry:
                return
            case .rule(let reason):
                illegalMoveMessage = reason
                SpeechManager.shared.speak(reason)
                return
            }
        }
        illegalMoveMessage = nil
        // A promotion answer counts when the piece matches the recorded
        // best; otherwise any promotion to the square is accepted.
        let bestIsPromotion = puzzle.bestUci.count > 4
        let matches: Bool
        if bestIsPromotion {
            matches = chosen.uci == puzzle.bestUci
                || (chosen.uci.count == 4 && chosen.uci.prefix(4) == puzzle.bestUci.prefix(4))
        } else {
            matches = chosen.uci.prefix(4) == puzzle.bestUci.prefix(4)
        }
        if matches {
            model.markPuzzleSolved(puzzle)
        }
        // Every legal answer is now evaluated, not just checked against the
        // recorded best: the panel compares the guess, the best move, and
        // the game's move — classified, with win shares.
        outcome = .computing
        evaluate(guess: chosen, puzzle: puzzle, wasBest: matches)
    }

    /// The game's move as the STORED analysis recorded it — SAN,
    /// classification, and win share from the mover-relative evaluations the
    /// puzzle was generated from — or nil when the record predates those
    /// fields (the caller then falls back to searching). Keeping this out of
    /// the search closure also keeps that closure small enough for the type
    /// checker.
    nonisolated private static func storedGameRow(_ puzzle: PuzzleRecord)
        -> (san: String, classification: MoveClassification?, win: Double?)? {
        guard let afterCp = puzzle.evalAfterCp else { return nil }
        let classification: MoveClassification?
        switch puzzle.classification.lowercased() {
        case "blunder": classification = .blunder
        case "mistake": classification = .mistake
        default: classification = nil
        }
        // evalAfterCp is mover-relative; moverWinShare wants the opponent's
        // frame (the side to move after the move), hence the negation.
        let win = ReviewEval.moverWinShare(afterScore: -afterCp, afterMate: 0)
        return (puzzle.playedSan, classification, win)
    }

    /// Classify the guessed move, the engine's best, and the move played in
    /// the game, each against the same before-position, and compute win
    /// shares from the player's side. Searches at the current analysis speed,
    /// off the main thread; the panel shows a spinner meanwhile.
    private func evaluate(guess: EngineMove, puzzle: PuzzleRecord, wasBest: Bool) {
        let holder = engine
        let movetime = AnalysisSettings.movetimeMs
        Task.detached(priority: .userInitiated) {
            let search = holder.borrowing()
            let limits = SearchLimits(depth: 0, movetimeMs: movetime, softNodes: 0, hardNodes: 0)

            // Cached per move: the same move searched twice can return
            // slightly different scores (the second search hits a warmer
            // transposition table), and a few centipawns of jitter is
            // enough to flip a classification band. Caching makes one move
            // one set of numbers everywhere it appears in the panel.
            var afterCache: [String: (score: Int32, mate: Int32)] = [:]
            func after(_ uci: String) -> (score: Int32, mate: Int32)? {
                if let hit = afterCache[uci] { return hit }
                try? search.setFen(fen: puzzle.fen)
                try? search.makeMove(uci: uci)
                guard let result = try? search.analyze(limits: limits) else { return nil }
                let r = (result.score, result.mate)
                afterCache[uci] = r
                return r
            }

            func winShare(_ r: (score: Int32, mate: Int32)?) -> Double? {
                r.flatMap {
                    ReviewEval.moverWinShare(afterScore: $0.score, afterMate: $0.mate)
                }
            }

            try? search.setFen(fen: puzzle.fen)
            guard let before = try? search.analyze(limits: limits), !before.bestMove.isEmpty else {
                // Engine unavailable: name the three moves, classify nothing.
                await MainActor.run {
                    outcome = .done(PuzzleEvaluation(
                        wasBest: wasBest, guessSan: guess.san, guessUci: guess.uci,
                        guessClassification: nil, guessWin: nil,
                        bestSan: puzzle.bestSan, bestUci: puzzle.bestUci, bestWin: nil,
                        gameMoveSan: puzzle.playedSan, gameClassification: nil, gameWin: nil))
                }
                return
            }

            let legal = search.legalMovesDetailed()

            // Which legal move is the game's? SAN matching (check/mate marks
            // trimmed) — a different UCI reaching the same square
            // (disambiguation or promotion) is the same resulting position.
            let sanKey = { (s: String) in s.trimmingCharacters(in: CharacterSet(charactersIn: "+#")) }
            let playedKey = sanKey(puzzle.playedSan)
            let gameMove = legal.first { sanKey($0.san) == playedKey }
            let gameIsGuess = gameMove.map {
                $0.uci == guess.uci || sanKey($0.san) == sanKey(guess.san)
            } ?? false

            func classify(_ r: (score: Int32, mate: Int32)?, played: String) -> MoveClassification? {
                r.map {
                    classifyExploredMove(
                        beforeScore: before.score, beforeMate: before.mate,
                        afterScore: $0.score, afterMate: $0.mate,
                        beforeBest: before.bestMove, played: played)
                }
            }

            let afterGuess = after(guess.uci)
            let bestSan = legal.first { $0.uci == before.bestMove }?.san ?? before.bestMove

            // Is the guess the displayed best move (UCI or SAN — the same
            // equivalence the game-move match uses)?
            let guessIsBest = legal.first { $0.uci == before.bestMove }.map {
                $0.uci == guess.uci || sanKey($0.san) == sanKey(guess.san)
            } ?? false

            // The best move's row reads the STORED analysis's evaluation of
            // the before-position when the record carries it — the same
            // provenance as the game's move row, so both fixed rows agree
            // with the analysis that made this a puzzle. Only records from
            // before the stored evaluations fall back to the fresh search.
            let bestWin = puzzle.evalBeforeCp
                .flatMap { ReviewEval.sideWinShare(score: $0, mate: 0) }
                ?? ReviewEval.sideWinShare(score: before.score, mate: before.mate)

            // The game's move comes from the stored analysis that made this
            // a puzzle whenever the record carries its evaluations: the row
            // must agree with the analysis, not with a fresh re-search that
            // can run at a different speed and classify the same move
            // differently. Fresh searches remain the fallback for records
            // stored before the evaluations existed.
            let gameSan: String
            let gameClassification: MoveClassification?
            let gameWin: Double?
            if let stored = Self.storedGameRow(puzzle) {
                (gameSan, gameClassification, gameWin) = stored
            } else {
                let afterGame = gameIsGuess ? afterGuess : gameMove.flatMap { after($0.uci) }
                gameSan = gameMove?.san ?? puzzle.playedSan
                gameClassification = gameMove.flatMap { classify(afterGame, played: $0.uci) }
                gameWin = winShare(afterGame)
            }

            // The guess row normally reports the fresh search — but when the
            // guess IS one of the other two rows' move and the record carries
            // the stored numbers, it adopts them: one move must never carry
            // two verdicts (or two win shares) in the same panel. The stored
            // analysis is the puzzle's provenance (the fresh search runs at
            // whatever speed is current, which can classify the same move
            // differently), and the best row's verdict follows the stored
            // evaluation — a guess of the best move must read the same
            // numbers as the best row.
            let guessClassification: MoveClassification?
            let guessWin: Double?
            if gameIsGuess, let stored = Self.storedGameRow(puzzle) {
                guessClassification = stored.classification
                guessWin = stored.win
            } else if guessIsBest {
                guessClassification = .best
                guessWin = bestWin
            } else {
                guessClassification = classify(afterGuess, played: guess.uci)
                guessWin = winShare(afterGuess)
            }

            let evaluation = PuzzleEvaluation(
                wasBest: wasBest,
                guessSan: guess.san,
                guessUci: guess.uci,
                guessClassification: guessClassification,
                guessWin: guessWin,
                bestSan: bestSan,
                bestUci: before.bestMove,
                bestWin: bestWin,
                gameMoveSan: gameSan,
                gameClassification: gameClassification,
                gameWin: gameWin)

            // Spoken feedback (silent when no voice is selected): the same
            // openers as before, now naming the classifications.
            await MainActor.run {
                outcome = .done(evaluation)
                var spoken: String
                if wasBest {
                    spoken = SpeechPhrases.randomCongratulation()
                } else {
                    spoken = SpeechPhrases.randomNotQuite()
                        + " You played \(SpeechText.spokenForm(of: guess.san))"
                    if let c = evaluation.guessClassification {
                        spoken += ", \(c.label.lowercased())"
                    }
                    spoken += ". The best move was \(SpeechText.spokenForm(of: bestSan))."
                    if let gc = evaluation.gameClassification {
                        spoken += " In your game you played \(SpeechText.spokenForm(of: gameSan)), \(gc.label.lowercased())."
                    }
                }
                if let explanation = puzzle.explanation,
                   !explanation.trimmingCharacters(in: .whitespaces).isEmpty {
                    spoken += " " + SpeechText.convertingSAN(in: explanation)
                }
                SpeechManager.shared.speak(spoken)
            }
        }
    }

    @ViewBuilder
    private func outcomePanel(_ puzzle: PuzzleRecord) -> some View {
        switch outcome {
        case .computing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Evaluating…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        case .done(let evaluation):
            VStack(spacing: 8) {
                if evaluation.wasBest {
                    HStack(spacing: 8) {
                        Text("🎯").font(.title2)
                        Text("Great find — \(evaluation.bestSan) is best!")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.green)
                        Spacer()
                        if !analyzingPost {
                            Button("Analyze position") {
                                startPostAnalysis(puzzle: puzzle, evaluation: evaluation)
                            }
                            .accessibilityIdentifier("analyze-position")
                        }
                        Button("Next") { advance() }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    HStack(spacing: 8) {
                        Text("You played \(evaluation.guessSan)")
                            .font(.subheadline.weight(.semibold))
                        if let classification = evaluation.guessClassification {
                            classificationChip(classification)
                        }
                        Spacer()
                        if !analyzingPost {
                            Button("Analyze position") {
                                startPostAnalysis(puzzle: puzzle, evaluation: evaluation)
                            }
                            .accessibilityIdentifier("analyze-position")
                        }
                        Button("Next") { advance() }
                            .buttonStyle(.borderedProminent)
                    }
                }

                // The three moves side by side: the guess, the best, and the
                // one played in the game — classified, with win shares.
                evaluationRow(title: "Your move", san: evaluation.guessSan,
                              classification: evaluation.guessClassification, win: evaluation.guessWin)
                evaluationRow(title: "Best move", san: evaluation.bestSan,
                              classification: .best, win: evaluation.bestWin)
                if let gameSan = evaluation.gameMoveSan {
                    evaluationRow(title: "In your game", san: gameSan,
                                  classification: evaluation.gameClassification, win: evaluation.gameWin)
                }

                if let explanation = puzzle.explanation, !explanation.isEmpty {
                    Text(explanation)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        case nil:
            EmptyView()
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

    /// One row of the three-move comparison: title, move, classification,
    /// and the win share from the player's side.
    private func evaluationRow(title: String, san: String,
                               classification: MoveClassification?, win: Double?) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
            Text(san)
                .font(.subheadline.weight(.medium))
            if let classification {
                classificationChip(classification)
            }
            Spacer()
            if let win {
                Text("Win \(Int((win * 100).rounded()))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    // MARK: Post-puzzle analysis

    /// Enter analysis mode on the position AFTER the guessed move: the
    /// guess is replayed onto the board, the resulting position is searched
    /// at the current analysis speed, and exploration continues from there.
    private func startPostAnalysis(puzzle: PuzzleRecord, evaluation: PuzzleEvaluation) {
        guard postRootFen == nil else { return }
        try? engine.borrowing().setFen(fen: puzzle.fen)
        guard (try? engine.borrowing().makeMove(uci: evaluation.guessUci)) != nil else { return }
        let root = engine.borrowing().getFen()
        postRootFen = root
        postLoading = true
        postAnalysisFailed = false
        selectedSquare = nil
        legalTargets = []
        let holder = engine
        let movetime = AnalysisSettings.movetimeMs
        Task.detached(priority: .userInitiated) {
            let result = Self.searchPosition(holder, fen: root, movetime: movetime)
            await MainActor.run {
                postLoading = false
                if let result {
                    // Step one IS the guess: classified with the verdict the
                    // result panel already showed, so one move never carries
                    // two classifications.
                    postLine = [PostStep(
                        uci: evaluation.guessUci, san: evaluation.guessSan, fen: root,
                        score: result.score, mate: result.mate,
                        bestUci: result.bestUci, bestSan: result.bestSan,
                        classification: evaluation.guessClassification)]
                } else {
                    postAnalysisFailed = true
                }
            }
        }
    }

    /// Leave analysis mode: the board returns to the puzzle position and
    /// the result panel to the front.
    private func exitPostAnalysis() {
        postRootFen = nil
        postLine = []
        postLoading = false
        postAnalysisFailed = false
        selectedSquare = nil
        legalTargets = []
    }

    /// One blocking search of a position at the current analysis speed.
    nonisolated private static func searchPosition(
        _ holder: LazyChessEngine, fen: String, movetime: UInt64
    ) -> (score: Int32, mate: Int32, bestUci: String, bestSan: String?)? {
        let search = holder.borrowing()
        guard (try? search.setFen(fen: fen)) != nil else { return nil }
        let limits = SearchLimits(depth: 0, movetimeMs: movetime, softNodes: 0, hardNodes: 0)
        guard let result = try? search.analyze(limits: limits), !result.bestMove.isEmpty else {
            return nil
        }
        let bestSan = search.legalMovesDetailed().first { $0.uci == result.bestMove }?.san
        return (result.score, result.mate, result.bestMove, bestSan)
    }

    /// The position currently on the analysis board (the line's head, or
    /// the root while the first search runs).
    private var postCurrentFen: String? { postLine.last?.fen ?? postRootFen }

    private var postLastMoveSquares: (from: String, to: String)? {
        guard let uci = postLine.last?.uci, uci.count >= 4 else { return nil }
        return (String(uci.prefix(2)), String(uci.suffix(2)))
    }

    private var postBestArrow: (from: String, to: String)? {
        guard !postLoading, let best = postLine.last?.bestUci, best.count >= 4 else { return nil }
        return (String(best.prefix(2)), String(best.dropFirst(2).prefix(2)))
    }

    /// Tap interaction inside the analysis: select a piece, then play to a
    /// highlighted target — the review board's semantics, on the analysis
    /// position.
    private func postTap(_ square: String) {
        guard let fen = postCurrentFen else { return }
        try? engine.borrowing().setFen(fen: fen)
        let legal = engine.borrowing().legalMovesDetailed()
        if selectedSquare == nil {
            let moves = legal.filter { $0.uci.hasPrefix(square) }
            guard !moves.isEmpty else { return }
            selectedSquare = square
            legalTargets = moves.map { String($0.uci.dropFirst(2)) }
            return
        }
        guard let target = legalTargets.first(where: { $0 == square || $0.hasPrefix(square) }),
              let from = selectedSquare,
              let chosen = legal.first(where: { $0.uci.hasPrefix(from + target) }) else {
            selectedSquare = nil
            legalTargets = []
            return
        }
        playPostMove(chosen, fromFen: fen)
    }

    /// Drag interaction inside the analysis: the drop must complete a legal
    /// move from the dragged square.
    private func postDrag(_ from: String, _ to: String) {
        guard let fen = postCurrentFen else { return }
        try? engine.borrowing().setFen(fen: fen)
        let legal = engine.borrowing().legalMovesDetailed()
        guard let chosen = legal.first(where: { $0.uci.hasPrefix(from + to) }) else {
            selectedSquare = nil
            legalTargets = []
            return
        }
        playPostMove(chosen, fromFen: fen)
    }

    /// Play an explored move in the analysis: search the child position,
    /// classify the move against its parent exactly like the review's
    /// exploration, and extend the line.
    private func playPostMove(_ move: EngineMove, fromFen: String) {
        selectedSquare = nil
        legalTargets = []
        let parent = postLine.last
        try? engine.borrowing().setFen(fen: fromFen)
        guard (try? engine.borrowing().makeMove(uci: move.uci)) != nil else { return }
        let childFen = engine.borrowing().getFen()
        postLoading = true
        let holder = engine
        let movetime = AnalysisSettings.movetimeMs
        let parentScore = parent?.score
        let parentMate = parent?.mate
        let parentBest = parent?.bestUci
        Task.detached(priority: .userInitiated) {
            let result = Self.searchPosition(holder, fen: childFen, movetime: movetime)
            await MainActor.run {
                postLoading = false
                guard let result else {
                    postAnalysisFailed = true
                    return
                }
                let classification: MoveClassification? = parentScore.flatMap { ps in
                    classifyExploredMove(
                        beforeScore: ps, beforeMate: parentMate ?? 0,
                        afterScore: result.score, afterMate: result.mate,
                        beforeBest: parentBest ?? "", played: move.uci)
                }
                postLine.append(PostStep(
                    uci: move.uci, san: move.san, fen: childFen,
                    score: result.score, mate: result.mate,
                    bestUci: result.bestUci, bestSan: result.bestSan,
                    classification: classification))
            }
        }
    }

    /// The analysis bar: eval + win share (from the player's side) + the
    /// engine's best move, or the loading/failure state.
    private var postAnalysisBar: some View {
        HStack(spacing: 8) {
            if postLoading {
                ProgressView().controlSize(.small)
                Text("Analyzing…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if postAnalysisFailed {
                Text("Analysis unavailable")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if let step = postLine.last {
                Text(engineLine(step))
                    .font(.subheadline.monospacedDigit())
            }
            Spacer()
            Button("Back to result") {
                exitPostAnalysis()
            }
            .font(.caption)
            .accessibilityIdentifier("exit-post-analysis")
        }
        .frame(maxWidth: .infinity)
    }

    /// The explored line as tappable chips: the guess first, then each
    /// continuation, classified. Tapping a chip truncates the line there.
    private var postLineStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(postLine.enumerated()), id: \.element.id) { idx, step in
                    Button {
                        selectedSquare = nil
                        legalTargets = []
                        postLine = Array(postLine.prefix(idx + 1))
                    } label: {
                        HStack(spacing: 4) {
                            Text(step.san)
                                .font(.caption.weight(.medium))
                            if let classification = step.classification {
                                classificationChip(classification)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            idx == postLine.count - 1
                                ? Color.accentColor.opacity(0.18)
                                : Color.white.opacity(0.06),
                            in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("post-step-\(idx)")
                }
            }
        }
    }

    /// "Mate in 3" / "+1.4 · Win 78% · Best Qd5" for the analysis bar.
    private func engineLine(_ step: PostStep) -> String {
        let scoreText: String
        if step.mate != 0 {
            scoreText = "Mate in \(abs(Int(step.mate)))"
        } else {
            scoreText = String(format: "%+.1f", Double(step.score) / 100)
        }
        var text = scoreText
        if let win = playerWinShare(step) {
            text += " · Win \(Int((win * 100).rounded()))%"
        }
        if let best = step.bestSan, !best.isEmpty {
            text += " · Best \(best)"
        }
        return text
    }

    /// Win share (0...1) for the PLAYER's side from a step's search result,
    /// which is framed from the position's side to move. Mirrors the eval
    /// bar's frame arithmetic without pulling in the review's assessment
    /// plumbing.
    private func playerWinShare(_ step: PostStep) -> Double? {
        let fields = step.fen.split(separator: " ")
        let stmIsWhite = fields.count < 2 || fields[1] == "w"
        let playerIsWhite = (puzzle?.color ?? "w") == "w"
        let whiteShare: Double
        if step.mate != 0 {
            let stmMates = step.mate > 0
            whiteShare = stmIsWhite ? (stmMates ? 1 : 0) : (stmMates ? 0 : 1)
        } else {
            whiteShare = ReviewEval.sideWinShare(
                score: stmIsWhite ? step.score : -step.score, mate: 0) ?? 0.5
        }
        return stmIsWhite == playerIsWhite ? whiteShare : 1 - whiteShare
    }

    private func advance() {
        index += 1
        illegalMoveMessage = nil
        exitPostAnalysis()
        prepareBoard()
    }
}
