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
    case read(String, String?, Bool, at: Int? = nil)
    case place(String)
    case family(String)
    case sayings(String)
    case settings
    case camera
    case listen(String)
    case stamps
    case stamp(String)
    case spot(String)
    case study(StudyKind)
    case readings
    case passage(Int)
    case source(BookmarkSource, String)
    case readingRecord
    case comparison
    case training(Int)
    case clippings
    case excerpt(UUID)
}

enum SectionTab: String, CaseIterable {
    case cards = "Cards"
    case explore = "Explore"
    case places = "Places"
    case notebook = "Notebook"

    var symbol: String {
        switch self {
        case .cards: "rectangle.on.rectangle.angled"
        case .explore: "book.pages"
        case .places: "map"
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
    var local = LocalReading()
    private(set) var localIntact = true
    var route = [Destination]()
    var tab = ReaderModel.rehearsal ? SectionTab.explore : .cards
    var homeText = "饭"
    var homeContext: String? = "蛋炒饭"
    var homePosition: Int? {
        let saved = library.cardContext(Flashcard(homeText, .read), in: notebook)
        return saved?.word == homeContext ? saved?.index : nil
    }
    var searchVisible = false
    var issue: String?
    var profile: String?
    var progressIntact = true
    let sync = NotebookSync()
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
            self.issue = "This notebook could not be opened. You can still read. Restore a backup from Notebook settings to resume saving."
        }
        loadReading()
        if notebook.recoveredTail { issue = "Recovered your notebook after an interrupted save. The last change may be missing." }
        if let last = notebook.recent(limit: 1, in: library).first {
            homeText = last
            homeContext = library.cardContext(Flashcard(last, .read), in: notebook)?.word
                ?? library.example(for: last)?.text
        }
    }

    private func loadReading() {
        do {
            local = try LocalReading(directory: directory)
            localIntact = true
        } catch {
            local = LocalReading()
            localIntact = false
            issue = "Couldn’t open the readings on this device. Your files are unchanged. You can keep reading without saving."
        }
    }

    @discardableResult func updateLocal(_ edit: (inout LocalReading) -> Void) -> Bool {
        guard localIntact else {
            issue = "The reading file is unavailable. Try again after unlocking this device."
            return false
        }
        var next = local
        edit(&next)
        do {
            try next.write(to: directory)
            local = next
            return true
        } catch {
            issue = "Couldn’t save on this device. Check the available space and try again."
            return false
        }
    }

    @discardableResult func record(_ mark: Mark) -> Bool {
        var mark = mark
        // Another device's clock can run ahead. Keep the rating just after
        // its last one instead of refusing it.
        if let skill = Skill(action: mark.action), let last = notebook.lastReview(of: mark.text, skill: skill),
           last >= mark.date {
            mark = Mark(mark.text, mark.action, value: mark.value, at: last.addingTimeInterval(1), id: mark.id)
        }
        guard progressIntact else {
            if mark.action != "reveal" { issue = "Restore a backup from Notebook settings to resume saving." }
            return false
        }
        var next = notebook
        do { try next.apply(mark) }
        catch {
            issue = "Couldn’t record this change. Check the date and time on this iPhone."
            return false
        }
        do {
            if dirty { try next.write(to: directory) }
            else { try Notebook.append(mark, to: directory) }
            dirty = false
            notebook = next
            sync.soon(self)
            return true
        } catch {
            // A partial line may be present. Replace it with the last known
            // good state plus the next successful action before appending again.
            dirty = true
            issue = "Couldn’t save this change. Check available space and try again."
            return false
        }
    }

    /// Replace the notebook with a merge that already contains every local mark.
    func adopt(_ merged: Notebook) throws {
        guard progressIntact else { return }
        try merged.write(to: directory)
        notebook = merged
        dirty = false
    }

    func save(_ text: String) { record(Mark(text, notebook.saved.contains(text) ? "remove" : "save")) }

