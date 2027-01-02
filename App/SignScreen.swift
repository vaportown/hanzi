import SwiftUI
import PhotosUI
import Vision
import ImageIO
import HanziKit

enum SignReader {
    enum Failure: Error { case image, blank }

    struct Scan: Sendable {
        let text: String
        let clippings: [String: CGImage]
    }

    typealias Line = (text: String, bounds: CGRect, confidence: Float)

    /// Only keep a crop when a whole line contains exactly one reading
    /// and its optional price. A partial line can show a neighboring answer.
    static func read(_ lines: [Line], image: CGImage, library: Library,
                     recheck: (CGImage) -> [Line] = { _ in [] }) -> Scan {
        var clippings = [String: CGImage]()
        var used = Set<String>()
        let full = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var retries = 4
        for line in lines {
            guard line.confidence >= 0.3, line.text.count <= 48 else { continue }
            let matches = library.signMatches(library.segments(in: line.text))
            guard matches.count == 1, let match = matches.first, match.key.count > 1,
                  line.text.filter({ !$0.isWhitespace }) == (match.source + (match.price ?? "")).filter({ !$0.isWhitespace })
            else { continue }
            guard used.insert(match.key).inserted else {
                clippings[match.key] = nil
                continue
            }
            // Vision starts at the lower left. CGImage crops start at the top.
            var rect = VNImageRectForNormalizedRect(line.bounds, image.width, image.height)
            rect.origin.y = full.height - rect.maxY
            guard rect.height >= 16, (1.1...13).contains(rect.width / rect.height) else { continue }
            let crop = rect.insetBy(dx: -rect.height * 0.22, dy: -rect.height * 0.13).integral.intersection(full)
            guard !crop.isEmpty, let clip = image.cropping(to: crop) else { continue }
            // Some Vision versions give a clean menu row 0.3. Keep the
            // original confidence floor unless the isolated print produces
            // one stronger reading of the same characters and price.
            if line.confidence < 0.5 {
                guard retries > 0, !Task.isCancelled else { continue }
                retries -= 1
                let result = recheck(clip)
                guard result.count == 1, let other = result.first, other.confidence >= 0.5,
                      other.text.filter({ !$0.isWhitespace }) == line.text.filter({ !$0.isWhitespace })
                else { continue }
            }
            clippings[match.key] = clip
        }
        return Scan(text: lines.map(\.text).joined(separator: "\n"), clippings: clippings)
    }

    static func recognize(_ data: Data, in library: Library) async throws -> Scan {
        try Task.checkCancellation()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2_800,
        ]
        guard data.count < 48 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw Failure.image }
        let lines = try detect(image, correcting: true)
        try Task.checkCancellation()
        guard !lines.isEmpty else { throw Failure.blank }
        let scan = read(lines, image: image, library: library) { crop in
            (try? detect(crop, correcting: false)) ?? []
        }
        try Task.checkCancellation()
        return scan
    }

    private static func detect(_ image: CGImage, correcting: Bool) throws -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        let supported = try request.supportedRecognitionLanguages()
        let languages = ["zh-Hant", "zh-Hans", "en-US"].filter { supported.contains($0) }
        guard languages.contains(where: { $0.hasPrefix("zh-") }) else { throw Failure.blank }
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = correcting
        let handler = VNImageRequestHandler(cgImage: image)
        try handler.perform([request])
        try Task.checkCancellation()
        return (request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first.map { ($0.string, observation.boundingBox, $0.confidence) }
        }
    }
}

struct SignScreen: View {
    @Environment(ReaderModel.self) private var model
    @State private var sample: PrintedSign?
    @State private var source: PhotosPickerItem?
    @State private var input = ""
    @State private var clippings = [String: CGImage]()
    @State private var mode = CueMode.preferred
    @State private var listening: SignListening?
    @State private var message: String?
    @State private var busy = false
    @State private var inspect = false
    @State private var keep = false
    @FocusState private var editing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let limit = 1_200

    var body: some View {
        // The stop handler belongs to the whole screen. Moving between the
        // editor, a picture and a listening round must not cancel the voice.
        VStack(spacing: 0) {
            if let sample {
                PrintedSignScreen(sample: sample) { self.sample = nil }
            } else if let listening {
                FindByEar(round: listening, clippings: clippings) { self.listening = nil }
            } else {
                ScrollViewReader { proxy in
                    reader.onChange(of: inspect) {
                        if inspect {
                            withAnimation(reduced ? nil : .easeOut(duration: 0.2)) {
                                proxy.scrollTo("sign-actions", anchor: .top)
                            }
                        }
                    }
                }
            }
        }
        .onDisappear { model.stopSpeaking() }
    }

