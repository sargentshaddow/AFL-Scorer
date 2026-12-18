import SwiftUI

struct TournamentsView: View {
    @EnvironmentObject var store: Store
    @State private var showNew = false

    var body: some View {
        NavigationStack {
            List {
                if store.tournaments.isEmpty {
                    Text("No tournaments yet. Add some teams, then tap + to create one.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.tournaments) { t in
                    NavigationLink(value: t.id) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name).font(.headline)
                            Text("\(t.teamIDs.count) teams · \(t.rounds.count) rounds")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { store.tournaments.remove(atOffsets: $0) }
            }
            .themed()
            .navigationTitle("Tournaments")
            .navigationDestination(for: UUID.self) { TournamentDetailView(tid: $0) }
            .navigationDestination(for: MatchRef.self) { LiveMatchView(ref: $0) }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showNew = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showNew) { NewTournamentView() }
        }
    }
}

struct NewTournamentView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var minutes = 20
    @State private var selected = Set<UUID>()
    @State private var generate = true
    @State private var simple = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") { TextField("e.g. Summer Cup", text: $name) }
                Section("Quarter length") {
                    Stepper("\(minutes) minutes", value: $minutes, in: 1...30)
                }
                Section {
                    Picker("Scoring", selection: $simple) {
                        Text("Complex").tag(false)
                        Text("Simple").tag(true)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Scoring mode")
                } footer: {
                    Text(simple
                         ? "Simple: tap Goal or Behind, no player names. Quick for a casual game."
                         : "Complex: each score asks which player kicked it, so scorers and the scorers list are kept.")
                }
                Section("Teams") {
                    if store.teams.isEmpty {
                        Text("Add teams in the Teams tab first.").foregroundStyle(.secondary)
                    }
                    ForEach(store.teams) { t in
                        Button {
                            if selected.contains(t.id) { selected.remove(t.id) } else { selected.insert(t.id) }
                        } label: {
                            HStack {
                                Text(t.name).foregroundStyle(.primary)
                                Spacer()
                                if selected.contains(t.id) {
                                    Image(systemName: "checkmark").foregroundStyle(store.theme.accent)
                                }
                            }
                        }
                    }
                }
                Section {
                    Toggle("Auto-create round-robin fixture", isOn: $generate)
                } footer: {
                    Text("Every team plays every other team once. You can still add or remove matches and rounds afterwards.")
                }
            }
            .themed()
            .navigationTitle("New Tournament")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        let ids = store.teams.map(\.id).filter { selected.contains($0) }
                        store.createTournament(name: name.trimmingCharacters(in: .whitespaces),
                                               teamIDs: ids, quarterMinutes: minutes, generate: generate, simple: simple)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || selected.count < 2)
                }
            }
        }
    }
}

struct TournamentDetailView: View {
    @EnvironmentObject var store: Store
    let tid: UUID
    @State private var tab = 0

    var body: some View {
        if let t = store.tournament(tid) {
            VStack(spacing: 0) {
                Picker("View", selection: $tab) {
                    Text("Fixture").tag(0)
                    Text("Ladder").tag(1)
                }
                .pickerStyle(.segmented)
                .padding()
                if tab == 0 { FixtureList(tid: tid) } else { LadderView(tid: tid) }
            }
            .background(store.theme.bg.ignoresSafeArea())
            .navigationTitle(t.name)
        }
    }
}

struct RoundRef: Identifiable {
    let rid: UUID
    var id: UUID { rid }
}

struct FixtureList: View {
    @EnvironmentObject var store: Store
    let tid: UUID
    @State private var addTo: RoundRef?

    var body: some View {
        if let t = store.tournament(tid) {
            List {
                ForEach(t.rounds) { round in
                    Section {
                        ForEach(round.matches) { m in
                            NavigationLink(value: MatchRef(tid: tid, rid: round.id, mid: m.id)) {
                                MatchRow(match: m)
                            }
                        }
                        .onDelete { store.deleteMatches(tid: tid, rid: round.id, at: $0) }
                        Button { addTo = RoundRef(rid: round.id) } label: {
                            Label("Add match", systemImage: "plus.circle")
                        }
                    } header: {
                        Text(round.name)
                    }
                }
                Section {
                    Button { store.addRound(tid) } label: {
                        Label("Add round", systemImage: "plus.square.on.square")
                    }
                }
            }
            .themed()
            .sheet(item: $addTo) { target in
                AddMatchView(tid: tid, rid: target.rid)
            }
        }
    }
}