    func open(_ text: String, within context: String? = nil, at position: Int? = nil, practice: Bool = false) {
        guard library.items[text] != nil else { return }
        let saved = context == nil ? library.cardContext(Flashcard(text, .read), in: notebook) : nil
        route.append(.read(text, context ?? saved?.word, practice, at: position ?? saved?.index))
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
        loadReading()
        if next.recoveredTail { issue = "Recovered your notebook after an interrupted save. The last change may be missing." }
        progressIntact = true
        dirty = false
        homeText = next.recent(limit: 1, in: library).first ?? "饭"
        homeContext = library.cardContext(Flashcard(homeText, .read), in: notebook)?.word
            ?? library.example(for: homeText)?.text
        Task { await sync.sync(self) }
    }

    func restore(_ bytes: Data) throws {
        let next = try notebook.merging(bytes)
        guard progressIntact || !next.marks.isEmpty else { throw NotebookError.invalidBackup }
        try next.write(to: directory, preservingOriginal: !progressIntact)
        notebook = next
        progressIntact = true
        dirty = false
        sync.soon(self)
    }

    func stopSpeaking() {
        #if DEBUG && targetEnvironment(simulator)
        if Walk.running { Walk.playback = nil }
        #endif
        voice.stopSpeaking(at: .immediate)
    }

    func say(_ text: String, slowly: Bool = false) {
        #if DEBUG && targetEnvironment(simulator)
        if Walk.running { Walk.playback = (text, slowly) }
        #endif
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
    @Environment(\.scenePhase) private var phase

    private func canRead(_ scene: Passage) -> Bool {
        !scene.heldOut || (model.local.progress.due(scene) ?? .distantFuture) <= .now
    }

    var body: some View {
        @Bindable var bindings = model
        NavigationStack(path: $bindings.route) {
            Group {
                switch model.tab {
                case .explore:
                    ReaderScreen(text: model.homeText, context: model.homeContext, position: model.homePosition, home: true)
                        .id(model.homeText)
                case .places: PlacesScreen()
                case .cards: CardsScreen()
                case .notebook: NotebookScreen()
                }
            }
            .navigationDestination(for: Destination.self) { item in
                switch item {
                case .read(let key, let context, let practice, let position):
                    ReaderScreen(text: key, context: context, position: position, practice: practice)
                case .place(let key):
                    if let place = model.library.places.first(where: { $0.id == key }) { PlaceScreen(place: place) }
                case .family(let key): FamilyScreen(key: key)
                case .sayings(let key): SayingScreen(key: key)
                case .settings: SettingsScreen()
                case .camera: SignScreen()
                case .stamps: StampAlbum()
                case .stamp(let key):
                    if let stamp = model.library.stamp(for: key) { StampPage(stamp: stamp) }
                case .spot(let key):
                    if let stamp = model.library.stamp(for: key) { SpotScreen(stamp: stamp) }
                case .study(let kind): StudyScreen(kind: kind)
                case .readings: ReadingsScreen()
                case .passage(let id):
                    if let scene = ReadingRoom.passage(id), canRead(scene) {
                        PassageScreen(scene: scene).id(id)
                    }
                case .source(let source, let key):
                    if let scene = ReadingRoom.passage(source.passage), !scene.heldOut, source.contains(key, in: scene) {
                        PassageScreen(scene: scene, source: source, savedKey: key).id(source)
                    } else {
                        ReaderScreen(text: key, context: nil)
                    }
                case .readingRecord: ReadingRecordScreen()
                case .comparison: ComparisonScreen()
                case .training(let family): ComparisonPractice(family: family).id(family)
                case .clippings: ClippingsScreen()
                case .excerpt(let id):
                    if let clip = model.local.clippings.first(where: { $0.id == id }) {
                        ExcerptScreen(clip: clip).id(id)
                    }
                case .listen(let key):
                    if let place = model.library.places.first(where: { $0.id == key }) { ListenScreen(place: place) }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) { NavigationStrip() }
        }
        .sheet(isPresented: $bindings.searchVisible) { Lookup() }
        .task(id: phase) {
            if phase != .active { model.stopSpeaking() }
            // Pick up another device's notes on launch, on return, and
            // every few minutes while open.
            guard phase == .active else { return }
            while !Task.isCancelled {
                await model.sync.sync(model)
                try? await Task.sleep(for: .seconds(model.sync.waitingForTransfer ? 20 : 180))
            }
        }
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
                            .lineLimit(1).minimumScaleFactor(0.45).padding(.horizontal, 2)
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