    private func replace(_ text: String, clippings: [String: CGImage] = [:]) {
        model.stopSpeaking()
        inspect = false
        self.clippings = text.count <= limit ? clippings : [:]
        input = String(text.prefix(limit))
        message = text.count <= limit ? nil : "Showing the first \(limit) characters. Paste a shorter section to see more."
    }

    private var reader: some View {
        Page(gap: 16) {
            TopBar("Read a sign") {
                if editing {
                    Button("Done") { editing = false }.padding(.trailing, 8)
                } else { SearchTool() }
            }
        } content: {
            Text("Pick a menu or sign from Photos, or paste the Chinese below. Recognition runs on this device.")
                .font(.subheadline).foregroundStyle(Color.secondaryInk)
            let recognizing = busy
            PhotosPicker(selection: $source, matching: .images) {
                Label(recognizing ? "Reading photo…" : "Choose a photo", systemImage: recognizing ? "hourglass" : "photo")
            }.buttonStyle(ReadingAction()).disabled(busy).accessibilityIdentifier("sign.photo")
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    LabelLine("Check the text")
                    Spacer()
                    if !input.isEmpty {
                        Tool("speaker.wave.2", "Read aloud", "sign.hear") { model.say(input, source: true) }
                        Tool("xmark.circle", "Clear", "sign.clear") { replace("") }.disabled(busy)
                    }
                }
                TextField("Type or paste here", text: Binding(get: { input }, set: { replace($0) }), axis: .vertical)
                    .lineLimit(2...7).font(.body).focused($editing).autocorrectionDisabled()
                    .textInputAutocapitalization(.never).disabled(busy)
                    .padding(14).background(Color.slip, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.rule))
                    .accessibilityIdentifier("sign.input")
                if let message { Text(message).font(.footnote).foregroundStyle(Color.vermilion) }
            }
            if !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                WordFlow(gap: 14, lineGap: 3) {
                    Button {
                        editing = false
                        inspect.toggle()
                    } label: {
                        Label(inspect ? "Close reader" : "Read in context", systemImage: "text.alignleft")
                            .frame(minHeight: 44)
                    }.accessibilityIdentifier("sign.context").walk("sign.context") { inspect.toggle() }
                    if model.local.clippings.contains(where: { $0.text == input.trimmingCharacters(in: .whitespacesAndNewlines) }) {
                        Button(model.route.contains(.clippings) ? "Back to excerpts" : "View excerpts") {
                            model.route.append(.clippings)
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("sign.excerpts")
                        .walk("sign.excerpts") { model.route.append(.clippings) }
                    } else if Clipping(input) != nil {
                        Button {
                            editing = false
                            keep = true
                        } label: {
                            Label("Keep excerpt", systemImage: "doc.badge.plus").frame(minHeight: 44)
                        }
                        .confirmationDialog("Keep this text on this device?", isPresented: $keep, titleVisibility: .visible) {
                            Button("Keep on this device") { saveClipping() }.accessibilityIdentifier("sign.keep.confirm")
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("Only the text is saved. It stays out of sync and exports. You can edit or delete it in Notebook.")
                        }
                        .accessibilityIdentifier("sign.keep")
                        .walk("sign.keep") { saveClipping() }
                    }
                }
                .id("sign-actions")
                .disabled(busy)
                .buttonStyle(.plain).font(.subheadline.weight(.medium)).foregroundStyle(Color.jade)
                if inspect {
                    ExcerptReader(text: input).id(input)
                } else {
                    matches
                }
            } else {
                SignGallery { picked in
                    editing = false
                    model.stopSpeaking()
                    sample = picked
                }.disabled(busy)
                LabelLine("Try a line")
                ForEach(["牛肉面 28元   蛋炒饭 18元", "下一站 人民路\n换乘二号线", "营业中  欢迎光临",
                         "国内出发   国际出发\n国内到达   国际到达", "地铁   高铁   拿铁", "想家了\n我也想你",
                         "还没吃   还书", "张老师   章老师", "闸机   炸鸡", "木字旁   目字旁",
                         "捷運 → 月臺 2\n公車站牌", "內用 · 外帶\n滷肉飯 NT$60"], id: \.self) { text in
                    Button {
                        replace(text)
                        editing = false
                    } label: {
                        HStack {
                            Text(text).font(.chinese(21)).multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "arrow.down.left").font(.footnote)
                        }.frame(minHeight: 44).foregroundStyle(Color.jade).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(busy).accessibilityIdentifier("sign.example." + String(text.prefix(3)))
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .walk("sign.clear") { replace("") }
        .walk("unknown") { replace("XYZ 28.00") }
        .walk("menu") { replace("牛肉面 28元   蛋炒饭 18元") }
        .walk("iron") { replace("地铁   高铁   拿铁") }
        .walk("names") { replace("张老师   章老师") }
        .walk("gate") { replace("闸机   炸鸡") }
        .walk("two.sounds") { replace("还没吃   还书") }
        .walk("edit") { replace(input + " ") }
        #if DEBUG && targetEnvironment(simulator)
        .walk("menu.photo") {
            if let scan = Walk.scan { replace(scan.text, clippings: scan.clippings) }
        }
        #endif
        .task(id: source) {
            guard let item = source else { return }
            busy = true
            editing = false
            message = nil
            defer { busy = false; source = nil }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw SignReader.Failure.image }
                let scan = try await SignReader.recognize(data, in: model.library)
                try Task.checkCancellation()
                replace(scan.text, clippings: scan.clippings)
            } catch SignReader.Failure.blank {
                message = "No text found. Try a closer crop or type a few characters."
            } catch {
                if !Task.isCancelled { message = "Couldn’t read the photo. Try a smaller crop or paste the text." }
            }
        }
    }

    @ViewBuilder private var matches: some View {
        let all = model.library.segments(in: String(input.prefix(limit)))
        let keys = model.library.signMatches(all)
        let local = Taiwan.signTerms(in: input).filter { model.library.key(for: $0.source) == nil }
        let variants = all.filter(\.hasVariant).compactMap { Scripts.variant($0.text) }
        let misses = all.filter { !$0.known && !$0.hasVariant }.map(\.text).joined()
            .unicodeScalars.filter { $0.properties.isIdeographic }
        if !local.isEmpty {
            LabelLine("On a Taiwan sign", tint: .jade)
            ForEach(local.prefix(16)) { term in
                DisclosureGroup {
                    PhrasePanel(line: term.word.line)
                    Button("Open in the everyday word bank") {
                        model.route.append(.wordBank(term.word.line.traditional))
                    }.foregroundStyle(Color.jade).frame(minHeight: 44)
                } label: {
                    Text(term.source).font(.title2).frame(minHeight: 44)
                }.tint(.jade)
            }
        }
        if !variants.isEmpty {
            ForEach(Array(variants.indices.prefix(12)), id: \.self) { i in
                VariantPanel(note: variants[i])
            }
        }
        if keys.isEmpty && local.isEmpty && variants.isEmpty {
            ContentUnavailableView {
                Label("No matches yet", systemImage: "text.magnifyingglass")
            } description: {
                Text("Try a shorter phrase in either script or choose another photo.")
            } actions: {
                Button("Try a sample menu") {
                    replace("牛肉面 28元   蛋炒饭 18元")
                    editing = false
                }.accessibilityIdentifier("sign.try")
            }.accessibilityIdentifier("sign.empty")
        } else if !keys.isEmpty {
            VStack(spacing: 9) {
                HStack {
                    LabelLine("\(keys.count) found", tint: .jade)
                    Spacer()
                    if let exercise = SignListening(keys, library: model.library, notebook: model.notebook,
                                                    shuffle: !ReaderModel.rehearsal) {
                        Button { begin(exercise) } label: {
                            Label("Find by ear", systemImage: "waveform")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.jade)
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .background(Color.wash, in: Capsule())
                        }.buttonStyle(.plain).disabled(busy)
                            .accessibilityIdentifier("sign.find").walk("sign.find") { begin(exercise) }
                    }
                }
                CuePicker(selection: $mode)
            }
            if let pair = model.library.sameSound(in: keys) {
                Button { model.say(pair.recording) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "ear")
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Two spellings, one sound").font(.book(18))
                            Text("Tap to hear \(pair.first) and \(pair.second). \(pair.question)")
                                .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        }
                    }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(Color.jade).background(Color.wash, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain).multilineTextAlignment(.leading).accessibilityIdentifier("sign.same")
                    .walk("sign.same") { model.say(pair.recording) }
            }
            LazyVStack(spacing: 0) {
                ForEach(keys.indices, id: \.self) { i in
                    RowLink(text: keys[i].key, source: keys[i].source, annotation: keys[i].price, mode: mode)
                    Rule()
                }
            }
        }
        if !misses.isEmpty && local.isEmpty {
            Text("Outside this edition  \(String(misses))")
                .foregroundStyle(Color.secondaryInk).font(.footnote).textSelection(.enabled)
        }
    }

    private func saveClipping() {
        guard !busy, let clip = Clipping(input) else { return }
        model.updateLocal { $0.keep(clip) }
    }

    private func begin(_ exercise: SignListening) {
        guard !busy else { return }
        editing = false
        listening = exercise
    }
}
