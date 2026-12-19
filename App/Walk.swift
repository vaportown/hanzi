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
        try bytes.write(to: output.appendingPathComponent(name + ".png"), options: .atomic)
    }

    /// The footer can name a word even if the grid scrolled to another
    /// column. Check the rendered cell in the viewport, including edges.
    private static func visibleWord(_ model: ReaderModel, zoomed: Bool = false) throws {
        func viewport(_ view: UIView) -> AtlasViewport? {
            if let map = view as? AtlasViewport { return map }
            for subview in view.subviews {
                if let map = viewport(subview) { return map }
            }
            return nil
        }
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
              let map = viewport(window),
              let index = model.library.landmarks.index(of: model.mapCenter),
              let tile = map.cellForItem(at: IndexPath(item: index, section: 0)),
              map.bounds.insetBy(dx: -1, dy: -1).contains(tile.frame),
              tile.frame.width == (zoomed ? 116 : 80),
              window.bounds.contains(tile.convert(tile.bounds, to: window))
        else { throw Failure.wrongState("map tile outside viewport at " + model.mapCenter) }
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
    static var playback: (text: String, slowly: Bool)?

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

    static func run(_ model: ReaderModel) async {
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
            let beforeAtlas = model.notebook.marks
            perform("cues.Pictures")
            perform("map.landmarks")
            try await capture("05b-landmarks", in: output)
            perform("chart.words")
            try await capture("05b1-personal", in: output)
            guard model.library.landmarks.personalStops(in: model.notebook) == ["蛋炒饭"] else {
                throw Failure.wrongState("personal word list")
            }
            perform("chart.words")
            try await settle()
            perform("landmark.地铁")
            try await settle(840)
            guard model.mapCenter == "地铁" else { throw Failure.wrongState("metro") }
            try await capture("05c-metro", in: output)
            try visibleWord(model)
            perform("map.zoom")
            try await settle(780)
            try await capture("05d-zoom", in: output)
            try visibleWord(model, zoomed: true)
            perform("cues.Hanzi")
            try await capture("05e-hanzi", in: output)
            try visibleWord(model, zoomed: true)
            perform("map.back")
            try await settle()
            guard model.mapCenter == "米饭" else { throw Failure.wrongState("previous word") }
            try await capture("05f-return", in: output)
            perform("cues.Pictures")
            perform("map.landmarks")
            try await settle()
            perform("landmark.双木林")
            try await settle(850)
            guard model.mapCenter == "双木林" else { throw Failure.wrongState("map edge") }
            try await capture("05g-trees", in: output)
            try visibleWord(model)
            perform("map.overview")
            try await capture("05h-lin", in: output)
            perform("map.back")
            try await settle()
            guard model.mapCenter == "米饭", model.notebook.marks == beforeAtlas,
                  try Notebook(directory: model.directory).marks == beforeAtlas else {
                throw Failure.wrongState("browsing the map changed the journal")
            }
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
            let phrase = "我听得懂但是看不懂"
            model.save(phrase)
            let pinned = model.notebook.marks
            model.showAtlas("地铁")
            try await settle(900)
            perform("map.landmarks")
            try await settle()
            perform("chart.words")
            try await capture("48-my-words", in: output)
            perform("landmark." + phrase)
            try await settle(900)
            try await capture("49-return-to-voice", in: output)
            try visibleWord(model)
            guard model.mapCenter == phrase, model.notebook.saved.contains(phrase),
                  model.notebook.marks == pinned, try Notebook(directory: model.directory).marks == pinned,
                  model.notebook.nextReview(of: "饭") == stored.nextReview(of: "饭") else {
                throw Failure.wrongState("return to a saved phrase")
            }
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
