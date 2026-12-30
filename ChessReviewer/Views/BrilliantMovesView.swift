import SwiftUI

/// The account page's Brilliant gallery: every brilliant move the player
/// has played across their analyzed games, newest first, each with the
/// engine's explanation of WHY the sacrifice was sound. Tapping an entry
/// opens that game's review parked on the moment.
struct BrilliantMovesView: View {
    @EnvironmentObject private var model: AppModel
    let profile: PlayerProfile

    @State private var entries: [BrilliantMoveEntry] = []
    @State private var loaded = false

    /// Cheap identity for the account's analyzed-game set (same shape as the
    /// Coach's): rebuild when the library's shape changes, not on every
    /// model publish.
    private var galleryKey: String {
        let games = model.games[profile.id] ?? []
        let middle = games.isEmpty ? "-" : games[games.count / 2].id
        return "\(games.count)|\(games.first?.id ?? "-")|\(middle)"
    }

    var body: some View {
        List {
            if !loaded {
                Section {
                    ProgressView("Scanning your analyzed games…")
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            } else if entries.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No brilliant moves yet").font(.headline)
                        Text("When the engine sees you sacrifice material on the only path that holds — a sound piece sacrifice no safer move matches — it lands here with the reason why.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Section {
                    Text(entrySummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(entries) { entry in
                    NavigationLink {
                        GameReviewView(game: entry.game, profile: profile, initialPly: entry.ply)
                    } label: {
                        brilliantRow(entry)
                    }
                }
            }
        }
        .navigationTitle("Brilliant")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: galleryKey) { await reload() }
    }

    private var entrySummary: String {
        let games = Set(entries.map { $0.game.id }).count
        let moveWord = entries.count == 1 ? "move" : "moves"
        let gameWord = games == 1 ? "game" : "games"
        return "\(entries.count) brilliant \(moveWord) across \(games) analyzed \(gameWord)."
    }

    private func brilliantRow(_ entry: BrilliantMoveEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "wand.and.stars")
                    .foregroundStyle(Theme.gold)
                Text("\(plyLabel(entry.ply)) \(entry.san)!!")
                    .font(.headline)
            }
            Text(gameLine(entry))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let explanation = entry.explanation {
                Text(explanation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("brilliant-entry-\(entry.id)")
    }

    private func gameLine(_ entry: BrilliantMoveEntry) -> String {
        let opponent = GameResults.opponentName(entry.game, username: profile.username)
        var line = "vs \(opponent) · \(entry.game.result.label)"
        if let end = entry.game.endTime {
            line += " · " + end.formatted(date: .abbreviated, time: .omitted)
        }
        return line
    }

    private func reload() async {
        let found = await model.brilliantMoves(profile)
        entries = found
        loaded = true
    }
}