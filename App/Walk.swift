#if DEBUG && targetEnvironment(simulator)
import SwiftUI
import HanziKit

private struct WalkSection: EnvironmentKey {
    static let defaultValue: SectionTab? = nil
}

extension EnvironmentValues {
    var walkSection: SectionTab? {
        get { self[WalkSection.self] }
        set { self[WalkSection.self] = newValue }
    }
}

/// A bounded, opt-in rendering walk for a private, headless simulator. The
/// simulator starts with a fresh Rehearsal notebook. No production data or
/// network is needed. XCTest also exercises the controls on dedicated CI.
@MainActor
enum Walk {
    private enum Failure: Error { case noWindow, missingImage, wrongState(String) }
    private static let event = Notification.Name("HanziWalk")
    static let running = ReaderModel.rehearsal && ProcessInfo.processInfo.arguments.contains("-render-walk")
    static var displayedAnswer: StudyPrompt?
    static var silentLine: Int?
    static var silentText = CGRect.zero
    static var silentViewport = CGRect.zero
    static var cardViewport = CGRect.zero
    static var repairButton = CGRect.zero
    static var repairGrid = CGRect.zero
    static var ratingChoices = CGRect.zero
    static var navigationStrip = CGRect.zero
    static var cardClues: [Clue: CGRect] = [:]
    static var readerClues: [Clue]?
    static let listening = running || (ReaderModel.rehearsal && ProcessInfo.processInfo.arguments.contains("-show-card"))

    static func receive(_ key: String, action: @escaping () -> Void) -> some ViewModifier {
        Action(key: key, action: action)
    }

    private struct Action: ViewModifier {
        @Environment(ReaderModel.self) private var model
        @Environment(\.walkSection) private var section
        let key: String
        let action: () -> Void
        func body(content: Content) -> some View {
            content.onReceive(NotificationCenter.default.publisher(for: event)) { note in
                if listening, note.object as? String == key, section == nil || section == model.tab { action() }
            }
        }
    }

    private static func settle(_ duration: Int = 520) async throws {
        await Task.yield()
        try await Task.sleep(for: .milliseconds(duration))
    }

    private static func capture(_ name: String, in output: URL, changedFrom prior: String? = nil,
                                clue: Clue? = nil, retries: Int = 3) async throws {
        try await settle()
        if let clue {
            let frame = cardClues[clue] ?? .zero
            if frame.isEmpty || !cardViewport.insetBy(dx: -1, dy: -1).contains(frame) {
                guard retries > 0 else { throw Failure.wrongState("New hint outside the card viewport in " + name) }
                return try await capture(name, in: output, changedFrom: prior, clue: clue, retries: retries - 1)
            }
        }
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { throw Failure.noWindow }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        let image = renderer.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        // A tappable overlay can exist over a missing image. Check for the
        // printed page's own colored area in the final composited screen.
        let swatches: [String: Int] = [
            "40-gallery": 0x174e45, "41-message": 0x174e45, "42-bubbles": 0x174e45,
            "43-lunch": 0xbb3423, "44-shops": 0x195545, "45-subway": 0x006499,
            "46-air": 0x101e32, "47-rail": 0x111e2b
        ]
        if let swatch = swatches[name] {
            guard let cg = image.cgImage, containsInk(cg, swatch, minimum: name == "40-gallery" ? 5 : 12)
            else { throw Failure.wrongState("Art missing in " + name) }
        }
        guard let bytes = image.pngData() else { throw Failure.missingImage }
        if let prior, try bytes == Data(contentsOf: output.appendingPathComponent(prior + ".png")) {
            guard retries > 0 else { throw Failure.wrongState("View did not change for " + name) }
            return try await capture(name, in: output, changedFrom: prior, clue: clue, retries: retries - 1)
        }
        try bytes.write(to: output.appendingPathComponent(name + ".png"), options: .atomic)
    }

