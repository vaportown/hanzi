import SwiftUI
import HanziKit

struct ClippingsScreen: View {
    @Environment(ReaderModel.self) private var model
    @State private var removing: Clipping?
    var body: some View {
        Page(gap: 16) {
            TopBar("Your excerpts") {
                if !model.route.contains(.camera) {
                    Tool("plus", "Add an excerpt", "clips.add") { model.route.append(.camera) }
                }
            }
        } content: {
            Text("These texts belong to this notebook on this device. Photos, excerpts, and edits stay out of iCloud sync and notebook exports.")
                .font(.subheadline).foregroundStyle(Color.secondaryInk)
            Button { model.route.append(.camera) } label: {
                Label(model.route.contains(.camera) ? "Back to sign" : "Photo or pasted text", systemImage: "text.viewfinder")
            }
            .buttonStyle(ReadingAction())
            .accessibilityIdentifier("clips.sign")
            .walk("clips.sign") { model.route.append(.camera) }
            if model.local.clippings.isEmpty {
                Text("Choose Keep excerpt after reading a sign or pasting a message.")
                    .font(.body).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.local.clippings) { clip in
                HStack(spacing: 8) {
                    Button { model.route.append(.excerpt(clip.id)) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(clip.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.footnote).foregroundStyle(Color.secondaryInk)
                            Text(clip.text).font(.chinese(22)).lineLimit(3)
                                .multilineTextAlignment(.leading).privacySensitive()
                        }.frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 52).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("clip.open")
                    Tool("trash", "Delete excerpt", "clip.delete") { removing = clip }
                        .foregroundStyle(Color.vermilion)
                }
                Rule()
            }
        }
        .alert("Delete this excerpt?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
               presenting: removing) { clip in
            Button("Delete", role: .destructive) { model.updateLocal { $0.remove(clip) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This removes the local text. The words you saved to your notebook stay there.")
        }
    }
}

struct ExcerptScreen: View {
    @Environment(ReaderModel.self) private var model
    let clip: Clipping
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focus: Bool

    var body: some View {
        Page {
            TopBar("Excerpt") {
                if editing {
                    Button("Cancel") { editing = false; draft = "" }.padding(.trailing, 12)
                } else {
                    Tool("pencil", "Edit excerpt", "clip.edit") {
                        model.stopSpeaking()
                        draft = clip.text
                        editing = true
                        focus = true
                    }
                }
            }
        } content: {
            if editing {
                Text("Correct the text or add spaces where words should separate.")
                    .foregroundStyle(Color.secondaryInk)
                TextField("Excerpt", text: $draft, axis: .vertical).lineLimit(4...20)
                    .font(.chinese(21)).focused($focus).autocorrectionDisabled()
                    .textInputAutocapitalization(.never).padding(14)
                    .background(Color.slip, in: RoundedRectangle(cornerRadius: 12))
                    .privacySensitive()
                Text("\(draft.count) / 1,200 characters").font(.footnote)
                    .foregroundStyle(draft.count > 1_200 ? Color.vermilion : .secondaryInk)
                if let next = Clipping(draft) {
                    Button("Save changes on this device") {
                        if model.updateLocal({ $0.update(clip, with: next) }) { editing = false; draft = "" }
                    }.buttonStyle(ReadingAction())
                } else {
                    Text("Use a shorter, nonempty excerpt.").foregroundStyle(Color.vermilion)
                }
            } else {
                ExcerptReader(text: clip.text).id(clip.text)
            }
        }.scrollDismissesKeyboard(.interactively)
    }
}

struct ExcerptReader: View {
    @Environment(ReaderModel.self) private var model
    let text: String
    @State private var breaks = false
    @State private var selected: SelectedWord?
    @State private var jump: Destination?
    private var lines: [PassageLine] {
        text.components(separatedBy: "\n").map { PassageLine(literal: $0) }
    }
    var body: some View {
        let content = lines
        VStack(alignment: .leading, spacing: 14) {
            WordFlow(gap: 20) {
                Button { breaks.toggle() } label: {
                    Label(breaks ? "Continuous" : "Words", systemImage: "text.word.spacing").frame(minHeight: 44)
                }.accessibilityIdentifier("clip.words")
                Button { model.say(text, source: true) } label: {
                    Label("Hear", systemImage: "speaker.wave.2").frame(minHeight: 44)
                }
                Button { model.stopSpeaking() } label: {
                    Label("Stop", systemImage: "stop").frame(minHeight: 44)
                }
            }
            .foregroundStyle(Color.jade).font(.subheadline.weight(.medium)).buttonStyle(.plain)
            Text("Tap a word for hints. These word breaks are estimates. You can add spaces to correct them.")
                .font(.footnote).foregroundStyle(Color.secondaryInk)
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(content.indices, id: \.self) { i in
                    PassageText(content: content[i], line: i, breaks: breaks, size: 23) {
                        model.stopSpeaking()
                        selected = $0
                    }
                }
            }.privacySensitive()
        }
        .sheet(item: $selected, onDismiss: {
            if let jump { model.route.append(jump); self.jump = nil }
        }) { selection in
            if content.indices.contains(selection.line) {
                WordInspector(line: content[selection.line], selection: selection, scene: nil,
                              requested: { _ in }) { key, position in
                    jump = .read(key, position?.text, false, at: position?.index)
                }
            }
        }
        .onDisappear { model.stopSpeaking() }
    }
}
