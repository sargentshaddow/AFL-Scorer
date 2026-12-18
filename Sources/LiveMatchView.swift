import SwiftUI

struct PendingScore: Identifiable {
    let id = UUID()
    let teamID: UUID
    let kind: ScoreKind
}

struct LiveMatchView: View {
    @EnvironmentObject var store: Store
    let ref: MatchRef

    @State private var pending: PendingScore?
    @State private var showFinish = false
    @State private var showTimeSheet = false
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        if let m = store.match(ref) {
            ScrollView {
                VStack(spacing: 16) {
                    scoreboard(m)
                    clockCard(m)
                    HStack(alignment: .top, spacing: 16) {
                        scoringCard(m, teamID: m.homeID)
                        scoringCard(m, teamID: m.awayID)
                    }
                    kickersCard(m)
                    logCard(m)
                    finishControls(m)
                }
                .padding()
            }
            .background(store.theme.bg.ignoresSafeArea())
            .navigationTitle("\(store.teamName(m.homeID)) v \(store.teamName(m.awayID))")
            .navigationBarTitleDisplayMode(.inline)
            .onReceive(ticker) { _ in store.stopIfExpired(ref) }
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .sheet(item: $pending) { p in PlayerPicker(ref: ref, pending: p) }
            .sheet(isPresented: $showTimeSheet) { TimeSheet(ref: ref) }
            .confirmationDialog("Finish this match?", isPresented: $showFinish, titleVisibility: .visible) {
                Button("Finish and add to ladder") { store.finish(ref) }
                Button("Cancel", role: .cancel) {}
            }
        } else {
            Text("Match not found").foregroundStyle(.secondary)
        }
    }

    // MARK: Scoreboard

    private func scoreboard(_ m: Match) -> some View {
        HStack(spacing: 16) {
            teamScore(m, m.homeID)
            teamScore(m, m.awayID)
        }
    }

    private func teamScore(_ m: Match, _ id: UUID) -> some View {
        VStack(spacing: 4) {
            Text(store.teamName(id)).font(.headline).lineLimit(1)
            Text("\(m.total(id))")
                .font(.system(size: 60, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(store.theme.accent)
            Text("\(m.goals(id)).\(m.behinds(id))")
                .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
        }
        .card()
    }

    // MARK: Clock

    private func clockCard(_ m: Match) -> some View {
        VStack(spacing: 10) {
            TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                let left = Int(ceil(m.timeLeft(at: ctx.date)))
                VStack(spacing: 2) {
                    Text(m.status == .finished ? "Full time" : "Quarter \(m.quarter)")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Text(String(format: "%d:%02d", left / 60, left % 60))
                        .font(.system(size: 64, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    if left == 0 && m.status != .finished {
                        Text("Time!").font(.caption.weight(.semibold)).foregroundStyle(.orange)
                    }
                }
            }
            HStack(spacing: 12) {
                Button {
                    store.toggleClock(ref)
                } label: {
                    Label(m.runningUntil != nil ? "Pause" : "Start",
                          systemImage: m.runningUntil != nil ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(m.status == .finished)

                Button {
                    if m.quarter < 4 { store.nextQuarter(ref) } else { showFinish = true }
                } label: {
                    Text(m.quarter < 4 ? "End quarter" : "Full time").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(m.status == .finished)

                Button { showTimeSheet = true } label: {
                    Label("Set time", systemImage: "clock").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(m.status == .finished)
            }
            .controlSize(.large)
        }
        .card()
    }

    // MARK: Scoring

    private func tap(_ teamID: UUID, _ kind: ScoreKind) {
        if store.tournament(ref.tid)?.isSimple == true {
            store.addScore(ref, teamID: teamID, player: nil, kind: kind)
        } else {
            pending = PendingScore(teamID: teamID, kind: kind)
        }
    }

    private func scoringCard(_ m: Match, teamID: UUID) -> some View {
        VStack(spacing: 10) {
            Text(store.teamName(teamID)).font(.headline).lineLimit(1)
            Button { tap(teamID, .goal) } label: {
                Text("Goal  +6").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 54)
            }
            .buttonStyle(.borderedProminent)
            Button { tap(teamID, .behind) } label: {
                Text("Behind  +1").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 54)
            }
            .buttonStyle(.bordered)
        }
        .disabled(m.status == .finished)
        .card()
    }

    // MARK: Goal kickers

    private func kickersCard(_ m: Match) -> some View {
        var tally: [String: (g: Int, b: Int)] = [:]
        for e in m.events {
            guard let n = e.playerName else { continue }
            var t = tally[n] ?? (0, 0)
            if e.kind == .goal { t.g += 1 } else { t.b += 1 }
            tally[n] = t
        }
        let sorted = tally.sorted { ($0.value.g, $0.value.b, $1.key) > ($1.value.g, $1.value.b, $0.key) }
        return Group {
            if !sorted.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Scorers").font(.headline)
                    ForEach(sorted, id: \.key) { item in
                        HStack {
                            Text(item.key)
                            Spacer()
                            Text("\(item.value.g) goals, \(item.value.b) behinds")
                                .foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                .card()
            }
        }
    }

    // MARK: Log

    private func logCard(_ m: Match) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Scoring log").font(.headline)
                Spacer()
                Button("Undo last") { store.undoLast(ref) }
                    .disabled(m.events.isEmpty || m.status == .finished)
            }
            if m.events.isEmpty {
                Text("Nothing scored yet.").foregroundStyle(.secondary)
            }
            ForEach(Array(m.events.reversed())) { e in
                HStack {
                    Text("Q\(e.quarter) \(e.clock)")
                        .foregroundStyle(.secondary).monospacedDigit()
                        .frame(width: 80, alignment: .leading)
                    Text(e.playerName.map { "\(e.kind.label) · \($0)" } ?? e.kind.label)
                    Spacer()
                    Text(store.teamName(e.teamID)).foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
        }
        .card()
    }

    // MARK: Finish

    @ViewBuilder
    private func finishControls(_ m: Match) -> some View {
        if m.status == .finished {
            Button("Reopen match") { store.reopen(ref) }
                .buttonStyle(.bordered).controlSize(.large)
        } else {
            Button("Finish match") { showFinish = true }
                .buttonStyle(.bordered).controlSize(.large)
        }
    }
}

// MARK: - Player picker

struct PlayerPicker: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    let ref: MatchRef
    let pending: PendingScore

    var body: some View {
        let team = store.team(pending.teamID)
        NavigationStack {
            List {
                Section("Who scored the \(pending.kind == .goal ? "goal" : "behind")?") {
                    ForEach(team?.players ?? []) { p in
                        Button { record(p) } label: {
                            Text(p.name).foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Button { record(nil) } label: {
                        Text("Unknown / other").foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .themed()
            .navigationTitle(team?.name ?? "Team")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func record(_ player: Player?) {
        store.addScore(ref, teamID: pending.teamID, player: player, kind: pending.kind)
        dismiss()
    }
}

// MARK: - Set time

struct TimeSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    let ref: MatchRef
    @State private var minutes = 20
    @State private var seconds = 0
    @State private var quarterMinutes = 20

    var body: some View {
        NavigationStack {
            Form {
                Section("Time left in this quarter") {
                    Stepper("\(minutes) min", value: $minutes, in: 0...60)
                    Stepper("\(seconds) sec", value: $seconds, in: 0...59)
                }
                Section {
                    Stepper("\(quarterMinutes) min per quarter", value: $quarterMinutes, in: 1...30)
                } header: {
                    Text("Quarter length")
                } footer: {
                    Text("Applies from the next quarter onwards.")
                }
            }
            .themed()
            .navigationTitle("Set time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.setClock(ref, minutes: minutes, seconds: seconds, quarterMinutes: quarterMinutes)
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let m = store.match(ref) {
                    let left = Int(ceil(m.timeLeft()))
                    minutes = left / 60
                    seconds = left % 60
                    quarterMinutes = m.quarterMinutes
                }
            }
        }
        .presentationDetents([.medium])
    }
}