    private static func containsInk(_ image: CGImage, _ rgb: Int, minimum: Int) -> Bool {
        let width = 60, height = 120
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        return bytes.withUnsafeMutableBytes { buffer in
            guard let canvas = CGContext(data: buffer.baseAddress, width: width, height: height,
                                         bitsPerComponent: 8, bytesPerRow: width * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            canvas.interpolationQuality = .none
            canvas.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            var count = 0
            for index in stride(from: 0, to: buffer.count, by: 4) {
                if abs(Int(buffer[index]) - (rgb >> 16)) <= 4,
                   abs(Int(buffer[index + 1]) - ((rgb >> 8) & 255)) <= 4,
                   abs(Int(buffer[index + 2]) - (rgb & 255)) <= 4 {
                    count += 1
                }
            }
            return count >= minimum
        }
    }

    private static func perform(_ key: String) {
        NotificationCenter.default.post(name: event, object: key)
    }

    static var scan: SignReader.Scan?
    /// The study queue and the last handwriting check, for the walk's assertions.
    static var study = [Flashcard]()
    static var written: Handwriting?
    static var ink = WritingRound()
    static var strokes = 0
    static var playback: (text: String, slowly: Bool, region: StudyPreferences.Speech)?

    /// The walk keeps the device muted. Check what the real controls
    /// requested, including a stop that might interrupt the first line.
    private static func heard(_ expected: String, slowly: Bool = false) throws {
        guard playback?.text == expected, playback?.slowly == slowly else {
            throw Failure.wrongState("unexpected playback for " + expected)
        }
    }

    /// The default walk supplies boxes for the two printed lines. With
    /// Chinese Vision installed the app has to find them independently.
    private static func menu(_ library: Library) async throws -> SignReader.Scan {
        let rect = CGRect(x: 0, y: 0, width: 780, height: 340)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(bounds: rect, format: format).image { context in
            UIColor(red: 0.08, green: 0.23, blue: 0.19, alpha: 1).setFill()
            context.fill(rect)
            for (index, row) in ["牛肉面 28元", "蛋炒饭 18元"].enumerated() {
                (row as NSString).draw(at: CGPoint(x: 50, y: 34 + index * 126), withAttributes: [
                    .font: UIFont(name: "PingFangSC-Medium", size: 84) ?? .systemFont(ofSize: 84, weight: .medium),
                    .foregroundColor: UIColor.white
                ])
            }
        }
        guard let png = image.pngData(), let pixels = image.cgImage else { throw Failure.missingImage }
        let scan: SignReader.Scan
        if ProcessInfo.processInfo.arguments.contains("-check-photo") {
            scan = try await SignReader.recognize(png, in: library)
        } else {
            scan = SignReader.read([
                ("牛肉面 28元", CGRect(x: 0.061, y: 0.607, width: 0.6, height: 0.259), 0.5),
                ("蛋炒饭 18元", CGRect(x: 0.061, y: 0.236, width: 0.6, height: 0.259), 1)
            ], image: pixels, library: library)
        }
        let matches = library.signMatches(library.segments(in: scan.text))
        guard matches.map(\.key) == ["牛肉面", "蛋炒饭"],
              matches.compactMap(\.price) == ["28元", "18元"], scan.clippings.count == 2 else {
            let keys = matches.map { $0.key + ($0.price ?? "?") }.joined(separator: " / ")
            throw Failure.wrongState("Generated menu \(keys) \(scan.clippings.count) crops")
        }
        let box = CGRect(x: 0.061, y: 0.607, width: 0.6, height: 0.259)
        let uncertain = SignReader.read([
            ("牛肉面 28元", box, 1), ("牛肉面 30元", box, 1),
            ("蛋炒饭 18元", box, 0.2), ("米饭 手写", box, 1),
            ("地铁 高铁", box, 1), ("拿铁", .zero, 1)
        ], image: pixels, library: library)
        guard uncertain.clippings.isEmpty else { throw Failure.wrongState("ambiguous photo cutout") }
        let faint: [SignReader.Line] = [("牛肉面28元", box, 0.3)]
        let repeated: SignReader.Line = ("牛肉面 28元", box, 0.5)
        let confirmed = SignReader.read(faint, image: pixels, library: library) { _ in [repeated] }
        guard confirmed.clippings["牛肉面"] != nil, confirmed.text == "牛肉面28元" else {
            throw Failure.wrongState("corroborated menu line")
        }
        let doubtful: [[SignReader.Line]] = [
            [], faint, [("牛肉面 38元", box, 1)], [("蛋炒饭28元", box, 1)], [repeated, repeated]
        ]
        for lines in doubtful {
            let result = SignReader.read(faint, image: pixels, library: library) { _ in lines }
            guard result.clippings.isEmpty else { throw Failure.wrongState("unverified menu line") }
        }
        let five: [SignReader.Line] = ["牛肉面", "蛋炒饭", "米饭", "地铁", "高铁"].enumerated().map { i, key in
            (key, CGRect(x: 0.1, y: 0.82 - CGFloat(i) * 0.19, width: 0.4, height: 0.15), 0.3)
        }
        var rechecks = 0
        let unconfirmed = SignReader.read(five, image: pixels, library: library) { _ in
            rechecks += 1
            return []
        }
        guard rechecks == 4, unconfirmed.clippings.isEmpty else { throw Failure.wrongState("menu retry limit") }
        for (key, clip) in scan.clippings where ProcessInfo.processInfo.arguments.contains("-check-photo") {
            guard let data = UIImage(cgImage: clip).pngData() else { throw Failure.missingImage }
            let readBack = try await SignReader.recognize(data, in: library)
            guard readBack.text.contains(key) else { throw Failure.wrongState("wrong line of print for " + key) }
        }
        return scan
    }

    private static func verifySamples(_ model: ReaderModel, in output: URL) async throws {
        let check = ProcessInfo.processInfo.arguments.contains("-check-photo")
        guard PrintedSign.all.count == 6 else { throw Failure.wrongState("missing gallery") }
        var report = ""
        for sample in PrintedSign.all {
            guard let image = UIImage(named: sample.id), let pixels = image.cgImage,
                  pixels.width == 1080, pixels.height == 1350, let round = sample.exercise(model),
                  Set(round.lines.map(\.key)).isSubset(of: Set(sample.clips().keys)) else {
                throw Failure.wrongState("missing image or audio choices in " + sample.id)
            }
            if check, let data = image.pngData() {
                let recognized = try await SignReader.recognize(data, in: model.library)
                let matches = model.library.signMatches(model.library.segments(in: recognized.text))
                let expected = Set(round.lines.map(\.key))
                let known = expected.intersection(matches.map(\.key))
                guard known.count >= 2 else { throw Failure.wrongState("Vision recognition in " + sample.id) }
                report += "\(sample.id) recognized \(known.count)/\(expected.count) expressions, \(recognized.clippings.count) isolated lines, \(matches.compactMap(\.price).count) prices.\n"
            }
        }
        if check { try report.write(to: output.appendingPathComponent("prints.txt"), atomically: true, encoding: .utf8) }
    }

    /// `-show-card` opens today's cards in a rehearsal notebook for layout
    /// checks on other screen sizes; `-flip` also shows the answer.
    static func preview(_ model: ReaderModel) async {
        let arguments = ProcessInfo.processInfo.arguments
        guard ReaderModel.rehearsal, !running, arguments.contains("-show-card") else { return }
        model.tab = .cards
        model.route = [.study(.daily)]
        guard arguments.contains("-flip") else { return }
        try? await Task.sleep(for: .seconds(1))
        perform("card.flip")
    }

    private static func readingWalk(_ model: ReaderModel, in output: URL) async throws {
        let before = model.notebook
        guard ReadingRoom.passages.count == 99, UIFont(name: "HanziBook-Regular", size: 32) != nil else {
            throw Failure.wrongState("missing text or book font")
        }
        model.route = []
        model.tab = .cards
        try await settle()
        perform("readings.start")
        try await capture("50-home", in: output)
        guard model.route.last == .passage(101), model.local.progress.current == 101 else {
            throw Failure.wrongState("first line")
        }
        perform("scene.words")
        try await capture("51-words", in: output)
        perform("scene.hear")
        try heard("我还没到。\n先别出站，在站里等我。")
        perform("scene.stop")
        perform("scene.hint")
        try await capture("52-clue", in: output)
        perform("scene.choice.0")
        try await capture("53-miss", in: output)
        guard model.local.progress.completed.isEmpty else { throw Failure.wrongState("miss marked complete") }
        perform("scene.choice.1")
        try await capture("54-retry", in: output)
        guard model.local.progress.completed[101] != nil, model.local.progress.attempts.isEmpty else {
            throw Failure.wrongState("recording should be opt-in")
        }
        perform("scene.next")
        try await capture("55-order", in: output)
        perform("scene.choice.2")
        try await settle()
        perform("scene.next")
        try await capture("56-note", in: output)
        guard model.route.last == .passage(103), model.local.progress.completed[102] != nil else {
            throw Failure.wrongState("receipt transition")
        }
        perform("line.1.last")
        try await settle(730)
        perform("inspect.part.0")
        try await settle()
        perform("hints.next")
        try await capture("57-return", in: output)
        perform("hints.tone")
        try await capture("58-tone", in: output)
        perform("tones.play")
        try await settle()
        guard model.notebook.marks == before.marks else { throw Failure.wrongState("lookups changed a card") }
        perform("scene.save")
        try await settle()
        guard let source = model.notebook.source(for: "还"), source.passage == 103, source.line == 1, source.offset == 3 else {
            throw Failure.wrongState("wrong occurrence saved")
        }
        perform("inspect.close")
        try await settle(720)
        perform("scene.choice.0")
        try await settle()
        guard model.local.progress.completed[103] != nil else { throw Failure.wrongState("note unanswered") }
        model.route = [.study(.saved)]
        try await settle()
        guard let saved = study.first, saved.text == "还",
              let context = model.library.cardContext(saved, in: model.notebook),
              context.word == "我还没还书", context.index == 3, context.reading == "huán",
              let pair = model.library.pair(for: "还", context: context), pair.position(in: pair.primary) == 3 else {
            throw Failure.wrongState("saved source absent or wrong sound")
        }
        try await capture("58a-saved", in: output)
        displayedAnswer = nil
        perform("card.flip")
        for _ in 0..<40 where displayedAnswer?.context != context { try await settle(100) }
        guard displayedAnswer?.card == saved, displayedAnswer?.context == context else {
            throw Failure.wrongState("saved answer did not open at the selected occurrence")
        }
        try await capture("58b-sense", in: output, changedFrom: "58a-saved")
        let prior = model.notebook.marks
        perform("card.explore")
        try await settle()
        let origin = Destination.read("还", "我还没还书", false, at: 3)
        guard model.route == [.study(.saved), origin] else { throw Failure.wrongState("lookup lost the second 还") }
        model.open("还", within: "我还没还书", at: 1)
        guard model.route.count == 3 else { throw Failure.wrongState("different occurrences collapsed") }
        model.open("还", within: "我还没还书", at: 3)
        guard model.route == [.study(.saved), origin] else { throw Failure.wrongState("duplicate lookup") }
        for term in ["书", "看书", "看", "听", "听不懂", "不", "不要", "要", "我要"] {
            if model.library.items[term] != nil { model.open(term) }
            guard model.route.count <= 4, model.route[1] == origin else { throw Failure.wrongState("lookup depth") }
        }
        let trail = model.route
        guard trail.count == 4 else { throw Failure.wrongState("lookup history") }
        try await capture("58b1-lookup", in: output)
        perform("nav.Notebook")
        try await settle()
        guard model.tab == .notebook, model.route.isEmpty else { throw Failure.wrongState("notebook stack") }
        perform("nav.Cards")
        try await settle()
        guard model.tab == .cards, model.route == trail else { throw Failure.wrongState("lost lookup across tabs") }
        displayedAnswer = nil
        perform("nav.card")
        try await capture("58b2-return", in: output)
        guard model.route == [.study(.saved)], displayedAnswer?.context == context, model.notebook.marks == prior else {
            throw Failure.wrongState("return to saved answer")
        }
        perform("card.detour")
        try await settle()
        perform("detour.meaning")
        try await capture("58c-compare", in: output)
        perform("pair.ear")
        try await capture("58d-listen", in: output)
        guard let text = playback?.text, pair.choices.contains(text) else {
            throw Failure.wrongState("by-ear choice did not play")
        }
        perform("pair.close")
        try await settle(750)
        guard study.first == saved, model.notebook.nextReview(of: "还") == before.nextReview(of: "还") else {
            throw Failure.wrongState("a comparison advanced the card")
        }
        perform("readings.source")
        try await capture("59-source", in: output)
        guard model.route.last == .source(source, "还") else { throw Failure.wrongState("source link") }
        model.route = [.readings]
        try await capture("60-shelf", in: output)
        perform("readings.section.2")
        try await settle()
        perform("readings.2001")
        try await capture("61-conversation", in: output)
        perform("story.translate.0")
        try await capture("62-translation", in: output)
        perform("story.done")
        try await settle()
        model.route = [.passage(3002)]
        try await capture("63-contrast", in: output)
        perform("scene.choice.1")
        try await capture("64-family", in: output)
        perform("part.draw")
        try await capture("64a-water", in: output)
        let beforeSketch = model.notebook.marks
        written = nil
        perform("part.sample")
        try await settle()
        guard strokes == 3 else { throw Failure.wrongState("water strokes") }
        perform("card.undo")
        try await settle()
        guard strokes == 2 else { throw Failure.wrongState("undo a stroke") }
        perform("card.clear")
        try await settle()
        guard strokes == 0 else { throw Failure.wrongState("clear the sketch") }
        perform("part.sample")
        try await settle()
        perform("part.check")
        try await capture("64b-compare", in: output, changedFrom: "64a-water")
        guard written?.expected == 3, written?.drawn == 3, written?.missing.isEmpty == true,
              model.notebook.marks == beforeSketch else { throw Failure.wrongState("compare the water strokes") }
        perform("part.close")
        try await settle(750)
        guard model.updateLocal({ $0.progress.keepingAttempts = true }) else { throw Failure.wrongState("local record") }
        model.route = [.passage(201)]
        try await capture("65-change", in: output)
        perform("scene.choice.0")
        try await settle()
        perform("scene.choice.2")
        try await settle()
        let local = try LocalReading(directory: model.directory)
        guard local.progress.completed[2001] != nil, local.progress.completed[3002] != nil,
              local.progress.attempts.count == 1, local.progress.attempts.last?.first == .preview,
              local.progress.attempts.last?.choices == [0, 2] else { throw Failure.wrongState("reading record") }
        model.route = [.readingRecord]
        try await capture("66-record", in: output)
        model.route = [.camera]
        try await settle()
        perform("menu")
        try await settle()
        perform("sign.context")
        try await capture("67-personal", in: output)
        guard model.local.clippings.isEmpty else { throw Failure.wrongState("excerpt kept without asking") }
        perform("sign.keep")
        try await settle()
        guard let clip = try LocalReading(directory: model.directory).clippings.first,
              clip.text == "牛肉面 28元   蛋炒饭 18元" else { throw Failure.wrongState("excerpt") }
        let marks = model.notebook.marks
        perform("sign.excerpts")
        try await capture("67a-excerpts", in: output, changedFrom: "67-personal")
        guard model.route == [.camera, .clippings] else { throw Failure.wrongState("saved list from sign") }
        perform("clips.sign")
        try await capture("67b-sign", in: output, changedFrom: "67a-excerpts")
        guard model.route == [.camera] else { throw Failure.wrongState("sign opened twice") }
        // This control only exists while the input matches the saved text.
        perform("sign.excerpts")
        try await settle()
        guard model.route == [.camera, .clippings], model.local.clippings == [clip],
              model.notebook.marks == marks else { throw Failure.wrongState("lost sign or repeated excerpt") }
        model.route.append(.excerpt(clip.id))
        try await capture("68-excerpt", in: output)
        let start: [Destination] = [.readings, .clippings]
        guard Destination.trail(start + [.camera, .clippings]) == start,
              Destination.trail([.camera, .camera]) == [.camera],
              Destination.trail([.camera, .read("饭", nil, false), .camera]) == [.camera] else {
            throw Failure.wrongState("sign or excerpts added an extra back step")
        }
        var pilot = ReadingPilot(baseline: [:], seed: 5)
        let past = Date.now.addingTimeInterval(-9 * 86_400)
        let family = pilot.order[0]
        pilot.practice(family, seconds: 90, showings: 3, help: 1, stop: .timed, at: past)
        guard let due = pilot.pending(at: .now).first, due.day == 7,
              let answer = due.decision?.answer, let next = pilot.nextTraining,
              model.updateLocal({ $0.remove(clip); $0.progress.pilot = pilot }) else {
            throw Failure.wrongState("comparison setup")
        }
        model.route = [.comparison, .passage(due.id)]
        try await capture("69-unseen", in: output)
        perform("scene.commit")
        try await settle()
        perform("scene.choice.\(answer)")
        try await settle()
        guard model.local.progress.pilot?.checks[due.id]?.first == .independent else {
            throw Failure.wrongState("independent check")
        }
        model.route = [.comparison, .training(next)]
        try await capture("70-practice", in: output)
        perform("training.turn")
        try await settle()
        perform("training.finish")
        try await settle()
        model.route = [.comparison]
        try await capture("71-results", in: output)
        let restored = try LocalReading(directory: model.directory)
        let journal = try Notebook(directory: model.directory)
        guard restored.clippings.isEmpty, restored.progress.pilot?.rounds[next]?.stop == .done,
              journal.source(for: "还") == source,
              journal.marks.filter({ Skill(action: $0.action) != nil }) == before.marks.filter({ Skill(action: $0.action) != nil }),
              !String(decoding: try journal.backup(), as: UTF8.self).contains(clip.text) else {
            throw Failure.wrongState("local results changed scheduled reviews or leaked")
        }
    }

    private static func taiwanWalk(_ model: ReaderModel, in output: URL) async throws {
        let icons = Taiwan.visuals.values.flatMap { [$0.firstImage, $0.changedImage] } + Topic.allCases.map(\.symbol)
        for symbol in Set(icons) where UIImage(systemName: symbol) == nil {
            throw Failure.wrongState("missing practice symbol " + symbol)
        }
        let schedule = model.notebook.marks.filter { Skill(action: $0.action) != nil }
        let source = model.notebook.source(for: "还")
        guard let source else { throw Failure.wrongState("missing saved source") }
        model.route = [.taiwan]
        try await capture("72-taiwan", in: output)
        perform("course.language")
        try await settle()
        perform("language.taiwan")
        model.preferences.showZhuyin = true
        try await capture("73-language", in: output, changedFrom: "72-taiwan")
        guard model.order == .taiwan, model.preferences.speech == .taiwan,
              model.spelling("饭") == "飯", model.spelling("还", within: "我还没还书", at: 3) == "還" else {
            throw Failure.wrongState("Taiwan preset")
        }
        model.route = [.read("饭", "蛋炒饭", false, at: 2)]
        try await capture("74-traditional", in: output)
        perform("reveal")
        try await capture("75-compare", in: output, changedFrom: "74-traditional")
        perform("form.simplified")
        try await capture("76-shapes", in: output, changedFrom: "75-compare")
        perform("forms.close")
        try await settle(750)
        model.route = [.source(source, "还")]
        try await capture("77-position", in: output)
        guard model.notebook.source(for: "还") == source, source.offset == 3,
              let word = model.library.items["还"],
              model.pronunciation(word, in: "我还没还书", at: 3) == "huán" else {
            throw Failure.wrongState("lost reading after script change")
        }

        model.route = [.taiwan, .topic(.travel)]
        try await capture("78-travel", in: output)
        perform("scene.10")
        try await capture("79-ask", in: output)
        guard model.route.last == .conversation(10, false), playback == nil else {
            throw Failure.wrongState("opening turn or unsolicited audio")
        }
        perform("talk.opening")
        try await settle()
        perform("talk.listen")
        try await capture("80-listen", in: output, changedFrom: "79-ask")
        perform("talk.silent")
        try await capture("81-read", in: output, changedFrom: "80-listen")
        perform("talk.help")
        try await capture("82-reply", in: output)
        perform("talk.change")
        try await settle()
        perform("talk.changedText")
        try await capture("83-change", in: output)
        guard let scene = Taiwan.scene(10, privateStudy: false) else { throw Failure.wrongState("scene missing") }
        perform("choice." + String(scene.answer))
        try await capture("84-feedback", in: output, changedFrom: "83-change")
        perform("talk.recap")
        try await capture("85-visual", in: output)
        guard model.course.everyday.decisions[10] == true, model.course.everyday.due(scene.key) == nil else {
            throw Failure.wrongState("assisted conversation graded")
        }

        model.route = [.taiwan]
        try await settle()
        perform("course.start")
        try await capture("86-session", in: output)
        guard let turn = model.course.everyday.resume, let focus = turn.focus, turn.minutes == 30 else {
            throw Failure.wrongState("session start")
        }
        perform("session.reveal")
        try await settle()
        perform("session.pause")
        try await capture("87-pause", in: output)
        model.route = [.taiwan]
        try await settle()
        perform("course.resume")
        try await capture("88-return", in: output)
        let recovered = CourseState(root: model.root)
        guard recovered.everyday.resume?.focus == focus, recovered.everyday.resume?.revealed == true,
              model.route.last == .immersion(0, turn.scene, false) else {
            throw Failure.wrongState("resumed on another question")
        }
        perform("session.advance")
        try await capture("89-ear", in: output)
        guard model.course.everyday.resume?.block == .listen else { throw Failure.wrongState("listening block") }
        model.route = [.taiwan, .stories]
        try await capture("90-story", in: output)
        perform("story.reveal")
        try await capture("91-model", in: output, changedFrom: "90-story")
        model.route = [.wordBank("jieyun")]
        try await capture("92-search", in: output)
        model.route = [.taiwan]
        try await settle()
        perform("course.words")
        try await capture("92a-basics", in: output)
        guard model.route.last == .wordBank("") else { throw Failure.wrongState("word bank link") }
        perform("bank.expand")
        try await capture("92b-all", in: output, changedFrom: "92a-basics")
        perform("bank.basics")
        try await settle()
        perform("bank.practice")
        try await capture("92c-word", in: output, changedFrom: "92a-basics")
        perform("bank.reveal")
        try await capture("92d-reveal", in: output, changedFrom: "92c-word")
        perform("bank.sentence")
        try await capture("92e-sentence", in: output, changedFrom: "92d-reveal")
        guard playback == nil else { throw Failure.wrongState("sentence played before a request") }
        perform("line.play")
        try heard("你好，請問廁所在哪裡？")
        perform("bank.sentence")
        try await settle()
        guard playback == nil, model.course.everyday.due("word.0.你好") == nil else {
            throw Failure.wrongState("a word preview scheduled a review")
        }

        let marks = model.notebook.marks
        let daily = model.course.everyday
        let local = model.local
        let beforeForms = model.formPractice
        model.route = [.taiwan, .personal]
        try await capture("93-choice", in: output)
        perform("private.transient")
        try await capture("94-private", in: output, changedFrom: "93-choice")
        guard model.course.opened, !model.course.saving else { throw Failure.wrongState("private entry") }
        model.route.append(.topic(.fertility))
        try await settle()
        perform("scene.26")
        try await capture("95-example", in: output)
        guard model.route.last == .conversation(26, true), model.protectedStudy,
              let example = Taiwan.scene(26, privateStudy: true), let term = Taiwan.terms(in: .fertility).first else {
            throw Failure.wrongState("private route")
        }
        let sentinel = "private-" + UUID().uuidString
        guard !model.record(Mark(sentinel, "save")), !model.updateLocal({ _ in }) else {
            throw Failure.wrongState("private journal")
        }
        model.rememberForm(sentinel, shown: sentinel, result: .good, assisted: false)
        model.open("米")
        model.course.edit(true) {
            $0.save(term)
            $0.attempted(example, correct: false, spoke: true)
            $0.rate(term, .hard)
        }
        guard model.route.last == .conversation(26, true), model.course.personal.savedWords == [term.id],
              model.course.personal.due(term.id) != nil else { throw Failure.wrongState("private study") }
        model.route = [.taiwan, .help]
        try await capture("96-help", in: output)
        guard !model.course.opened && model.course.personal.savedWords.isEmpty else {
            throw Failure.wrongState("private session survived exit")
        }
        let folder = model.course.directory.appendingPathComponent("Local")
        let file = folder.appendingPathComponent(model.course.personal.filename)
        guard !FileManager.default.fileExists(atPath: folder.path) else { throw Failure.wrongState("transient wrote to disk") }
        model.course.enter(remember: true)
        guard model.course.edit(true, { $0.save(term) }) else { throw Failure.wrongState("saving private practice") }
        model.course.close()
        let flags = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
        guard flags.isExcludedFromBackup == true, FileManager.default.fileExists(atPath: file.path) else {
            throw Failure.wrongState("private backup exclusion")
        }
        model.course.enter(remember: false)
        guard model.course.personal.savedWords.isEmpty else { throw Failure.wrongState("mixed histories") }
        model.course.enter(remember: true)
        guard model.course.personal.savedWords == [term.id] else { throw Failure.wrongState("private recovery") }
        model.course.erase()
        model.route = [.taiwan, .notificationOptions]
        try await capture("97-setup", in: output)
        perform("alerts.preview")
        try await capture("98-notification", in: output, changedFrom: "97-setup")
        perform("preview.close")
        try await settle()
        let journal = try Notebook(directory: model.directory)
        guard model.notebook.marks == marks, journal.marks == marks,
              journal.marks.filter({ Skill(action: $0.action) != nil }) == schedule,
              !String(decoding: try journal.backup(), as: UTF8.self).contains(sentinel),
              model.local.clippings == local.clippings, model.formPractice == beforeForms,
              model.course.everyday.resume == daily.resume, model.course.everyday.savedWords == daily.savedWords,
              !FileManager.default.fileExists(atPath: model.course.directory.appendingPathComponent("Local").path),
              model.ambient.practices == 0, !model.ambient.options.enabled else {
            throw Failure.wrongState("private or preview activity leaked")
        }
    }

    private static func phraseWalk(_ model: ReaderModel, in output: URL) async throws {
        let before = model.notebook.marks
        let accent = model.preferences.speech
        let revision = model.course.everyday.vocabularyRevision
        for section in PhraseSection.all where UIImage(systemName: section.symbol) == nil {
            throw Failure.wrongState("missing phrase symbol " + section.symbol)
        }
        guard let first = PhraseTurn.find("wishes.happy"), let other = PhraseTurn.find("wishes.hundred"),
              let toast = PhraseSection.all.first(where: { $0.id == "toast" }) else {
            throw Failure.wrongState("missing wedding phrases")
        }
        model.route = []
        model.tab = .cards
        try await settle()
        perform("cards.phrases")
        try await capture("99-phrasebooks", in: output)
        guard model.route.last == .phrasebooks else { throw Failure.wrongState("missing phrasebooks") }
        perform("phrases.help")
        try await capture("99a-clinic", in: output)
        guard model.route.last == .clinicHelp && model.protectedStudy && !model.course.opened else {
            throw Failure.wrongState("private clinic shortcut")
        }
        perform("help.section.8")
        try await capture("99a-pharmacy", in: output, changedFrom: "99a-clinic")
        perform("help.show.我看不懂藥袋。")
        try await capture("99a-label", in: output, changedFrom: "99a-pharmacy")
        guard !model.course.opened && playback == nil else { throw Failure.wrongState("reading a label opened history or spoke") }
        model.route = [.phrasebooks]
        try await settle()
        perform("phrases.metro")
        try await settle()
        perform("metro.station.say.play")
        try await capture("99a-metro", in: output)
        try heard("我要搭捷運。")
        guard playback?.region == .taiwan else { throw Failure.wrongState("default metro voice") }
        perform("phrase.mainland")
        try await capture("99b-subway", in: output, changedFrom: "99a-metro")
        guard playback == nil else { throw Failure.wrongState("switching wording kept playing") }
        perform("metro.station.say.play")
        try heard("我要坐地铁。")
        model.route = [.phrasebooks]
        try await settle()
        perform("phrases.wedding")
        try await capture("99c-wedding", in: output)
        perform("phrases.wishes")
        try await settle()
        perform("phrase.save.wishes.happy")
        perform("wishes.happy.cue.slow")
        try await capture("100-wishes", in: output)
        try heard("恭喜恭喜，新婚快乐。", slowly: true)
        guard playback?.region == .mainland, model.course.everyday.savedWords.contains(first.bookmark),
              model.course.everyday.due(first.key(.mainland)) == nil else { throw Failure.wrongState("guest greeting") }
        perform("phrase.practice")
        try await settle()
        perform("rehearse.hide")
        try await settle()
        perform("rehearse.cue.play")
        try await capture("101-listen", in: output)
        try heard("恭喜恭喜，新婚快乐。")
        perform("rehearse.reveal")
        try await capture("102-reply", in: output, changedFrom: "101-listen")
        guard playback == nil, model.course.everyday.due(first.key(.mainland)) == nil else {
            throw Failure.wrongState("reveal rated the reply")
        }
        perform("rehearse.ratings")
        try await capture("102a-ratings", in: output)
        perform("recall.Good")
        try await settle()
        guard model.course.everyday.due(first.key(.mainland)) != nil else {
            throw Failure.wrongState("the first reply rating did not take effect")
        }
        perform("rehearse.show")
        try await capture("103-next", in: output, changedFrom: "102a-ratings")
        perform("rehearse.cue.play")
        try heard("祝你们百年好合。")
        perform("rehearse.skip")
        try await settle()
        model.route = [.phrasebooks]
        try await settle()
        perform("phrases.saved")
        try await capture("104-saved", in: output)
        let copy = CourseState(root: model.root).everyday
        guard copy.savedWords.contains(first.bookmark), copy.due(first.key(.mainland)) != nil,
              copy.due(other.key(.mainland)) == nil, copy.vocabularyRevision == revision else {
            throw Failure.wrongState("phrase bookmark or rating did not survive reopening")
        }
        perform("phrases.saved")
        try await settle()
        perform("phrases.wedding")
        try await settle()
        perform("phrases.toast")
        try await settle()
        perform("phrase.card")
        try await capture("105-toast", in: output)
        perform("phrase.readSlow")
        try heard(toast.turns.map(\.reply.mainland.simplified).joined(separator: "\n"), slowly: true)
        guard playback?.region == .mainland else { throw Failure.wrongState("toast voice") }
        perform("phrase.stop")
        guard playback == nil else { throw Failure.wrongState("toast continued after stop") }
        perform("phrase.read")
        perform("phrase.silent")
        try await capture("105a-silent", in: output, changedFrom: "105-toast")
        guard playback == nil else { throw Failure.wrongState("opening silent cards left audio on") }
        perform("silent.next")
        try await capture("105b-line", in: output, changedFrom: "105a-silent")
        perform("silent.back")
        try await settle()
        guard silentLine == 0 else { throw Failure.wrongState("previous did not return to the welcome") }
        for index in 1..<toast.turns.count {
            perform("silent.next")
            try await settle()
            guard silentLine == index, playback == nil else {
                throw Failure.wrongState("silent toast did not advance one line")
            }
            if index == 2 {
                try await capture("105c-thanks", in: output, changedFrom: "105b-line")
                guard !silentText.isEmpty, silentViewport.insetBy(dx: -1, dy: -1).contains(silentText) else {
                    throw Failure.wrongState("thanks or pinyin below the visible cue card")
                }
            }
        }
        perform("silent.next")
        try await capture("105d-done", in: output, changedFrom: "105c-thanks")
        guard silentLine == nil, playback == nil else { throw Failure.wrongState("Done did not close the silent toast") }

        model.route = [.phrasebooks]
        try await settle()
        perform("phrases.everyday")
        try await settle()
        perform("phrase.mainland")
        try await settle()
        perform("phrases.job")
        try await capture("106-job", in: output)
        perform("job.role.say.play")
        try heard("我是软件工程师。")
        guard playback?.region == .mainland else { throw Failure.wrongState("mainland introduction") }
        perform("phrase.taiwan")
        try await capture("107-taiwan-work", in: output, changedFrom: "106-job")
        guard playback == nil else { throw Failure.wrongState("language change did not stop speech") }
        perform("job.role.say.play")
        try heard("我是軟體工程師。")
        guard playback?.region == .taiwan else { throw Failure.wrongState("Taiwan introduction") }
        perform("job.role.say.write")
        try await capture("108-work-forms", in: output, changedFrom: "107-taiwan-work")
        let log = try Notebook(directory: model.directory)
        guard playback == nil, model.preferences.speech == accent, model.notebook.marks == before, log.marks == before,
              copy.practicing == model.course.everyday.practicing, copy.vocabularyRevision == revision,
              model.ambient.practices == 0 else { throw Failure.wrongState("phrase preview changed unrelated progress") }
        perform("forms.close")
        try await settle()
    }

    private static func practiceWalk(_ model: ReaderModel, in output: URL) async throws {
        model.select(.cards)
        model.preferences = StudyPreferences()
        try model.adopt(Notebook())
        try await settle()
        perform("cards.start")
        try await capture("109-deck", in: output)
        let first = Flashcard("米", .read, isNew: true)
        guard study.first == first, study.count == 8, study[3] == Flashcard("米", .write, isNew: true) else {
            throw Failure.wrongState("first-day writing sequence")
        }
        perform("card.halfway")
        try await settle()
        guard study.first == first, model.notebook.marks.isEmpty else { throw Failure.wrongState("short swipe") }
        perform("card.slideLeft")
        try await capture("110-later", in: output)
        guard study.first?.text == "饭", study.suffix(2).map(\.text) == ["米", "米"],
              model.notebook.marks.isEmpty else { throw Failure.wrongState("move without grading") }
        perform("card.slideRight")
        try await capture("111-reveal", in: output)
        guard model.notebook.seen == ["饭"], model.notebook.reviewed == 0 else { throw Failure.wrongState("swipe reveal") }
        perform("card.slideLeft")
        try await settle()
        guard model.notebook.reviewed == 1, model.notebook.marks.last?.value == Recall.again.rawValue,
              study.first?.text == "你" else { throw Failure.wrongState("rate after reveal") }
        perform("nav.Cards")
        try await settle()
        guard model.route.isEmpty else { throw Failure.wrongState("tab return") }

        var book = Notebook()
        let earlier = Date.now.addingTimeInterval(-120)
        try book.apply(Mark("清", "save", at: earlier))
        try book.apply(Mark("清", "rate", value: Recall.easy.rawValue, at: earlier))
        try model.adopt(book)
        try await settle()
        perform("cards.writing")
        try await settle()
        guard study.first == Flashcard("清", .write, isNew: true) else { throw Failure.wrongState("saved writing") }
        perform("card.flip")
        perform("card.slideRight")
        try await settle()
        guard ink.result == nil, model.notebook.marks == book.marks else { throw Failure.wrongState("empty writing grade") }
        perform("card.firstLine")
        try await capture("112-first", in: output)
        perform("card.skipWriting")
        try await settle()
        guard study.first?.text == "清", ink.lines.count == 1 else {
            throw Failure.wrongState("skip discarded ink")
        }
        perform("nav.Places")
        try await settle()
        guard model.tab == .places, model.route.isEmpty else { throw Failure.wrongState("places history") }
        perform("nav.Cards")
        try await capture("113-resume", in: output)
        guard ink.lines.count == 1, strokes == 1, model.notebook.marks == book.marks,
              model.route == [.study(.writing)] else { throw Failure.wrongState("lost ink across tabs") }
        let attempt = ink
        let link = URL(string: "hanzi://settings")!
        EntryPoints.shared.receive(link)
        try await capture("113a-link", in: output)
        guard model.route == [.study(.writing), .notificationOptions] else {
            throw Failure.wrongState("link removed the card")
        }
        perform("nav.card")
        try await settle()
        guard model.route == [.study(.writing)], ink == attempt, model.notebook.marks == book.marks else {
            throw Failure.wrongState("link interrupted writing")
        }
        perform("card.miss")
        try await settle()
        repairButton = .zero
        perform("card.flip")
        try await capture("114-parts", in: output)
        try checkRepairFrame(repairButton, "Fix stroke 2")
        repairGrid = .zero
        guard ink.result?.missing == [1], ink.suggestion == .hard else { throw Failure.wrongState("partial credit") }
        perform("card.repair")
        try await capture("115-fix", in: output)
        try checkRepairFrame(repairGrid, "Correction for 清")
        guard ink.repair == 1, ink.lines.count == 10, !ink.guideTransform.isIdentity else {
            throw Failure.wrongState("preserve good strokes and match their placement")
        }
        perform("card.replace")
        try await settle()
        perform("card.flip")
        try await capture("116-fixed", in: output)
        guard ink.first?.missing == [1], ink.result?.missing == [], ink.suggestion == .hard,
              model.notebook.nextReview(of: "清", skill: .write) == nil else { throw Failure.wrongState("repair inflated grade") }
        perform("card.hard")
        try await settle()
        guard model.notebook.nextReview(of: "清", skill: .write) != nil,
              model.notebook.nextReview(of: "清") == book.nextReview(of: "清") else {
            throw Failure.wrongState("independent writing date")
        }
        perform("nav.Cards")
        try await settle()

        model.preferences.writeTraditional = true
        var changed = Notebook()
        try changed.apply(Mark("饭", "save", at: earlier))
        try changed.apply(Mark("饭", "rate", value: Recall.easy.rawValue, at: earlier))
        try model.adopt(changed)
        try await settle()
        perform("cards.writing")
        try await capture("117-traditional", in: output)
        guard study.first == Flashcard("饭", .writeTraditional, isNew: true) else { throw Failure.wrongState("traditional writing") }
        perform("card.inkHint")
        try await capture("118-count", in: output)
        guard ink.hint == .count, ink.assisted else { throw Failure.wrongState("count hint") }
        perform("card.inkHint")
        try await capture("119-start", in: output)
        guard ink.hint == .start else { throw Failure.wrongState("placement hint") }
        perform("card.firstLine")
        try await settle()
        perform("card.inkHint")
        try await settle(700)
        try await capture("120-next", in: output)
        guard let brush = model.library.writingModel("飯"), ink.nextStroke(brush) == 1 else {
            throw Failure.wrongState("hint follows the ink")
        }
        perform("card.inkHint")
        try await capture("121-trace", in: output)
        guard ink.hint == .outline, model.notebook.marks == changed.marks else { throw Failure.wrongState("hint wrote a grade") }
        perform("card.sample")
        try await settle()
        perform("card.flip")
        try await capture("122-assisted", in: output)
        perform("card.good")
        try await settle()
        guard ink.result?.suggestion == .good, ink.suggestion == .again,
              model.notebook.nextReview(of: "饭", skill: .writeTraditional) == nil else {
            throw Failure.wrongState("guided trace earned credit")
        }
        perform("card.again")
        try await settle()
        let stored = try Notebook(directory: model.directory)
        guard stored.nextReview(of: "饭", skill: .writeTraditional) != nil,
              stored.nextReview(of: "饭", skill: .write) == nil,
              stored.nextReview(of: "饭") == changed.nextReview(of: "饭") else {
            throw Failure.wrongState("changed script date")
        }
        let beforeSkip = study
        guard ink.lines.isEmpty, !beforeSkip.isEmpty else { throw Failure.wrongState("new empty pad") }
        perform("card.skipWriting")
        try await settle()
        guard study == Array(beforeSkip.dropFirst()), model.notebook.marks == stored.marks else {
            throw Failure.wrongState("skip marked a card")
        }
        perform("nav.Notebook")
        try await settle()
        perform("notebook.skills")
        try await capture("123-skills", in: output)
        let progress = CharacterProgress(model.notebook, in: model.library, traditional: true)
        guard progress.reading.inReview == 1, progress.writing.started == 1,
              progress.writing.inReview == 0, progress.readingOnly == 1 else {
            throw Failure.wrongState("skill counts")
        }

        perform("nav.Cards")
        try await settle()
        perform("nav.Cards")
        try await settle()
        try model.adopt(changed)
        try await settle()
        perform("cards.writing")
        try await settle()
        perform("card.counterpart")
        try await settle()
        perform("card.flip")
        try await capture("124-other", in: output)
        guard ink.result?.closerForm == "饭", ink.suggestion != .good,
              model.notebook.nextReview(of: "饭", skill: .writeTraditional) == nil else {
            throw Failure.wrongState("other form feedback")
        }
    }

    private static func interruptionWalk(_ model: ReaderModel, in output: URL) async throws {
        model.route = [.taiwan]
        try await settle()
        let minutes = model.course.everyday.minutes(on: .now)
        perform("course.resume")
        try await settle()
        perform("session.minute")
        try await settle()
        guard let timer = model.course.everyday.resume, timer.block == .listen, timer.elapsed == 60 else {
            throw Failure.wrongState("timed practice checkpoint")
        }
        perform("nav.Notebook")
        try await settle()
        EntryPoints.shared.receive(URL(string: "hanzi://five")!)
        try await capture("125-paused", in: output)
        perform("session.restore")
        try await settle()
        perform("session.finish")
        try await capture("126-finished", in: output)
        perform("nav.Cards")
        try await settle()
        let saved = CourseState(root: model.root)
        guard model.route == [.taiwan], saved.everyday.resume == nil,
              saved.everyday.minutes(on: .now) == minutes + 1 else {
            throw Failure.wrongState("stale timer restored a completed session")
        }

        // Start a new writing question, then use up the day's allowance
        // elsewhere. The pad must survive without billing another new card.
        model.route = []
        try await settle()
        model.preferences = StudyPreferences()
        try model.adopt(Notebook())
        try await settle()
        perform("cards.writing")
        try await settle()
        perform("card.firstLine")
        try await settle()
        let lines = ink.lines
        guard let first = study.first, first.isNew, first.skill.isWriting, lines.count == 1 else {
            throw Failure.wrongState("new writing prompt")
        }
        perform("nav.Notebook")
        try await settle()
        for key in ["你", "我", "他", "她", "好", "看", "听", "说"] {
            guard model.record(Mark(key, "rate", value: Recall.good.rawValue)) else {
                throw Failure.wrongState("background review")
            }
        }
        let marked = model.notebook.marks
        perform("nav.Cards")
        try await capture("127-practice", in: output)
        guard study.first == first, ink.lines == lines, ink.practiceOnly else {
            throw Failure.wrongState("lost pad when allowance changed")
        }
        perform("card.flip")
        try await capture("128-ungraded", in: output)
        perform("card.good")
        try await settle()
        guard ink.result != nil, !ink.permits(.good), model.notebook.marks == marked else {
            throw Failure.wrongState("extra writing grade")
        }
        perform("card.defer")
        try await settle()
        guard study.isEmpty, model.notebook.marks == marked else { throw Failure.wrongState("practice left a mark") }

        perform("nav.Explore")
        try await settle()
        model.route = []
        model.showHome("水")
        try await settle()
        model.showHome("饭")
        try await settle()
        perform("reveal")
        try await settle()
        perform("practice")
        try await settle()
        guard model.notebook.seen.contains("饭"), model.notebook.lastReview(of: "饭") == nil else {
            throw Failure.wrongState("reading before tab change")
        }
        perform("nav.Notebook")
        try await settle()
        guard model.record(Mark("饭", "rate", value: Recall.easy.rawValue)) else {
            throw Failure.wrongState("reading from another tab")
        }
        let reviewed = model.notebook.marks
        perform("nav.Explore")
        try await settle()
        perform("good")
        try await settle()
        guard model.notebook.marks == reviewed else { throw Failure.wrongState("stale reading accepted twice") }
        perform("nav.Notebook")
        try await settle()
        model.preferences.chooseTaiwan()
        try await settle()
        perform("nav.Explore")
        try await capture("129-changed", in: output)
        perform("practice")
        try await settle()
        perform("good")
        try await settle()
        guard model.notebook.marks == reviewed, model.spelling("饭") == "飯" else {
            throw Failure.wrongState("unseen Traditional form graded")
        }
        perform("reveal")
        try await settle()
        guard model.notebook.marks.count == reviewed.count + 1, model.notebook.marks.last?.action == "reveal" else {
            throw Failure.wrongState("new form did not need a fresh reveal")
        }

        model.preferences = StudyPreferences()
        model.showHome("车")
        try await settle()
        let beforeClue = model.notebook.marks
        perform("hints.pinyin")
        try await capture("130-pinyin", in: output)
        readerClues = nil
        perform("reader.inspectClues")
        guard readerClues == [.pinyin], model.spelling("车") == "车" else {
            throw Failure.wrongState("pinyin clue before script change")
        }
        perform("nav.Notebook")
        try await settle()
        model.preferences.chooseTaiwan()
        try await settle()
        perform("nav.Explore")
        try await capture("131-clean", in: output)
        readerClues = nil
        perform("reader.inspectClues")
        guard readerClues == [], model.spelling("车") == "車", model.notebook.marks == beforeClue else {
            throw Failure.wrongState("clue carried over to a new form")
        }

        let prior = model.formPractice.evidence(for: "车")
        let turn = model.formPractice.face("车", traditional: "車", order: .compare, hasPriorGrade: false)
        perform("nav.Notebook")
        try await settle()
        model.preferences = StudyPreferences()
        try await settle()
        perform("nav.Explore")
        try await settle()
        perform("reveal")
        try await settle()
        perform("practice")
        try await settle()
        perform("good")
        try await capture("132-helped", in: output)
        let after = model.formPractice
        guard model.notebook.marks.count == beforeClue.count + 2,
              model.notebook.marks.last?.text == "车", model.notebook.marks.last?.action == "rate",
              let evidence = after.evidence(for: "车"),
              evidence.helped == (prior?.helped ?? 0) + 1,
              evidence.independent == (prior?.independent ?? 0),
              after.face("车", traditional: "車", order: .compare, hasPriorGrade: false) == turn else {
            throw Failure.wrongState("script round trip erased assistance")
        }
        model.showHome("水")
        try await settle()
        perform("reveal")
        try await settle()
        perform("practice")
        try await settle()
        perform("good")
        try await settle()
        guard let water = model.formPractice.evidence(for: "水"),
              water.helped == (after.evidence(for: "水")?.helped ?? 0), water.independent >= 1,
              model.notebook.marks.last?.text == "水", model.notebook.marks.last?.action == "rate" else {
            throw Failure.wrongState("help leaked into a different reading")
        }

        let beforeInside = model.notebook.marks
        model.showHome("内")
        try await capture("133-inside", in: output)
        model.preferences.chooseTaiwan()
        try await capture("134-inside-tw", in: output, changedFrom: "133-inside")
        guard model.spelling("内") == "內", model.notebook.marks == beforeInside,
              let inside = model.library.writingModel("內"),
              let lines = inside.guide(in: WritingGrid.square), lines.count == 4,
              lines[3][0].y < lines[2][0].y else {
            throw Failure.wrongState("Traditional 內 lacks the long final stroke of 入")
        }
    }

    private static func checkRepairFrame(_ frame: CGRect, _ name: String) throws {
        guard !frame.isEmpty, cardViewport.insetBy(dx: -1, dy: -1).contains(frame) else {
            throw Failure.wrongState("\(name) \(frame) outside card \(cardViewport)")
        }
    }

    private static func openingWalk(_ model: ReaderModel, in output: URL, target: String,
                                    stroke: Int, cue: StrokeFeedback, summary: String) async throws {
        // Each example starts with its own notebook. Tapping the active
        // tab on an ungraded correction would ask to discard the drawing.
        if model.tab != .cards { model.select(.cards) }
        model.route = []
        model.preferences = StudyPreferences()
        try await settle()
        guard !model.confirmLeavingInk, !model.writingInProgress else {
            throw Failure.wrongState("previous drawing covered " + target)
        }
        var book = Notebook()
        let earlier = Date.now.addingTimeInterval(-120)
        try book.apply(Mark(target, "save", at: earlier))
        try book.apply(Mark(target, "rate", value: Recall.easy.rawValue, at: earlier))
        try model.adopt(book)
        try await settle()
        perform("cards.writing")
        try await settle()
        guard !model.confirmLeavingInk, study.first == Flashcard(target, .write, isNew: true) else {
            throw Failure.wrongState("writing " + target)
        }
        perform("card.nearMiss")
        try await settle()
        repairButton = .zero
        perform("card.flip")
        if cue == .aboveBar { try await capture("135-opening", in: output) }
        else if cue == .onTopBar { try await capture("141-noon", in: output) }
        else { try await capture("138-enter", in: output) }
        try checkRepairFrame(repairButton, "Fix stroke \(stroke) of " + target)
        repairGrid = .zero
        let revealed = model.notebook.marks
        guard revealed.dropLast().elementsEqual(book.marks), revealed.last?.action == "reveal",
              revealed.last?.text == target else {
            throw Failure.wrongState("checking \(target) should reveal it once without a rating")
        }
        let index = stroke - 1
        guard let first = ink.result, first.focus == index, first.feedback[index] == cue,
              first.suggestion == .hard, ink.lines.count == first.expected, ink.lines.indices.contains(index),
              WritingResult.firstTry(first) == summary else {
            throw Failure.wrongState("missing cue for \(target) stroke \(stroke)")
        }
        var kept = ink.lines
        kept.remove(at: index)
        perform("card.repair")
        if cue == .aboveBar { try await capture("136-opening-fix", in: output) }
        else if cue == .onTopBar { try await capture("142-noon-fix", in: output) }
        else { try await capture("139-enter-fix", in: output) }
        try checkRepairFrame(repairGrid, "Correction for " + target)
        guard ink.repair == index, ink.lines == kept else {
            throw Failure.wrongState("replace only \(target) stroke \(stroke)")
        }
        perform("card.replace")
        try await settle()
        perform("card.flip")
        if cue == .aboveBar { try await capture("137-opening-repaired", in: output) }
        else if cue == .onTopBar { try await capture("143-noon-repaired", in: output) }
        else { try await capture("140-enter-repaired", in: output) }
        var repaired = ink.lines
        guard repaired.indices.contains(index) else { throw Failure.wrongState("missing replacement") }
        repaired.remove(at: index)
        guard repaired == kept, ink.result?.suggestion == .good, ink.first == first,
              ink.suggestion == .hard, model.notebook.marks == revealed else {
            throw Failure.wrongState("repair changed the first try or kept strokes of " + target)
        }
    }

    static func run(_ model: ReaderModel) async {
        await preview(model)
        guard running else { return }
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(true) }
        let output = model.root.appendingPathComponent("Checkpoints")
        do {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            scan = try await menu(model.library)
            try await verifySamples(model, in: output)
            defer { scan = nil }
            try await settle()
            guard model.homeText == "饭", model.notebook.marks.isEmpty else { throw Failure.wrongState("start") }
            try await capture("01-menu", in: output)
            perform("picture.hint")
            try await capture("01a-hint", in: output)
            guard model.notebook.marks.isEmpty else { throw Failure.wrongState("hint recorded a review") }
            for text in model.library.order {
                if let picture = model.library.picture(for: text), !picture.drawable {
                    throw Failure.wrongState("missing symbol for " + text)
                }
                for (position, letter) in text.enumerated() where text.count > 1 {
                    if let picture = model.library.picture(for: String(letter), within: text, at: position),
                       !picture.drawable { throw Failure.wrongState("missing symbol in " + text) }
                }
            }
            perform("meaning")
            try await capture("02-food", in: output)
            guard model.notebook.seen == ["饭"], model.notebook.reviewed == 0 else { throw Failure.wrongState("tap") }
            perform("sound")
            try await capture("03-sound", in: output)
            perform("bookmark")
            ratingChoices = .zero
            perform("practice")
            try await capture("03a-rating", in: output, changedFrom: "03-sound")
            guard !ratingChoices.isEmpty, !navigationStrip.isEmpty,
                  ratingChoices.minY >= 0, ratingChoices.maxY <= navigationStrip.minY + 1,
                  model.notebook.saved.contains("饭"), model.notebook.reviewed == 0 else {
                throw Failure.wrongState("Review choices hidden or prematurely graded")
            }
            perform("good")
            try await settle()
            let stored = try Notebook(directory: model.directory)
            guard stored.saved == ["饭"], stored.nextReview(of: "饭") != nil else { throw Failure.wrongState("rating") }
            model.open("蛋炒饭")
            try await settle()
            try await capture("04-dish", in: output)
            guard !model.notebook.seen.contains("蛋炒饭") else { throw Failure.wrongState("dish opened revealed") }
            perform("reveal")
            try await capture("04a-dish-read", in: output)
            guard model.notebook.seen.contains("蛋炒饭") else { throw Failure.wrongState("dish") }
            model.route = []
            model.tab = .cards
            try await settle()
            try await capture("05-cards", in: output)
            let beforeCards = model.notebook
            model.route = [.study(.daily)]
            try await settle()
            try await capture("05a-front", in: output)
            guard let first = study.first, first == Flashcard("米", .read, isNew: true),
                  model.notebook.marks == beforeCards.marks else {
                throw Failure.wrongState("card front \(study.first?.id ?? "empty") vs read:米, marks \(model.notebook.marks.count - beforeCards.marks.count)")
            }
            cardClues.removeAll()
            perform("card.context")
            try await capture("05b-hint", in: output, clue: .example)
            perform("hints.next")
            try await capture("05b1-association", in: output, clue: .association)
            perform("hints.choose")
            try await capture("05b1a-choose", in: output)
            perform("hints.shape")
            try await capture("05b2-part", in: output)
            perform("hints.stroke")
            try await capture("05b2a-stroke", in: output)
            perform("hints.print")
            try await capture("05b3-letters", in: output, clue: .print)
            perform("hints.pinyin")
            try await capture("05b4-pinyin", in: output, clue: .pinyin)
            guard model.notebook.marks == beforeCards.marks else { throw Failure.wrongState("card hint") }
            perform("card.flip")
            try await capture("05c-back", in: output)
            guard model.notebook.seen.contains(first.text) else { throw Failure.wrongState("card flip") }
            perform("card.good")
            try await capture("05d-next", in: output)
            let comparisons = try DeviceFiles.read(FormPractice.self, in: model.studyFolder, file: "forms.json")
            guard model.issue == nil, comparisons == model.formPractice,
                  comparisons?.evidence(for: first.text)?.helped == 1,
                  model.notebook.nextReview(of: first.text, skill: first.skill) != nil,
                  try Notebook(directory: model.directory).nextReview(of: first.text, skill: first.skill) != nil,
                  model.notebook.nextReview(of: "饭") == beforeCards.nextReview(of: "饭") else {
                throw Failure.wrongState("card rating")
            }
            model.route = []
            model.tab = .places
            try await capture("06-places", in: output)
            model.route.append(.camera)
            try await settle()
            perform("unknown")
            try await capture("07-unfamiliar", in: output)
            perform("menu")
            try await capture("08-recovered", in: output)
            model.open("牛肉面")
            try await settle()
            perform("reveal")
            try await settle()
            guard model.notebook.seen.contains("牛肉面") else { throw Failure.wrongState("recovered") }
            model.route = [.read("画蛇添足", nil, false)]
            try await settle()
            perform("reveal")
            try await capture("09-story", in: output)
            model.route = []
            model.tab = .notebook
            try await settle()
            try await capture("10-notebook", in: output)
            model.route = [.family("青")]
            try await settle()
            try await capture("11-family", in: output)
            model.route = [.listen("menu")]
            try await settle()
            try await capture("12-voice", in: output)
            guard !model.notebook.seen.contains("来一碗牛肉面") else { throw Failure.wrongState("listening") }
            perform("listen.show")
            try await capture("13-line", in: output)
            guard model.notebook.seen.contains("来一碗牛肉面"), model.notebook.reviewed == 2 else {
                throw Failure.wrongState("line")
            }
            model.route = []
            try await settle()
            model.route = [.listen("hearing")]
            try await settle()
            perform("listen.show")
            try await capture("14-hearing", in: output)
            guard model.notebook.seen.contains("我听得懂但是看不懂") else { throw Failure.wrongState("hearing") }
            let names = "弓长张还是立早章"
            model.route = [.read(names, nil, false)]
            try await settle()
            perform("reveal")
            try await capture("15-which-zhang", in: output)
            model.open("张", within: names, at: 2)
            try await settle()
            perform("meaning")
            try await capture("16-bow", in: output)
            guard model.notebook.seen.isSuperset(of: [names, "张"]), model.notebook.reviewed == 2 else {
                throw Failure.wrongState("surname")
            }
            model.route = [.place("menu")]
            try await settle()
            perform("cues.Pictures")
            try await capture("17-pictures", in: output)
            model.route = [.sayings("stories")]
            try await settle()
            perform("cues.Pictures")
            try await capture("18-rebus", in: output)
            model.route = [.sayings("eating")]
            try await settle()
            try await capture("18b-figures", in: output)
            model.open("吃醋")
            try await settle()
            try await capture("18c-vinegar", in: output)
            guard !model.notebook.seen.contains("吃醋") else { throw Failure.wrongState("figure revealed") }
            model.open("马上")
            try await settle()
            guard !model.notebook.seen.contains("马上") else { throw Failure.wrongState("scene word revealed") }
            try await capture("18d-soon", in: output)
            model.route = [.read("还", "我还没还书", true, at: 3)]
            try await settle()
            perform("picture.hint")
            try await capture("19-return", in: output)
            guard !model.notebook.seen.contains("还") else { throw Failure.wrongState("hint revealed a word") }
            model.route = [.stamps]
            try await settle()
            try await capture("20-album", in: output)
            model.route.append(.stamp("饭"))
            try await settle()
            try await capture("21-stamp", in: output)
            guard let stamp = model.library.stamp(for: "饭"), stamp.progress(in: model.notebook).read == 1
            else { throw Failure.wrongState("missing back credit") }
            model.route.append(.spot("饭"))
            try await settle()
            let before = model.notebook.marks
            perform("picture.hint")
            try await capture("22-spot", in: output)
            perform("spot.蛋炒饭")
            try await capture("23-retry", in: output)
            guard model.notebook.marks == before else { throw Failure.wrongState("incorrect guess recorded") }
            perform("spot.米饭")
            try await capture("24-rice", in: output)
            guard model.notebook.spotted == ["米饭"] else { throw Failure.wrongState("first scene") }
            for text in ["蛋炒饭", "吃饭了吗"] {
                perform("spot.next")
                try await settle()
                perform("spot." + text)
                try await settle()
            }
            perform("spot.next")
            try await capture("25-seal", in: output)
            let after = try Notebook(directory: model.directory)
            guard stamp.progress(in: after).filled, after.reviewed == 2,
                  after.nextReview(of: "饭") == stored.nextReview(of: "饭"),
                  after.marks.count == before.count + 3 else { throw Failure.wrongState("stamp or FSRS") }
            model.route.removeLast()
            try await settle()
            try await capture("26-earned", in: output)
            func peek(_ key: String) async throws {
                guard let collection = model.library.stamp(for: key),
                      collection.progress(in: model.notebook).read == 0 else {
                    throw Failure.wrongState("missing or already credited " + key)
                }
                model.route = [.stamps, .stamp(key)]
                try await settle()
                perform("stamp.peek")
            }
            try await peek("铁")
            try await capture("27-trains", in: output)
            try await peek("梯")
            try await capture("28-stairs", in: output)
            try await peek("门")
            try await capture("29-doors", in: output)
            try await peek("票")
            try await capture("30-receipts", in: output)
            try await peek("国")
            try await capture("31-arrivals", in: output)
            try await peek("说")
            try await capture("32-again", in: output)
            guard model.notebook.marks == after.marks else { throw Failure.wrongState("peeking changed progress") }
            model.route = [.camera]
            try await settle()
            perform("menu.photo")
            try await settle()
            perform("sign.find")
            try await settle()
            perform("picture.hint")
            try await capture("33-photo", in: output)
            try heard("牛肉面")
            perform("find.slow")
            try heard("牛肉面", slowly: true)
            perform("find.line.蛋炒饭")
            try await capture("34-other", in: output)
            try heard("蛋炒饭")
            perform("find.format")
            try await capture("35-type", in: output)
            perform("find.line.牛肉面")
            try await capture("36-heard", in: output)
            try heard("牛肉面")
            perform("find.next")
            try await settle()
            try heard("蛋炒饭")
            perform("find.line.牛肉面")
            try heard("牛肉面")
            perform("find.show")
            try await capture("37-show", in: output)
            try heard("蛋炒饭")
            perform("find.next")
            try await settle()
            perform("edit")
            try await settle()
            perform("sign.find")
            try await capture("38-edited", in: output)
            try heard("牛肉面")
            perform("find.back")
            try await settle()
            perform("iron")
            try await settle()
            perform("sign.find")
            try await settle()
            perform("find.line.高铁")
            try await capture("39-shared", in: output)
            try heard("高铁")
            perform("find.replay")
            try heard("地铁")
            perform("find.back")
            try await settle()
            perform("names")
            try await capture("39a-names", in: output)
            perform("two.sounds")
            try await settle()
            perform("sign.find")
            try await settle()
            try heard("还没吃")
            perform("find.line.还书")
            try await capture("39b-pronunciation", in: output)
            try heard("还书")
            perform("find.back")
            try await settle()
            perform("gate")
            try await settle()
            perform("sign.same")
            try await capture("39c-gate", in: output)
            try heard("闸机。炸鸡")
            perform("sign.clear")
            try await capture("40-gallery", in: output)
            perform("sample.family")
            try await settle()
            perform("ink.family.4")
            try await capture("41-message", in: output)
            try heard("想家了")
            perform("sample.play")
            try await capture("42-bubbles", in: output)
            try heard("妈妈")
            perform("find.back")
            try await settle()
            guard playback == nil else { throw Failure.wrongState("voice continued after leaving") }
            func visit(_ name: String, _ index: Int) async throws {
                perform("sample.back")
                try await settle()
                perform("sample." + name)
                try await settle()
                perform("ink." + name + "." + String(index))
            }
            try await visit("menu", 5)
            try await capture("43-lunch", in: output)
            try await visit("shops", 4)
            try await capture("44-shops", in: output)
            try await visit("metro", 9)
            try await capture("45-subway", in: output)
            try await visit("airport", 2)
            try await capture("46-air", in: output)
            try await visit("rail", 9)
            try await capture("47-rail", in: output)
            guard try Notebook(directory: model.directory).marks == after.marks else {
                throw Failure.wrongState("sign listening changed the notebook")
            }
            // A character that settled in reading weeks ago becomes a writing card.
            let practiced = model.notebook.marks
            var date = Date.now.addingTimeInterval(-40 * 86_400)
            for _ in 0..<3 {
                guard model.record(Mark("木", "rate", value: Recall.easy.rawValue, at: date)),
                      let due = model.notebook.nextReview(of: "木") else { throw Failure.wrongState("past rating") }
                date = min(due, Date.now.addingTimeInterval(-86_400))
            }
            guard model.notebook.settled("木") else { throw Failure.wrongState("settled reading") }
            model.route = [.study(.writing)]
            try await settle()
            guard study.first == Flashcard("木", .write, isNew: true) else { throw Failure.wrongState("writing card") }
            try await capture("48-write", in: output)
            perform("card.sample")
            try await capture("48a-drawn", in: output)
            perform("card.flip")
            try await capture("49-compare", in: output)
            guard written?.suggestion == .good else { throw Failure.wrongState("handwriting check") }
            perform("card.good")
            try await settle()
            // Three past readings, the reveal on checking, and the writing rating.
            guard model.notebook.nextReview(of: "木", skill: .write) != nil,
                  model.notebook.marks.last?.action == "rate.write", model.notebook.marks.last?.text == "木",
                  model.notebook.marks.count == practiced.count + 5 else { throw Failure.wrongState("writing rating") }
            try await readingWalk(model, in: output)
            try await taiwanWalk(model, in: output)
            try await phraseWalk(model, in: output)
            try await practiceWalk(model, in: output)
            try await interruptionWalk(model, in: output)
            try await openingWalk(model, in: output, target: "已", stroke: 3, cue: .aboveBar,
                                  summary: "Stroke 3 needed a different start")
            try await openingWalk(model, in: output, target: "入", stroke: 1, cue: .together,
                                  summary: "Stroke 1 missed the side of stroke 2")
            try await openingWalk(model, in: output, target: "午", stroke: 4, cue: .onTopBar,
                                  summary: "Stroke 4 needed a different start")
            try "ok".write(to: output.appendingPathComponent("done"), atomically: true, encoding: .utf8)
        } catch {
            try? String(describing: error).write(to: output.appendingPathComponent("failed"), atomically: true, encoding: .utf8)
        }
    }
}

extension View {
    @ViewBuilder func walk(_ key: String, _ action: @escaping () -> Void) -> some View {
        if Walk.listening { modifier(Walk.receive(key, action: action)) }
        else { self }
    }
}
#else
import SwiftUI
extension View {
    func walk(_ key: String, _ action: @escaping () -> Void) -> some View { self }
}
#endif