struct MatchRow: View {
    @EnvironmentObject var store: Store
    let match: Match

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                teamLine(match.homeID)
                teamLine(match.awayID)
                if !match.venue.isEmpty {
                    Text(match.venue).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(statusText)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(statusColor.opacity(0.25), in: Capsule())
        }
        .padding(.vertical, 4)
    }

    private func teamLine(_ id: UUID) -> some View {
        HStack {
            Text(store.teamName(id)).font(.body.weight(.medium))
            if match.status != .scheduled {
                Text("\(match.goals(id)).\(match.behinds(id))  \(match.total(id))")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    private var statusText: String {
        switch match.status {
        case .scheduled: return "Scheduled"
        case .live: return "Live"
        case .finished: return "Final"
        }
    }

    private var statusColor: Color {
        switch match.status {
        case .scheduled: return .gray
        case .live: return .orange
        case .finished: return store.theme.accent
        }
    }
}

struct AddMatchView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    let tid: UUID
    let rid: UUID
    @State private var home: UUID?
    @State private var away: UUID?
    @State private var venue = ""

    var body: some View {
        let ids = store.tournament(tid)?.teamIDs ?? []
        NavigationStack {
            Form {
                Picker("Home team", selection: $home) {
                    Text("Choose").tag(UUID?.none)
                    ForEach(ids, id: \.self) { Text(store.teamName($0)).tag(Optional($0)) }
                }
                Picker("Away team", selection: $away) {
                    Text("Choose").tag(UUID?.none)
                    ForEach(ids, id: \.self) { Text(store.teamName($0)).tag(Optional($0)) }
                }
                TextField("Venue (optional)", text: $venue)
            }
            .themed()
            .navigationTitle("Add Match")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        if let h = home, let a = away {
                            store.addMatch(tid: tid, rid: rid, home: h, away: a, venue: venue)
                            dismiss()
                        }
                    }
                    .disabled(home == nil || away == nil || home == away)
                }
            }
        }
    }
}

struct LadderView: View {
    @EnvironmentObject var store: Store
    @AppStorage("ladderComplex") private var complex = false
    let tid: UUID

    var body: some View {
        let rows = store.ladder(tid)
        VStack(spacing: 0) {
            Picker("Ladder style", selection: $complex) {
                Text("Simple").tag(false)
                Text("Complex").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.bottom, 8)

            List {
                Section {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, r in
                        if complex {
                            complexRow(index, r)
                        } else {
                            simpleRow(index, r)
                        }
                    }
                } header: {
                    Text("Ladder")
                } footer: {
                    Text("4 points for a win, 2 for a draw. Only finished matches count. Ties are split by percentage.")
                }
            }
        }
        .themed()
    }

    private func simpleRow(_ index: Int, _ r: LadderRow) -> some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.headline).monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 24)
            TeamLogo(data: store.team(r.id)?.logo, name: r.name, size: 36)
            Text(r.name)
                .font(.headline)
                .lineLimit(2)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(r.points) pts")
                    .font(.headline).monospacedDigit()
                    .foregroundStyle(store.theme.accent)
                Text("\(r.won)-\(r.lost)-\(r.drawn)")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.vertical, 4)
    }

    private func complexRow(_ index: Int, _ r: LadderRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("\(index + 1)")
                    .font(.headline).monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                TeamLogo(data: store.team(r.id)?.logo, name: r.name, size: 32)
                Text(r.name)
                    .font(.headline)
                    .lineLimit(2)
                Spacer()
                Text("\(r.points) pts")
                    .font(.headline).monospacedDigit()
                    .foregroundStyle(store.theme.accent)
            }
            HStack(spacing: 0) {
                stat("P", "\(r.played)")
                stat("W", "\(r.won)")
                stat("L", "\(r.lost)")
                stat("D", "\(r.drawn)")
                stat("For", "\(r.pf)")
                stat("Ag", "\(r.pa)")
                stat("%", String(format: "%.1f", r.percentage))
            }
        }
        .padding(.vertical, 4)
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }
}
