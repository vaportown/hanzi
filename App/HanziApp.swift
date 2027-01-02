import SwiftUI
import CryptoKit
import HanziKit
import AVFAudio

@main
struct HanziApp: App {
    @UIApplicationDelegateAdaptor(NotificationDelegate.self) private var delegate
    var body: some Scene {
        WindowGroup { Opening().onOpenURL { EntryPoints.shared.receive($0) } }
    }
}

enum Destination: Hashable {
    case read(String, String?, Bool, at: Int? = nil)
    case place(String)
    case family(String)
    case sayings(String)
    case settings
    case language
    case taiwan
    case phrasebooks
    case phraseSection(String, StudyPreferences.Speech, start: String?)
    case replyPractice([PhrasePrompt])
    case personal
    case help, clinicHelp
    case topic(Topic)
    case vocabulary(Topic)
    case conversation(Int, Bool)
    case immersion(Int, Int, Bool)
    case wordBank(String)
    case stories
    case nextConversation
    case notificationOptions
    case question(UUID)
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

extension Destination {
    var isStudy: Bool {
        if case .study = self { return true }
        return false
    }

    var isTimedSession: Bool {
        if case .immersion = self { return true }
        return false
    }

    private var isLookup: Bool {
        switch self {
        case .read, .place, .family, .sayings, .stamp, .spot, .stamps, .listen: true
        default: false
        }
    }

    /// Keep the entry point and the two most recent lookups. An exact
    /// revisit goes back to that view, including its occurrence in a word.
    static func trail(_ path: [Destination]) -> [Destination] {
        guard let last = path.last else { return path }
        // Search can reopen the sign reader, even from the reader itself.
        // Return to that sign or its saved list with the original view state.
        if (last == .camera || last == .clippings), let index = path.dropLast().firstIndex(of: last) {
            return Array(path.prefix(index + 1))
        }
        guard last.isLookup else { return path }
        let start = path.lastIndex { !$0.isLookup }.map { $0 + 1 } ?? 0
        if let index = path[start...].dropLast().firstIndex(of: last) {
            return Array(path.prefix(index + 1))
        }
        guard path.count - start > 3 else { return path }
        return Array(path.prefix(start + 1)) + path.suffix(2)
    }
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
    let course: CourseState
    let root: URL
    var notebook: Notebook
    var preferences = StudyPreferences() {
        didSet {
            if !Self.rehearsal, let data = try? JSONEncoder().encode(preferences) {
                defaults.set(data, forKey: "language.v1")
            }
        }
    }
    var formPractice = FormPractice()
    var formsIntact = true
    var local = LocalReading()
    private(set) var localIntact = true
    private var paths = [SectionTab: [Destination]]()
    var route: [Destination] {
        get { paths[tab] ?? [] }
        set { paths[tab] = Destination.trail(newValue) }
    }
    var confirmLeavingInk = false
    var writingInProgress = false

    func path(for section: SectionTab) -> Binding<[Destination]> {
        Binding(get: { self.paths[section] ?? [] }, set: { next in
            // A tab leaving the screen must not pop the destination in a
            // different tab or rewrite its own saved path.
            if self.tab == section && self.route != next { self.route = next }
        })
    }

    func select(_ section: SectionTab) {
        stopSpeaking()
        searchVisible = false
        if section == tab {
            if writingInProgress && route.contains(where: \.isStudy) {
                confirmLeavingInk = true
            } else {
                route = []
            }
        } else {
            if protectedStudy {
                route = []
                course.close()
            } else if let timed = route.firstIndex(where: \.isTimedSession) {
                // One saved session can be resumed from any section. Keep
                // the screen beneath it, never a second live timer.
                route = Array(route.prefix(timed))
            }
            tab = section
        }
    }

    var studyReturn: Int? {
        guard let index = route.lastIndex(where: \.isStudy), index + 1 < route.count else { return nil }
        return index
    }

    func resumeCard() {
        guard let index = studyReturn, !protectedStudy else { return }
        stopSpeaking()
        route = Array(route.prefix(index + 1))
    }

    var tab = ReaderModel.rehearsal ? SectionTab.explore : .cards
    private(set) var homeText = "饭"
    private(set) var homeExample: WordOccurrence?

