import SwiftUI
import HanziKit
import AVFAudio
import CryptoKit

@main
struct HanziApp: App {
    var body: some Scene {
        WindowGroup { Opening() }
    }
}

enum Destination: Hashable {
    case read(String, String?, Bool)
    case place(String)
    case family(String)
    case sayings(String)
    case settings
    case camera
    case listen(String)
}

enum SectionTab: String, CaseIterable {
    case explore = "Explore"
    case places = "Places"
    case atlas = "Atlas"
    case notebook = "Notebook"

    var symbol: String {
        switch self {
        case .explore: "book.pages"
        case .places: "map"
        case .atlas: "square.grid.3x3"
        case .notebook: "bookmark"
        }
    }
}

private struct Opening: View {
    @State private var model: ReaderModel?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let model {
                Home().environment(model)
                    #if DEBUG && targetEnvironment(simulator)
                    .task { await Walk.run(model) }
                    #endif
            } else {
                ZStack {
                    Color.paper.ignoresSafeArea()
                    if failed {
                        ContentUnavailableView {
                            Label("Couldn’t open the library", systemImage: "book.closed")
                        } description: {
                            Text("Your notebook is unchanged.")
                        } actions: {
                            Button("Try again") { failed = false; attempt += 1 }
                        }
                    } else {
                        VStack(spacing: 16) {
                            Seal(size: 62)
                            ProgressView().tint(.vermilion).accessibilityLabel("Opening the library")
                        }
                    }
                }
                .task(id: attempt) {
                    do {
                        let directory = try FileManager.default.url(
                            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                        let root = directory.appendingPathComponent(ReaderModel.rehearsal ? "Rehearsal" : "Reading")
                        #if DEBUG
                        if ReaderModel.rehearsal, ProcessInfo.processInfo.arguments.contains("-clear-example") {
                            try? FileManager.default.removeItem(at: root)
                        }
                        #endif
                        let resources = Bundle.main.bundleURL.appendingPathComponent("Library")
                        let shelf = Shelf(bundled: resources, cache: root.appendingPathComponent("Editions"))
                        let library = try await shelf.open()
                        model = ReaderModel(library: library, shelf: shelf, root: root)
                    } catch { failed = true }
                }
            }
        }
        .tint(.vermilion)
        .foregroundStyle(Color.ink)
    }
}

