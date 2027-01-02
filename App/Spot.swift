import SwiftUI
import HanziKit

struct SpotScreen: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let stamp: InkStamp
    @State private var scenes = [InkStamp.Stop]()
    @State private var index = 0
    @State private var match: SceneMatch?
    @State private var grade: Recall?
    @State private var answer: RecallAnchor?
    @State private var compared = false
    @State private var initial: StampProgress?

    private func start() {
        initial = stamp.progress(in: model.notebook)
        scenes = stamp.scenes(in: model.notebook)
        #if DEBUG && targetEnvironment(simulator)
        if ReaderModel.rehearsal { scenes = stamp.stops }
        #endif
        index = 0
        loadScene()
    }

    private func loadScene() {
        grade = nil
        answer = nil
        compared = false
        match = scenes.indices.contains(index) ? SceneMatch(stamp: stamp, target: scenes[index]) : nil
    }

    private func advance() {
        guard match?.solved == true else { return }
        index += 1
        loadScene()
    }

    private func choose(_ key: String) {
        guard var next = match else { return }
        next.choose(key, in: model.notebook, record: model.record)
        if next.solved && answer == nil {
            let form = model.spelling(key)
            answer = RecallAnchor(shown: form, lastReview: model.notebook.lastReview(of: key))
            if model.library.supportsForms, model.formPractice.firstComparison(key, shown: form,
                    hasPriorGrade: model.notebook.lastReview(of: key) != nil) {
                compared = true
                model.rememberForm(key, shown: form, result: nil, assisted: true)
            }
        }
        match = next
    }

    var body: some View {
        Page(gap: 17) {
            TopBar("Spot it") {
                Button("Done") { dismiss() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.jade)
                    .frame(minHeight: 44).padding(.horizontal, 10)
            }
        } content: {
            if let match {
                question(match)
                choices(match)
                if let selected = match.selection, let item = model.library.items[selected] {
                    if match.solved {
                        solution(item, last: index + 1 == scenes.count)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("You found \(model.spelling(selected))").font(.book(20))
                            Text(item.meaning).font(.body)
                            Text("Try another expression.").font(.subheadline).foregroundStyle(Color.secondaryInk)
                        }
                        .accessibilityElement(children: .combine).accessibilityIdentifier("spot.retry")
                    }
                }
            } else if !scenes.isEmpty {
                finish
            }
        }
        .id(index)
        .onAppear { if scenes.isEmpty { start() } }
        .tactile(.selection, trigger: match?.solved == true) { _, solved in
            solved && index + 1 < scenes.count
        }
        .tactile(.success, trigger: index == scenes.count && !scenes.isEmpty) { _, finished in finished }
    }

    private func question(_ round: SceneMatch) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                LabelLine("Scene \(index + 1) of \(scenes.count)", tint: .jade)
                Spacer()
                ForEach(scenes.indices, id: \.self) { i in
                    Capsule().fill(i < index || (i == index && round.solved) ? Color.vermilion : Color.rule)
                        .frame(width: 19, height: 4)
                }
            }
            Text(round.target.prompt).font(.book(26, .regular)).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("spot.prompt")
            HStack(spacing: 18) {
                Button { model.say(round.target.text) } label: {
                    Label("Hear it", systemImage: "ear").font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.jade).frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("spot.listen")
                if !round.solved, let picture = model.library.picture(for: round.target.text), picture.drawable {
                    PictureButton(picture: picture)
                }
            }
        }
    }

    private func choices(_ round: SceneMatch) -> some View {
        VStack(spacing: 9) {
            ForEach(round.choices, id: \.self) { key in
                let selected = round.selection == key
                let tint = round.solved ? Color.jade : Color.secondaryInk
                Button {
                    if round.solved { model.open(key) }
                    else { choose(key) }
                } label: {
                    HStack(spacing: 10) {
                        Text(model.spelling(key)).font(model.hanFont(key.count > 6 ? 23 : 28))
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if selected {
                            Image(systemName: round.solved ? "checkmark.circle.fill" : "arrow.counterclockwise")
                                .foregroundStyle(tint)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 60).padding(.horizontal, 16)
                    .background(selected ? tint.opacity(0.08) : Color.slip, in: RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).stroke(selected ? tint : Color.rule, lineWidth: 1) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(round.solved && !selected)
                .accessibilityIdentifier("spot." + key)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .walk("spot." + key) { choose(key) }
            }
        }
    }

    private func solution(_ item: Reading, last: Bool) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Button { model.open(item.text) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.useLocalReading ? item.taiwanReading : item.displayReading).font(.subheadline).foregroundStyle(Color.jade)
                        Text(item.meaning).font(.book(22))
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right").foregroundStyle(Color.jade)
                }.multilineTextAlignment(.leading).frame(minHeight: 48).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("spot.answer")
            Button(action: advance) {
                Label(last ? "See the stamp" : "Next scene", systemImage: last ? "seal" : "arrow.right")
            }.buttonStyle(ReadingAction()).accessibilityIdentifier("spot.next").walk("spot.next", advance)
            ScriptPair(item: item)
            if compared {
                Text("First comparison. Your review date stays the same.")
                    .font(.subheadline).foregroundStyle(Color.secondaryInk)
            } else if let answer, answer.shown == model.spelling(item.text) {
                RecallPanel(text: item.text, answer: answer, assisted: true, grade: $grade)
            }
        }
    }

    private var finish: some View {
        let state = stamp.progress(in: model.notebook)
        let fresh = initial?.filled == false && state.filled
        return VStack(spacing: 22) {
            Impression(stamp: stamp, progress: state, size: 116).padding(.top, 18)
            LabelLine(fresh ? "Stamp filled" : "Three scenes spotted", tint: .vermilion)
                .accessibilityIdentifier("spot.complete")
            Text(stamp.title).font(.book(26)).multilineTextAlignment(.center)
            StampStory(stamp: stamp)
            Button { dismiss() } label: {
                Label("Back to the words", systemImage: "arrow.left")
            }.buttonStyle(ReadingAction())
            Button("Play again", action: start)
                .font(.subheadline.weight(.medium)).foregroundStyle(Color.jade).frame(minHeight: 44)
        }
    }
}
