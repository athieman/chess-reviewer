# Apple Review reply (Guideline 2.1 — Information Needed)

Paste into the Resolution Center reply AND the App Review Information
Notes field. Attach the screen recording (physical device, starts at
app launch) to the Resolution Center message.

---

Hello,

Thank you for the opportunity to provide additional information about
Chess Reviewer (version 1.0).

1. Screen recording

A screen recording captured on a physical iPhone is attached to this
Resolution Center message. It begins with launching the app from the
Home Screen and shows the typical user flow: adding an account,
importing games, running on-device analysis, reviewing a game move by
move (classification, evaluation bar, spoken explanations, and the
"find the better move" pause), and solving puzzles. The app has no
account registration, login, or account-deletion flow, no
user-generated content, and no paid content or features.

2. Purpose and target audience

Chess Reviewer helps chess players learn from their own games. It
imports a player's game history, analyzes every move with the
Stockfish 19 engine on-device, classifies each move (Blunder, Mistake,
Inaccuracy, etc.), explains mistakes in plain language (optionally
spoken aloud), and generates puzzles from the player's own mistakes
and blunders for practice. The target audience is chess players of any
level who want to review and improve their games. The problem it
solves: cloud chess-analysis services queue games and charge for
depth; Chess Reviewer does the same analysis privately, instantly, and
entirely on the user's device.

3. Setup and access instructions

The app requires no account or sign-up. To try it:

1. Launch the app.
2. Tap "Add Account" and choose Chess.com.
3. Enter the username Apple-Review (a public chess.com account with a
   sample of games). The app fetches this account's public game
   history directly from chess.com's public API.
4. Select the games and start analysis; reviews and puzzles become
   available as analysis completes.

No credentials are required — the demo account is a public profile,
and there is no login anywhere in the app.

4. External services used

- chess.com public API
  (https://www.chess.com/newsview/published-data-api) — fetches public
  game histories by username, requested directly from the user's
  device.
- Lichess public API (https://lichess.org/api) — same, for Lichess
  accounts; optional.
- Stockfish 19 — the chess engine, bundled inside the app and running
  entirely on-device; no network calls.

The app has no server of its own and uses no third-party SDKs.

5. Regional differences

None. The app functions identically in all regions; it contains no
region-specific content or features.

6. Regulated industries / protected third-party material

Not applicable. The app is not related to any regulated industry. It
mentions chess.com and Lichess only as the sources of public game
data; the App Store description states that Chess Reviewer is not
affiliated with or endorsed by them. The app is open-source software
(GPL-3.0) built on Stockfish 19 (GPL-3.0); complete corresponding
source code is available at https://github.com/athieman/chess-reviewer
and https://github.com/athieman/chess-reviewer-engine.

7. In-App Purchase

The app has no In-App Purchases. It is free, contains no purchases,
subscriptions, ads, or external payment links, and unlocks nothing.

Please let us know if you need anything else.