@Observable @MainActor final class ReaderModel {
    static var rehearsal: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-hanzi-walk")
        #else
        false
        #endif
    }

    var library: Library
    let shelf: Shelf
    let root: URL
    var notebook: Notebook
    var route = [Destination]()
    var tab = SectionTab.explore
    var homeText = "饭"
    var homeContext: String? = "蛋炒饭"
    var searchVisible = false
    var mapCenter = "米饭"
    var issue: String?
    var profile: String?
    var progressIntact = true
    private var dirty = false
    @ObservationIgnored private let voice = AVSpeechSynthesizer()
    @ObservationIgnored private let defaults = UserDefaults.standard

    private static func path(for profile: String?, in root: URL) -> URL {
        let id = profile.map { SHA256.hash(data: Data($0.utf8)).map { String(format: "%02x", $0) }.joined() }
        return root.appendingPathComponent(id ?? "guest")
    }
    var directory: URL { Self.path(for: profile, in: root) }
    var guest: URL { Self.path(for: nil, in: root) }

    init(library: Library, shelf: Shelf, root: URL) {
        self.library = library
        self.shelf = shelf
        self.root = root
        let profile = Self.rehearsal ? nil : UserDefaults.standard.string(forKey: "profile")
        self.profile = profile
        do {
            self.notebook = try Notebook(directory: Self.path(for: profile, in: root))
        } catch {
            self.notebook = Notebook()
            self.progressIntact = false
            self.issue = "This notebook could not be opened. You can still read. The original file will stay untouched."
        }
        if let last = notebook.recent(limit: 1, in: library).first {
            homeText = last
            homeContext = library.uses[last]?.first
        }
    }

    func record(_ mark: Mark) {
        do {
            try notebook.apply(mark)
            guard progressIntact else { return }
            if dirty {
                try notebook.write(to: directory)
                dirty = false
            } else {
                try Notebook.append(mark, to: directory)
            }
        } catch {
            dirty = true
            issue = "Couldn’t save this change. Keep the app open and export a copy from Notebook."
        }
    }

    func save(_ text: String) { record(Mark(text, notebook.saved.contains(text) ? "remove" : "save")) }

    func open(_ text: String, within context: String? = nil, practice: Bool = false) {
        guard library.items[text] != nil else { return }
        route.append(.read(text, context, practice))
    }

    func changeProfile(_ id: String?, bringNotes: Bool = false) throws {
        let target = Self.path(for: id, in: root)
        if dirty && progressIntact { try notebook.write(to: directory) }
        var next = try Notebook(directory: target)
        if bringNotes {
            next = try next.merging(notebook.backup())
            try next.write(to: target)
        }
        defaults.set(id, forKey: "profile")
        profile = id
        notebook = next
        progressIntact = true
        dirty = false
        homeText = next.recent(limit: 1, in: library).first ?? "饭"
        homeContext = library.uses[homeText]?.first
        mapCenter = "米饭"
    }

    func restore(_ bytes: Data) throws {
        guard progressIntact else { throw NotebookError.unreadable }
        let next = try notebook.merging(bytes)
        try next.write(to: directory)
        notebook = next
        dirty = false
    }

    func showAtlas(_ term: String) {
        guard library.neighborhoods[term] != nil else { return }
        mapCenter = term
        route.removeAll()
        tab = .atlas
    }

    func stopSpeaking() { voice.stopSpeaking(at: .immediate) }

    func say(_ text: String, slowly: Bool = false) {
        guard !Self.rehearsal else { return }
        guard let speaker = AVSpeechSynthesisVoice(language: "zh-CN") else {
            issue = "Mandarin audio needs a Chinese voice. Download one in iPhone Settings under Accessibility and Read & Speak."
            return
        }
        voice.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = speaker
        utterance.rate = slowly ? 0.31 : 0.45
        voice.speak(utterance)
    }
}

struct Home: View {
    @Environment(ReaderModel.self) private var model

    var body: some View {
        @Bindable var bindings = model
        NavigationStack(path: $bindings.route) {
            Group {
                switch model.tab {
                case .explore:
                    ReaderScreen(text: model.homeText, context: model.homeContext, home: true)
                        .id(model.homeText)
                case .places: PlacesScreen()
                case .atlas: AtlasScreen()
                case .notebook: NotebookScreen()
                }
            }
            .navigationDestination(for: Destination.self) { item in
                switch item {
                case .read(let key, let context, let practice):
                    ReaderScreen(text: key, context: context, practice: practice)
                case .place(let key):
                    if let place = model.library.places.first(where: { $0.id == key }) { PlaceScreen(place: place) }
                case .family(let key): FamilyScreen(key: key)
                case .sayings(let key): SayingScreen(key: key)
                case .settings: SettingsScreen()
                case .camera: SignScreen()
                case .listen(let key):
                    if let place = model.library.places.first(where: { $0.id == key }) { ListenScreen(place: place) }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) { NavigationStrip() }
        }
        .sheet(isPresented: $bindings.searchVisible) { Lookup() }
        .alert("Hanzi", isPresented: Binding(get: { model.issue != nil }, set: { if !$0 { model.issue = nil } })) {
            Button("OK") { model.issue = nil }
        } message: { Text(model.issue ?? "") }
    }
}

struct NavigationStrip: View {
    @Environment(ReaderModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            ForEach(SectionTab.allCases, id: \.self) { tab in
                let selected = model.tab == tab
                Button {
                    model.tab = tab
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: tab.symbol)
                            .symbolVariant(selected ? .fill : .none)
                            .font(.system(size: 20, weight: selected ? .semibold : .regular))
                        Text(tab.rawValue).font(.caption2.weight(selected ? .bold : .medium))
                    }
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(selected ? Color.vermilion : Color.secondaryInk)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(tab.rawValue)
                .accessibilityIdentifier("tab." + tab.rawValue)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .buttonStyle(.plain)
        .background(Color.paper)
        .overlay(alignment: .top) { Rule() }
    }
}
