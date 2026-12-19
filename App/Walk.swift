#if DEBUG && targetEnvironment(simulator)
import SwiftUI
import HanziKit

/// A bounded, opt-in rendering walk for a private, headless simulator. The
/// simulator starts with a fresh Rehearsal notebook. No production data or
/// network is needed. XCTest also exercises the controls on dedicated CI.
@MainActor
enum Walk {
    private enum Failure: Error { case noWindow, missingImage, wrongState(String) }
    private static let event = Notification.Name("HanziWalk")
    static let running = ReaderModel.rehearsal && ProcessInfo.processInfo.arguments.contains("-render-walk")

    static func receive(_ key: String, action: @escaping () -> Void) -> some ViewModifier {
        Action(key: key, action: action)
    }

    private struct Action: ViewModifier {
        let key: String
        let action: () -> Void
        func body(content: Content) -> some View {
            content.onReceive(NotificationCenter.default.publisher(for: event)) { note in
                if running, note.object as? String == key { action() }
            }
        }
    }

    private static func settle(_ duration: Int = 520) async throws {
        await Task.yield()
        try await Task.sleep(for: .milliseconds(duration))
    }

    private static func capture(_ name: String, in output: URL) async throws {
        try await settle()
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { throw Failure.noWindow }
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        guard let bytes = image.pngData() else { throw Failure.missingImage }
        try bytes.write(to: output.appendingPathComponent(name + ".png"), options: .atomic)
    }

    private static func perform(_ key: String) {
        NotificationCenter.default.post(name: event, object: key)
    }

    /// Optional qualification on a runtime that includes Chinese Vision assets.
    private static func checkPhoto(_ library: Library) async throws {
        let rect = CGRect(x: 0, y: 0, width: 780, height: 340)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(bounds: rect, format: format).image { context in
            UIColor.white.setFill()
            context.fill(rect)
            for (index, row) in ["牛肉面 28元", "蛋炒饭 18元"].enumerated() {
                (row as NSString).draw(at: CGPoint(x: 50, y: 34 + index * 126), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 84, weight: .medium), .foregroundColor: UIColor.black
                ])
            }
        }
        guard let png = image.pngData() else { throw Failure.missingImage }
        let recognized = try await SignReader.recognize(png)
        let matches = library.signMatches(library.segments(in: recognized))
        guard matches.map(\.key) == ["牛肉面", "蛋炒饭"],
              matches.compactMap(\.price) == ["28元", "18元"] else {
            throw Failure.wrongState("Generated menu OCR: " + String(recognized.prefix(72)))
        }
    }

    static func run(_ model: ReaderModel) async {
        guard running else { return }
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(true) }
        let output = model.root.appendingPathComponent("Checkpoints")
        do {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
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
            perform("practice")
            try await settle()
            perform("good")
            try await settle()
            let stored = try Notebook(directory: model.directory)
            guard stored.saved == ["饭"], stored.nextReview(of: "饭") != nil else { throw Failure.wrongState("rating") }
            model.open("蛋炒饭")
            try await settle()
            try await capture("04-dish", in: output)
            guard model.notebook.seen.contains("蛋炒饭") else { throw Failure.wrongState("dish") }
            model.showAtlas("米饭")
            try await settle()
            try await capture("05-atlas", in: output)
            perform("cues.Readings")
            try await capture("05a-readings", in: output)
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
            guard model.notebook.seen.contains("牛肉面") else { throw Failure.wrongState("recovered") }
            model.route = [.read("画蛇添足", nil, false)]
            try await settle()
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
            guard model.notebook.seen.contains("来一碗牛肉面"), model.notebook.reviewed == 1 else {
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
            try await capture("15-which-zhang", in: output)
            model.open("张", within: names, at: 2)
            try await settle()
            perform("meaning")
            try await capture("16-bow", in: output)
            guard model.notebook.seen.isSuperset(of: [names, "张"]), model.notebook.reviewed == 1 else {
                throw Failure.wrongState("surname")
            }
            model.route = [.place("menu")]
            try await settle()
            try await capture("17-pictures", in: output)
            model.route = [.sayings("stories")]
            try await settle()
            try await capture("18-rebus", in: output)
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
            guard stamp.progress(in: after).filled, after.reviewed == 1,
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
            if ProcessInfo.processInfo.arguments.contains("-check-photo") { try await checkPhoto(model.library) }
            try "ok".write(to: output.appendingPathComponent("done"), atomically: true, encoding: .utf8)
        } catch {
            try? String(describing: error).write(to: output.appendingPathComponent("failed"), atomically: true, encoding: .utf8)
        }
    }
}

extension View {
    @ViewBuilder func walk(_ key: String, _ action: @escaping () -> Void) -> some View {
        if Walk.running { modifier(Walk.receive(key, action: action)) }
        else { self }
    }
}
#else
import SwiftUI
extension View {
    func walk(_ key: String, _ action: @escaping () -> Void) -> some View { self }
}
#endif
