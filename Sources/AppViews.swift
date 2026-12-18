import SwiftUI
import PhotosUI

@main
struct AFLScoreApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store)
        }
    }
}

// MARK: - Team logos

/// Shrinks a picked image so it stays small when saved with the team.
func compressLogo(_ data: Data) -> Data? {
    guard let image = UIImage(data: data) else { return nil }
    let maxSide: CGFloat = 240
    let scale = min(1, maxSide / max(image.size.width, image.size.height))
    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let renderer = UIGraphicsImageRenderer(size: size)
    let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    return resized.jpegData(compressionQuality: 0.8)
}

struct TeamLogo: View {
    @EnvironmentObject var store: Store
    let data: Data?
    let name: String
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Circle().fill(store.theme.accent.opacity(0.25))
                    Text(String(name.prefix(1)).uppercased())
                        .font(.system(size: size * 0.45, weight: .semibold, design: .rounded))
                        .foregroundStyle(store.theme.accent)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

struct LogoPicker: View {
    @Binding var logo: Data?
    @State private var item: PhotosPickerItem?

    var body: some View {
        HStack(spacing: 14) {
            TeamLogo(data: logo, name: "", size: 56)
            PhotosPicker(selection: $item, matching: .images) {
                Text(logo == nil ? "Add logo" : "Change logo")
            }
            Spacer()
            if logo != nil {
                Button("Remove", role: .destructive) { logo = nil }
                    .buttonStyle(.borderless)
            }
        }
        .onChange(of: item) { newItem in
            Task {
                if let raw = try? await newItem?.loadTransferable(type: Data.self),
                   let small = compressLogo(raw) {
                    logo = small
                }
            }
        }
    }
}

struct NewTeamView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var logo: Data?

    var body: some View {
        NavigationStack {
            Form {
                Section("Team name") {
                    TextField("e.g. Geelong", text: $name)
                }
                Section("Logo (optional)") {
                    LogoPicker(logo: $logo)
                }
            }
            .themed()
            .navigationTitle("New Team")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.teams.append(Team(name: name.trimmingCharacters(in: .whitespaces), logo: logo))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - Theming helpers

struct Themed: ViewModifier {
    @EnvironmentObject var store: Store
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(store.theme.bg.ignoresSafeArea())
    }
}

struct CardStyle: ViewModifier {
    @EnvironmentObject var store: Store
    func body(content: Content) -> some View {
        content
            .padding()
            .frame(maxWidth: .infinity)
            .background(store.theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

extension View {
    func themed() -> some View { modifier(Themed()) }
    func card() -> some View { modifier(CardStyle()) }
}

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        TabView {
            TournamentsView()
                .tabItem { Label("Tournaments", systemImage: "trophy") }
            TeamsView()
                .tabItem { Label("Teams", systemImage: "person.3") }
            ThemesView()
                .tabItem { Label("Themes", systemImage: "paintpalette") }
        }
        .tint(store.theme.accent)
        .preferredColorScheme(store.theme.dark ? .dark : .light)
    }
}

// MARK: - Teams

struct TeamsView: View {
    @EnvironmentObject var store: Store
    @State private var showAdd = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                if store.teams.isEmpty {
                    Text("No teams yet. Tap + to add your first team.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.teams) { team in
                    NavigationLink(value: team.id) {
                        HStack(spacing: 12) {
                            TeamLogo(data: team.logo, name: team.name, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(team.name).font(.headline)
                                Text("\(team.players.count) players")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { store.teams.remove(atOffsets: $0) }
            }
            .themed()
            .navigationTitle("Teams")
            .navigationDestination(for: UUID.self) { TeamDetailView(teamID: $0) }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { newName = ""; showAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showAdd) { NewTeamView() }
        }
    }
}

struct TeamDetailView: View {
    @EnvironmentObject var store: Store
    let teamID: UUID
    @State private var newPlayer = ""

    private var trimmed: String { newPlayer.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        if let i = store.teams.firstIndex(where: { $0.id == teamID }) {
            List {
                Section("Team name") {
                    TextField("Team name", text: $store.teams[i].name)
                }
                Section("Logo") {
                    LogoPicker(logo: $store.teams[i].logo)
                }
                Section("Players (\(store.teams[i].players.count))") {
                    ForEach($store.teams[i].players) { $p in
                        TextField("Player name", text: $p.name)
                    }
                    .onDelete { store.teams[i].players.remove(atOffsets: $0) }
                    HStack {
                        TextField("Add player", text: $newPlayer)
                            .onSubmit(addPlayer)
                        Button("Add", action: addPlayer)
                            .buttonStyle(.borderless)
                            .disabled(trimmed.isEmpty)
                    }
                }
            }
            .themed()
            .navigationTitle(store.teams[i].name)
        }
    }

    private func addPlayer() {
        guard !trimmed.isEmpty,
              let i = store.teams.firstIndex(where: { $0.id == teamID }) else { return }
        store.teams[i].players.append(Player(name: trimmed))
        newPlayer = ""
    }
}

// MARK: - Themes

struct ThemesView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        NavigationStack {
            List {
                ForEach(Theme.all) { t in
                    Button {
                        store.themeName = t.id
                    } label: {
                        HStack(spacing: 14) {
                            HStack(spacing: -8) {
                                swatch(t.bg)
                                swatch(t.card)
                                swatch(t.accent)
                            }
                            Text(t.id).foregroundStyle(.primary)
                            Spacer()
                            if store.themeName == t.id {
                                Image(systemName: "checkmark").foregroundStyle(store.theme.accent)
                            }
                        }
                    }
                }
            }
            .themed()
            .navigationTitle("Themes")
        }
    }

    private func swatch(_ c: Color) -> some View {
        Circle().fill(c).frame(width: 30, height: 30)
            .overlay(Circle().stroke(Color.gray.opacity(0.3), lineWidth: 1))
    }
}
