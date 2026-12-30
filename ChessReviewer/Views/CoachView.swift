import SwiftUI

/// The account page's Coach tab: what the player's own analyzed games say
/// about WHERE the games are lost — phase, time control, opening family —
/// with plain-language insights on top. Feeds from the CoachAnalysis
/// aggregation over stored analyses; recomputed off the main thread and
/// cached like the Stats dashboard (a 30k-game account must not pin the
/// main thread on every render).
struct CoachView: View {
    @EnvironmentObject private var model: AppModel
    let profile: PlayerProfile

    private struct CoachSnapshot {
        var summary = CoachAnalysis.Summary()
        var loaded = false
    }
    @State private var snapshot = CoachSnapshot()

    /// Cheap identity for the account's analyzed-game set: the game list's
    /// shape plus a rough analysis-presence signal, so the snapshot rebuilds
    /// when new games or analyses land but not on every model publish.
    private var coachKey: String {
        let games = model.games[profile.id] ?? []
        let middle = games.isEmpty ? "-" : games[games.count / 2].id
        return "\(games.count)|\(games.first?.id ?? "-")|\(middle)"
    }

    var body: some View {
        List {
            if !snapshot.loaded {
                Section {
                    ProgressView("Reading your analyzed games…")
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            } else if snapshot.summary.gamesAnalyzed == 0 {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No analyzed games yet").font(.headline)
                        Text("Analyze a few games (Analyze All, or games as you open them) and the Coach will point at where your games actually slip away.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Section("Overview") {
                    HStack(spacing: 0) {
                        statTile("Games", "\(snapshot.summary.gamesAnalyzed)", nil)
                        statTile("Accuracy",
                                 snapshot.summary.avgAccuracy.map { String(format: "%.1f%%", $0) } ?? "—",
                                 nil)
                        statTile("M&B / 100",
                                 snapshot.summary.mistakeBlunderRate.map { String(format: "%.1f", $0) } ?? "—",
                                 nil)
                    }
                    Text("M&B = mistakes + blunders per 100 of your non-book moves.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                if !snapshot.summary.insights.isEmpty {
                    Section("Insights") {
                        ForEach(snapshot.summary.insights, id: \.self) { insight in
                            Label {
                                Text(insight)
                                    .font(.subheadline)
                            } icon: {
                                Image(systemName: "lightbulb.fill")
                                    .foregroundStyle(.yellow)
                            }
                        }
                    }
                }

                phaseSection
                timeControlSection
                openingSection
            }
        }
        .navigationTitle("Coach")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: coachKey) { await reload() }
    }

    @ViewBuilder
    private var phaseSection: some View {
        if !snapshot.summary.phases.isEmpty {
            Section("By phase") {
                ForEach(snapshot.summary.phases) { phase in
                    HStack {
                        Text(phase.name)
                        Spacer()
                        Text("\(Int(phase.moves)) moves")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.0f%%", phase.mistakeBlunderRate))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(rateColor(phase.mistakeBlunderRate))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var timeControlSection: some View {
        if !snapshot.summary.timeControls.isEmpty {
            Section("By time control") {
                ForEach(snapshot.summary.timeControls) { slice in
                    HStack {
                        Text(slice.name)
                        Spacer()
                        Text("\(slice.games) games")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.0f%%", slice.mistakeBlunderRate))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(rateColor(slice.mistakeBlunderRate))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var openingSection: some View {
        if !snapshot.summary.openings.isEmpty {
            Section("By opening") {
                ForEach(snapshot.summary.openings) { slice in
                    HStack {
                        Text(slice.name)
                            .lineLimit(1)
                        Spacer()
                        Text("\(slice.games) games")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.0f%%", slice.mistakeBlunderRate))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(rateColor(slice.mistakeBlunderRate))
                    }
                }
            }
        }
    }

    /// Rate coloring: at or below the overall rate reads neutral-to-good;
    /// clearly above it reads as a warning.
    private func rateColor(_ rate: Double) -> Color {
        guard let overall = snapshot.summary.mistakeBlunderRate else { return .primary }
        if rate > overall + 3 { return .red }
        if rate < overall - 3 { return .green }
        return .primary
    }

    private func statTile(_ label: String, _ value: String, _ tint: Color?) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint ?? .primary)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("coach-stat-\(label)")
    }

    private func reload() async {
        let summary = await model.coachSummary(profile)
        snapshot = CoachSnapshot(summary: summary, loaded: true)
    }
}