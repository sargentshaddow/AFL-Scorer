import SwiftUI

// MARK: - Colours and themes

extension Color {
    init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }
}

struct Theme: Identifiable {
    let id: String
    let bg: Color
    let card: Color
    let accent: Color
    let dark: Bool

    init(_ id: String, bg: String, card: String, accent: String, dark: Bool = false) {
        self.id = id
        self.bg = Color(hex: bg)
        self.card = Color(hex: card)
        self.accent = Color(hex: accent)
        self.dark = dark
    }

    static let all: [Theme] = [
        Theme("Sage",     bg: "EEF3EA", card: "FFFFFF", accent: "7FA68C"),
        Theme("Blush",    bg: "FBEFEF", card: "FFFFFF", accent: "D78C9C"),
        Theme("Sky",      bg: "EDF3FA", card: "FFFFFF", accent: "6FA0D0"),
        Theme("Lavender", bg: "F3F0FA", card: "FFFFFF", accent: "9A8AC8"),
        Theme("Sand",     bg: "F8F2E8", card: "FFFFFF", accent: "C49A6C"),
        Theme("Dusk",     bg: "1F2430", card: "2C3344", accent: "8FB4E3", dark: true)
    ]

    static func named(_ name: String) -> Theme {
        all.first { $0.id == name } ?? all[0]
    }
}

// MARK: - Data models

struct Player: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
}

struct Team: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var players: [Player] = []
    var logo: Data? = nil
}

enum ScoreKind: String, Codable {
    case goal, behind
    var points: Int { self == .goal ? 6 : 1 }
    var label: String { self == .goal ? "Goal" : "Behind" }
}

struct ScoreEvent: Identifiable, Codable, Hashable {
    var id = UUID()
    var teamID: UUID
    var playerName: String?
    var kind: ScoreKind
    var quarter: Int
    var clock: String
}

enum MatchStatus: String, Codable {
    case scheduled, live, finished
}

struct Match: Identifiable, Codable, Hashable {
    var id = UUID()
    var homeID: UUID
    var awayID: UUID
    var venue: String = ""
    var quarterMinutes: Int
    var status: MatchStatus = .scheduled
    var quarter: Int = 1
    var remaining: Double
    var runningUntil: Date? = nil
    var events: [ScoreEvent] = []

    init(homeID: UUID, awayID: UUID, quarterMinutes: Int, venue: String = "") {
        self.homeID = homeID
        self.awayID = awayID
        self.quarterMinutes = quarterMinutes
        self.venue = venue
        self.remaining = Double(quarterMinutes * 60)
    }

    func goals(_ team: UUID) -> Int { events.filter { $0.teamID == team && $0.kind == .goal }.count }
    func behinds(_ team: UUID) -> Int { events.filter { $0.teamID == team && $0.kind == .behind }.count }
    func total(_ team: UUID) -> Int { goals(team) * 6 + behinds(team) }

    func timeLeft(at now: Date = Date()) -> Double {
        if let end = runningUntil { return max(0, end.timeIntervalSince(now)) }
        return remaining
    }
}

struct FixtureRound: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var matches: [Match] = []
}

struct Tournament: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var teamIDs: [UUID]
    var quarterMinutes: Int
    var rounds: [FixtureRound] = []
    var simpleMode: Bool? = nil
    var isSimple: Bool { simpleMode ?? false }
}

struct MatchRef: Hashable {
    let tid: UUID
    let rid: UUID
    let mid: UUID
}

struct LadderRow: Identifiable {
    let id: UUID
    let name: String
    var played = 0, won = 0, lost = 0, drawn = 0
    var pf = 0, pa = 0
    var points: Int { won * 4 + drawn * 2 }
    var percentage: Double {
        if pa == 0 { return pf == 0 ? 0 : 999.9 }
        return Double(pf) / Double(pa) * 100
    }
}

// MARK: - Store

final class Store: ObservableObject {
    @Published var teams: [Team] = [] { didSet { save() } }
    @Published var tournaments: [Tournament] = [] { didSet { save() } }
    @Published var themeName: String = UserDefaults.standard.string(forKey: "theme") ?? "Sage" {
        didSet { UserDefaults.standard.set(themeName, forKey: "theme") }
    }

    var theme: Theme { Theme.named(themeName) }

