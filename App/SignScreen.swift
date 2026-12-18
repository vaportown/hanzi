import SwiftUI
import PhotosUI
import Vision
import ImageIO
import HanziKit

enum SignReader {
    enum Failure: Error { case image, blank }

    static func recognize(_ data: Data) async throws -> String {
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
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image)
        try handler.perform([request])
        try Task.checkCancellation()
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        guard !lines.isEmpty else { throw Failure.blank }
        return lines.joined(separator: "\n")
    }
}

struct SignScreen: View {
    @Environment(ReaderModel.self) private var model
    @State private var source: PhotosPickerItem?
    @State private var input = ""
    @State private var message: String?
    @State private var busy = false
    @FocusState private var editing: Bool
    private let limit = 1_200

    var body: some View {
        Page {
            TopBar("Read a sign") {
                if editing {
                    Button("Done") { editing = false }.padding(.trailing, 8)
                } else { SearchTool() }
            }
        } content: {
            Text("Pick a menu or sign from Photos, or paste the Chinese below. Recognition runs on your iPhone.")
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
                        Tool("speaker.wave.2", "Read aloud", "sign.hear") { model.say(input) }
                        Tool("xmark.circle", "Clear", "sign.clear") { input = ""; message = nil }
                    }
                }
                TextField("Type or paste here", text: $input, axis: .vertical)
                    .lineLimit(2...7).font(.body).focused($editing).autocorrectionDisabled()
                    .textInputAutocapitalization(.never).disabled(busy)
                    .padding(14).background(Color.slip, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.rule))
                    .accessibilityIdentifier("sign.input")
                    .onChange(of: input) { _, text in
                        if text.count > limit {
                            input = String(text.prefix(limit))
                            message = "Showing the first \(limit) characters. Paste a shorter section to see more."
                        }
                    }
                if let message { Text(message).font(.footnote).foregroundStyle(Color.vermilion) }
            }
            if !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                matches
            } else {
                LabelLine("Try a sign")
                ForEach(["牛肉面 28元   蛋炒饭 18元", "下一站 人民路\n换乘二号线", "营业中  欢迎光临"], id: \.self) { text in
                    Button {
                        message = nil
                        input = text
                        editing = false
                    } label: {
                        HStack {
                            Text(text).font(.chinese(21)).multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "arrow.down.left").font(.footnote)
                        }.frame(minHeight: 44).foregroundStyle(Color.jade).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("sign.example." + String(text.prefix(3)))
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .walk("unknown") { input = "XYZ 28.00" }
        .walk("menu") { input = "牛肉面 28元   蛋炒饭 18元" }
        .task(id: source) {
            guard let item = source else { return }
            busy = true
            editing = false
            message = nil
            defer { busy = false; source = nil }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw SignReader.Failure.image }
                let text = try await SignReader.recognize(data)
                try Task.checkCancellation()
                input = text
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
        let misses = all.filter { !$0.known }.map(\.text).joined()
            .unicodeScalars.filter { $0.properties.isIdeographic }
        if keys.isEmpty {
            ContentUnavailableView {
                Label("No matches yet", systemImage: "text.magnifyingglass")
            } description: {
                Text("Try a shorter phrase in simplified Chinese or choose another photo.")
            } actions: {
                Button("Try a sample menu") {
                    message = nil
                    input = "牛肉面 28元   蛋炒饭 18元"
                    editing = false
                }.accessibilityIdentifier("sign.try")
            }.accessibilityIdentifier("sign.empty")
        } else {
            LabelLine("Found in the library", tint: .jade)
            VStack(spacing: 0) {
                ForEach(keys.indices, id: \.self) { i in
                    RowLink(text: keys[i].key, annotation: keys[i].price)
                    Rule()
                }
            }
        }
        if !misses.isEmpty {
            Text("Outside this edition  \(String(misses))")
                .foregroundStyle(Color.secondaryInk).font(.footnote).textSelection(.enabled)
        }
    }
}