    func showHome(_ key: String, within term: String? = nil) {
        homeText = key
        homeExample = library.readingExample(for: key, in: notebook, within: term)
    }
    var searchVisible = false
    var issue: String?
    var progressIntact = true
    let sync = NotebookSync()
    let ambient = AmbientController()
    private var dirty = false
    @ObservationIgnored private let voice = AVSpeechSynthesizer()
    @ObservationIgnored private let defaults = UserDefaults.standard

    var directory: URL { root.appendingPathComponent("guest") }

    /// Builds before 8 could keep separate notebooks signed in with Vapor,
    /// each in a folder named by a hash of the account. Fold every one into
    /// the one notebook, including notebooks of people who signed out, and
    /// keep their files in place. Each folder is folded once.
    private static func foldSignedIn(in root: URL) -> (failed: Bool, recovered: Bool) {
        guard !rehearsal else { return (false, false) }
        let defaults = UserDefaults.standard
        let guest = root.appendingPathComponent("guest")
        var done = Set(defaults.stringArray(forKey: "folded") ?? [])
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        var failed = false, recovered = false
        // The notebook in use on the old build goes first, and its reading record wins.
        let current = defaults.string(forKey: "profile").map {
            SHA256.hash(data: Data($0.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        let order = names.sorted { ($0 == current ? 0 : 1, $0) < ($1 == current ? 0 : 1, $1) }
        for name in order where name.count == 64 && name.allSatisfy(\.isHexDigit) && !done.contains(name) {
            let old = root.appendingPathComponent(name)
            do {
                recovered = try Notebook.fold(old, into: guest) || recovered
                try LocalReading.fold(old, into: guest, preferred: name == current)
                done.insert(name)
            } catch { failed = true }
        }
        defaults.set(done.sorted(), forKey: "folded")
        if !failed { defaults.removeObject(forKey: "profile") }
        return (failed, recovered)
    }

    init(library: Library, shelf: Shelf, root: URL) {
        self.library = library
        self.shelf = shelf
        self.root = root
        self.course = CourseState(root: root)
        let fold = Self.foldSignedIn(in: root)
        do {
            self.notebook = try Notebook(directory: root.appendingPathComponent("guest"))
        } catch {
            self.notebook = Notebook()
            self.progressIntact = false
            self.issue = "This notebook could not be opened. You can still read. Restore a backup from Notebook settings to resume saving."
        }
        if fold.failed && issue == nil && !defaults.bool(forKey: "folded.warned") {
            defaults.set(true, forKey: "folded.warned")
            issue = "Some notes from an earlier sign-in couldn’t be added yet. They’re safe on this iPhone, and Hanzi will keep trying."
        }
        if !Self.rehearsal, let data = defaults.data(forKey: "language.v1"),
           let preferences = try? JSONDecoder().decode(StudyPreferences.self, from: data) {
            self.preferences = preferences
        }
        do {
            formPractice = try DeviceFiles.read(FormPractice.self, in: studyFolder, file: "forms.json") ?? FormPractice()
        } catch { formsIntact = false }
        loadReading()
        if (notebook.recoveredTail || fold.recovered) && progressIntact { issue = "Recovered your notebook after an interrupted save. The last change may be missing." }
        if let last = notebook.recent(limit: 1, in: library).first {
            showHome(last)
        } else { showHome("饭", within: "蛋炒饭") }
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
        guard !protectedStudy else { return false }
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
        guard !protectedStudy else { return false }
        let mark = notebook.forRecording(mark)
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
        guard !protectedStudy, library.items[text] != nil else { return }
        let saved = context == nil ? library.cardContext(Flashcard(text, .read), in: notebook) : nil
        route.append(.read(text, context ?? saved?.word, practice, at: position ?? saved?.index))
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

    func say(_ text: String, slowly: Bool = false, voice region: StudyPreferences.Speech? = nil,
             source: Bool = false, secondSpeaker: Bool = false) {
        let accent = region ?? preferences.speech
        let spoken = source || accent == .mainland || !library.supportsForms ? text :
            (Scripts.sentence(text) ?? Scripts.traditional(text))
        #if DEBUG && targetEnvironment(simulator)
        if Walk.running { Walk.playback = (spoken, slowly, accent) }
        #endif
        guard !Self.rehearsal else { return }
        guard let speaker = installedVoice(accent, secondSpeaker: secondSpeaker) else { return }
        voice.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: spoken)
        utterance.voice = speaker
        utterance.rate = slowly ? 0.31 : 0.45
        voice.speak(utterance)
    }

    private func installedVoice(_ accent: StudyPreferences.Speech, secondSpeaker: Bool) -> AVSpeechSynthesisVoice? {
        let preferred = AVSpeechSynthesisVoice(language: accent.rawValue)
        let alternative = secondSpeaker ? AVSpeechSynthesisVoice.speechVoices().first {
            $0.language == accent.rawValue && $0.identifier != preferred?.identifier && !$0.voiceTraits.contains(.isPersonalVoice)
        } : nil
        guard let speaker = alternative ?? preferred, speaker.language == accent.rawValue else {
            issue = "Mandarin audio needs a Chinese voice. Download one in iPhone Settings under Accessibility and Read & Speak."
            return nil
        }
        return speaker
    }

    /// Foreground, user-initiated echo practice. No microphone or recording.
    func rehearse(_ scene: Conversation, slowly: Bool, change: Bool) {
        stopSpeaking()
        guard !Self.rehearsal, let a = installedVoice(.taiwan, secondSpeaker: false),
              let b = installedVoice(.taiwan, secondSpeaker: true) else { return }
        let lines = [scene.opening, scene.reply, scene.response] + (change ? [scene.change] : [])
        for (i, line) in lines.enumerated() {
            let utterance = AVSpeechUtterance(string: line.traditional)
            utterance.voice = i.isMultiple(of: 2) ? a : b
            utterance.rate = slowly ? 0.31 : 0.45
            utterance.preUtteranceDelay = i == 2 ? 7 : i == 0 ? 0 : 0.75
            voice.speak(utterance)
        }
    }
}

struct Home: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.scenePhase) private var phase

    private func canRead(_ scene: Passage) -> Bool {
        !scene.heldOut || (model.local.progress.due(scene) ?? .distantFuture) <= .now
    }

    private func sectionStack(_ section: SectionTab) -> some View {
        NavigationStack(path: model.path(for: section)) {
            Group {
                switch section {
                case .explore:
                    ReaderScreen(text: model.homeText, context: model.homeExample?.text, position: model.homeExample?.index, home: true)
                        .id(model.homeText + (model.homeExample?.text ?? "") + String(model.homeExample?.index ?? -1))
                case .places: PlacesScreen()
                case .cards: CardsScreen()
                case .notebook: NotebookScreen()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.paper.ignoresSafeArea())
            .navigationDestination(for: Destination.self) { item in
                switch item {
                case .read(let key, let context, let practice, let position):
                    ReaderScreen(text: key, context: context, position: position, practice: practice)
                case .place(let key):
                    if let place = model.library.places.first(where: { $0.id == key }) { PlaceScreen(place: place) }
                case .family(let key): FamilyScreen(key: key)
                case .sayings(let key): SayingScreen(key: key)
                case .settings: SettingsScreen()
                case .language: LanguageSettings()
                case .taiwan: TaiwanCourse()
                case .phrasebooks: Phrasebooks()
                case .phraseSection(let id, let speech, let start):
                    if let section = PhraseSection.all.first(where: { $0.id == id }) {
                        PhraseLesson(section: section, speech: speech, start: start)
                    }
                case .replyPractice(let items):
                    ReplyPractice(items: items)
                case .personal: PrivateCourse()
                case .help: HelpPhrases()
                case .clinicHelp: HelpPhrases(section: 3)
                case .topic(let topic):
                    if !topic.isPrivate || model.course.opened { TopicScreen(topic: topic) }
                case .vocabulary(let topic):
                    if !topic.isPrivate || model.course.opened { WordBank(topic: topic) }
                case .wordBank(let filter): WordBank(search: filter)
                case .conversation(let id, let personal):
                    if (!personal || model.course.opened), let scene = Taiwan.scene(id, privateStudy: personal) {
                        ConversationLesson(scene: scene).id(id)
                    }
                case .nextConversation: NextConversation()
                case .immersion(let minutes, let id, let personal):
                    if !personal || model.course.opened {
                        ImmersionScreen(minutes: minutes, sceneID: id, personal: personal)
                    }
                case .stories: Stories()
                case .notificationOptions: QuestionSettings()
                case .question(let id): OpenQuestion(id: id)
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
                            .id(model.local.progress.recordingID(for: scene))
                    }
                case .source(let source, let key):
                    if let scene = ReadingRoom.passage(source.passage), !scene.heldOut, source.contains(key, in: scene) {
                        PassageScreen(scene: scene, source: source, savedKey: key).id(source)
                            .id(model.local.progress.recordingID(for: scene))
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
        }
        .toolbar(.hidden, for: .tabBar)
        #if DEBUG && targetEnvironment(simulator)
        .environment(\.walkSection, section)
        #endif
    }

    var body: some View {
        @Bindable var bindings = model
        VStack(spacing: 0) {
            TabView(selection: Binding(get: { model.tab }, set: { section in
                if model.tab != section { model.select(section) }
            })) {
                ForEach(SectionTab.allCases, id: \.self) { section in
                    sectionStack(section).tag(section)
                }
            }
            .clipped()
            if model.protectedStudy {
                Button {
                    model.select(model.tab)
                } label: {
                    Label("Close and return to \(model.tab.rawValue)", systemImage: "xmark.circle")
                        .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 46)
                }
                .accessibilityIdentifier("nav.closePrivate")
                .walk("nav.closePrivate") { model.select(model.tab) }
                .foregroundStyle(Color.jade)
            } else {
                if model.studyReturn != nil {
                    Button(action: model.resumeCard) {
                        Label("Back to card", systemImage: "rectangle.on.rectangle.angled")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.jade)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.jade.opacity(0.08))
                    }
                    .accessibilityIdentifier("nav.card")
                    .walk("nav.card", model.resumeCard)
                }
                NavigationStrip()
                    .fixedSize(horizontal: false, vertical: true)
                    #if DEBUG && targetEnvironment(simulator)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bounds in
                        if Walk.running { Walk.navigationStrip = bounds }
                    }
                    #endif
            }
        }
        .background(Color.paper.ignoresSafeArea())
        .alert("Leave this drawing?", isPresented: $bindings.confirmLeavingInk) {
            Button("Keep writing", role: .cancel) {}
            Button("Discard drawing", role: .destructive) { model.route = [] }
        } message: {
            Text("Your drawing will be discarded. This card stays ungraded.")
        }
        .onChange(of: model.route.contains(where: \.isStudy)) { _, active in
            if !active && model.tab == .cards { model.writingInProgress = false }
        }
        .accessibilityHidden(phase != .active && model.protectedStudy)
        .overlay {
            if phase != .active && model.protectedStudy {
                Color.paper.ignoresSafeArea().overlay { Seal(size: 62) }
            }
        }
        .onChange(of: model.route.contains(.personal)) { wasOpen, present in
            if wasOpen && !present { model.stopSpeaking(); model.course.close() }
        }
        .onChange(of: model.course.notice, initial: true) { _, notice in
            if let notice, model.issue == nil { model.issue = notice; model.course.notice = nil }
        }
        .sheet(isPresented: $bindings.searchVisible) { Lookup() }
        .onChange(of: EntryPoints.shared.destination, initial: true) { _, destination in
            if let destination {
                model.stopSpeaking()
                model.searchVisible = false
                // A link can arrive from a notification, a widget, or a
                // shortcut. Replace previous lookups, keeping the card and
                // its transient ink alive. Leave sensitive screens entirely.
                if !model.protectedStudy, let index = model.route.lastIndex(where: \.isStudy) {
                    model.route = Array(model.route.prefix(index + 1)) + [destination]
                } else {
                    model.route = [destination]
                }
                EntryPoints.shared.destination = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: RunLoop.main)) { note in
            if (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue {
                model.stopSpeaking()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: RunLoop.main)) { note in
            if (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                model.stopSpeaking()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            Task { await model.ambient.reconcile(model) }
        }
        .onChange(of: model.notebook.marks.count) {
            if model.ambient.options.enabled || model.ambient.widget {
                Task { await model.ambient.reconcile(model) }
            }
        }
        .onChange(of: model.library.edition) { Task { await model.ambient.reconcile(model) } }
        .onChange(of: model.course.everyday.vocabularyRevision) { Task { await model.ambient.reconcile(model) } }
        .onChange(of: model.local.progress.pilot != nil) { Task { await model.ambient.reconcile(model) } }
        .task(id: phase) {
            if phase != .active { model.stopSpeaking() }
            // Pick up another device's notes on launch, on return, and
            // every few minutes while open.
            guard phase == .active else { return }
            await model.ambient.reconcile(model)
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
                    model.select(tab)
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
                .walk("nav." + tab.rawValue) { model.select(tab) }
                .accessibilityHint(selected && !model.route.isEmpty ? "Return to the start of \(tab.rawValue)" : "")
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