    private struct Snapshot: Codable {
        var teams: [Team]
        var tournaments: [Tournament]
    }

    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("afl-data.json")
    }

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let snap = try? JSONDecoder().decode(Snapshot.self, from: data) {
            teams = snap.teams
            tournaments = snap.tournaments
        }
    }

    private func save() {
        let snap = Snapshot(teams: teams, tournaments: tournaments)
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    // MARK: Lookups

    func teamName(_ id: UUID) -> String { teams.first { $0.id == id }?.name ?? "Unknown team" }
    func team(_ id: UUID) -> Team? { teams.first { $0.id == id } }
    func tournament(_ id: UUID) -> Tournament? { tournaments.first { $0.id == id } }

    func match(_ ref: MatchRef) -> Match? {
        tournament(ref.tid)?.rounds.first { $0.id == ref.rid }?.matches.first { $0.id == ref.mid }
    }

    // MARK: Tournament editing

    func createTournament(name: String, teamIDs: [UUID], quarterMinutes: Int, generate: Bool, simple: Bool = false) {
        var t = Tournament(name: name, teamIDs: teamIDs, quarterMinutes: quarterMinutes)
        t.simpleMode = simple
        if generate { t.rounds = Store.roundRobin(teamIDs, quarterMinutes: quarterMinutes) }
        else { t.rounds = [FixtureRound(name: "Round 1")] }
        tournaments.append(t)
    }

    static func roundRobin(_ ids: [UUID], quarterMinutes: Int) -> [FixtureRound] {
        guard ids.count >= 2 else { return [] }
        var list: [UUID?] = ids
        if list.count % 2 == 1 { list.append(nil) }
        let n = list.count
        var rounds: [FixtureRound] = []
        for r in 0..<(n - 1) {
            var matches: [Match] = []
            for i in 0..<(n / 2) {
                if let a = list[i], let b = list[n - 1 - i] {
                    matches.append(r % 2 == 0
                        ? Match(homeID: a, awayID: b, quarterMinutes: quarterMinutes)
                        : Match(homeID: b, awayID: a, quarterMinutes: quarterMinutes))
                }
            }
            rounds.append(FixtureRound(name: "Round \(r + 1)", matches: matches))
            let last = list.removeLast()
            list.insert(last, at: 1)
        }
        return rounds
    }

    func addRound(_ tid: UUID) {
        guard let ti = tournaments.firstIndex(where: { $0.id == tid }) else { return }
        let n = tournaments[ti].rounds.count + 1
        tournaments[ti].rounds.append(FixtureRound(name: "Round \(n)"))
    }

    func addMatch(tid: UUID, rid: UUID, home: UUID, away: UUID, venue: String) {
        guard let ti = tournaments.firstIndex(where: { $0.id == tid }),
              let ri = tournaments[ti].rounds.firstIndex(where: { $0.id == rid }) else { return }
        let q = tournaments[ti].quarterMinutes
        tournaments[ti].rounds[ri].matches.append(Match(homeID: home, awayID: away, quarterMinutes: q, venue: venue))
    }

    func deleteMatches(tid: UUID, rid: UUID, at offsets: IndexSet) {
        guard let ti = tournaments.firstIndex(where: { $0.id == tid }),
              let ri = tournaments[ti].rounds.firstIndex(where: { $0.id == rid }) else { return }
        tournaments[ti].rounds[ri].matches.remove(atOffsets: offsets)
    }

    // MARK: Match editing

    func mutate(_ ref: MatchRef, _ change: (inout Match) -> Void) {
        guard let ti = tournaments.firstIndex(where: { $0.id == ref.tid }),
              let ri = tournaments[ti].rounds.firstIndex(where: { $0.id == ref.rid }),
              let mi = tournaments[ti].rounds[ri].matches.firstIndex(where: { $0.id == ref.mid }) else { return }
        change(&tournaments[ti].rounds[ri].matches[mi])
    }

    func toggleClock(_ ref: MatchRef) {
        mutate(ref) { m in
            if m.runningUntil != nil {
                m.remaining = m.timeLeft()
                m.runningUntil = nil
            } else if m.remaining > 0 {
                m.runningUntil = Date().addingTimeInterval(m.remaining)
                if m.status == .scheduled { m.status = .live }
            }
        }
    }

    func stopIfExpired(_ ref: MatchRef) {
        mutate(ref) { m in
            if m.runningUntil != nil && m.timeLeft() <= 0 {
                m.remaining = 0
                m.runningUntil = nil
            }
        }
    }

    func nextQuarter(_ ref: MatchRef) {
        mutate(ref) { m in
            m.runningUntil = nil
            if m.quarter < 4 {
                m.quarter += 1
                m.remaining = Double(m.quarterMinutes * 60)
            } else {
                m.remaining = 0
            }
        }
    }

    func setClock(_ ref: MatchRef, minutes: Int, seconds: Int, quarterMinutes: Int) {
        mutate(ref) { m in
            let wasRunning = m.runningUntil != nil
            m.remaining = Double(minutes * 60 + seconds)
            m.runningUntil = wasRunning ? Date().addingTimeInterval(m.remaining) : nil
            m.quarterMinutes = quarterMinutes
        }
    }

    func addScore(_ ref: MatchRef, teamID: UUID, player: Player?, kind: ScoreKind) {
        mutate(ref) { m in
            if m.status == .scheduled { m.status = .live }
            let elapsed = max(0, Double(m.quarterMinutes * 60) - m.timeLeft())
            let clock = String(format: "%d:%02d", Int(elapsed) / 60, Int(elapsed) % 60)
            m.events.append(ScoreEvent(teamID: teamID, playerName: player?.name, kind: kind,
                                       quarter: m.quarter, clock: clock))
        }
    }

    func undoLast(_ ref: MatchRef) {
        mutate(ref) { m in _ = m.events.popLast() }
    }

    func finish(_ ref: MatchRef) {
        mutate(ref) { m in
            m.remaining = m.timeLeft()
            m.runningUntil = nil
            m.status = .finished
        }
    }

    func reopen(_ ref: MatchRef) {
        mutate(ref) { m in m.status = .live }
    }

    // MARK: Ladder

    func ladder(_ tid: UUID) -> [LadderRow] {
        guard let t = tournament(tid) else { return [] }
        var rows: [UUID: LadderRow] = [:]
        for id in t.teamIDs { rows[id] = LadderRow(id: id, name: teamName(id)) }
        for round in t.rounds {
            for m in round.matches where m.status == .finished {
                let h = m.total(m.homeID), a = m.total(m.awayID)
                for (id, pf, pa) in [(m.homeID, h, a), (m.awayID, a, h)] {
                    var r = rows[id] ?? LadderRow(id: id, name: teamName(id))
                    r.played += 1
                    r.pf += pf
                    r.pa += pa
                    if pf > pa { r.won += 1 } else if pf < pa { r.lost += 1 } else { r.drawn += 1 }
                    rows[id] = r
                }
            }
        }
        return rows.values.sorted {
            if $0.points != $1.points { return $0.points > $1.points }
            if $0.percentage != $1.percentage { return $0.percentage > $1.percentage }
            return $0.name < $1.name
        }
    }
}
