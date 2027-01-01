import SwiftUI
import HanziKit

struct PassageScreen: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var type
    let scene: Passage
    var source: BookmarkSource?
    var savedKey: String?
    @State private var started = false
    @State private var attempt: ReadingAttempt?
    @State private var clock: ContinuousClock.Instant?
    @State private var extraTime: Duration = .zero
    @State private var breaks = false
    @State private var clue = false
    @State private var translations = false
    @State private var heard = false
    @State private var choices = false
    @State private var finishedStory = false
    @State private var selected: SelectedWord?
    @State private var jump: Destination?
    @State private var settings = false
    @State private var visible = false
    @State private var recorded = false
    @State private var showContrast = false

    private var lastMiss: Int? {
        guard let attempt, !attempt.finished else { return nil }
        return attempt.choices.last
    }

    private var done: Bool { scene.story ? finishedStory : attempt?.finished == true }

    var body: some View {
        ScrollViewReader { proxy in
            Page(gap: 16, wide: width == .regular && !scene.story) {
                TopBar(scene.chapter) {
                    if !scene.heldOut {
                        Text("\(scene.ordinal) / \(scene.series.count)")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(Color.secondaryInk)
                            .accessibilityLabel("Part \(scene.ordinal) of \(scene.series.count)")
                    }
                    Tool("paintpalette", "Hints and touch", "scene.settings") { settings = true }
                }
            } content: {
                if scene.story {
                    Text(scene.title).font(.book(29)).accessibilityAddTraits(.isHeader)
                    tools
                    material
                    if !finishedStory {
                        Button("Finish the conversation") { finishStory() }
                            .buttonStyle(ReadingAction()).accessibilityIdentifier("story.done")
                            .walk("story.done") { finishStory() }
                    } else {
                        ending
                    }
                } else if let question = scene.decision {
                    let side = width == .regular && !type.isAccessibilitySize
                    if side, !scene.heldOut {
                        HStack(alignment: .center, spacing: 18) {
                            Text(scene.title).font(.book(34)).accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 0)
                            ReadingVignette(for: scene).frame(width: 142, height: 100)
                        }
                        .padding(.top, 12)
                        Rule()
                    }
                    let layout = side ? AnyLayout(HStackLayout(alignment: .top, spacing: 34))
                        : AnyLayout(VStackLayout(alignment: .leading, spacing: 15))
                    layout {
                        VStack(alignment: .leading, spacing: side ? 19 : 11) {
                            material
                            tools
                            if clue && !done {
                                Label(question.hint, systemImage: "lightbulb")
                                    .font(.callout).foregroundStyle(Color.jade)
                                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("scene.clue").id("scene-clue")
                            }
                            if attempt?.preview == true && !done {
                                Text("Practice · You can try this line as often as you like.")
                                    .font(.footnote).foregroundStyle(Color.secondaryInk)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 14) {
                            if done {
                                result(question)
                            } else {
                                choose(question)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).id("decision")
                    }
                }
            }
            .onAppear {
                visible = true
                begin()
                updateClock()
                if let source, scene.story {
                    Task { @MainActor in
                        await Task.yield()
                        proxy.scrollTo("passage-\(source.line)", anchor: .center)
                    }
                }
            }
            .onDisappear {
                visible = false
                updateClock()
                storeUnfinished()
                model.stopSpeaking()
            }
            .onChange(of: phase) {
                updateClock()
                if phase != .active { storeUnfinished() }
            }
            .onChange(of: attempt?.choices) { storeUnfinished() }
            .onChange(of: attempt?.help) { storeUnfinished() }
            .onChange(of: settings) { updateClock() }
            .onChange(of: done) {
                updateClock()
                if done && !scene.story {
                    withAnimation(reduce ? nil : .easeOut(duration: 0.22)) {
                        proxy.scrollTo("decision", anchor: .top)
                    }
                }
            }
            .onChange(of: clue) {
                if clue {
                    withAnimation(reduce ? nil : .easeOut(duration: 0.18)) { proxy.scrollTo("scene-clue") }
                }
            }
            .onChange(of: lastMiss) {
                guard lastMiss != nil else { return }
                withAnimation(reduce ? nil : .easeOut(duration: 0.18)) {
                    proxy.scrollTo("decision", anchor: .top)
                }
            }
        }
        .tactile(.selection, trigger: selected) { _, item in item != nil }
        .tactile(.selection, trigger: breaks)
        .tactile(.impact(flexibility: .soft, intensity: 0.5), trigger: clue) { _, shown in shown }
        .tactile(.impact(weight: .light, intensity: 0.55), trigger: lastMiss) { _, miss in miss != nil }
        .tactile(.success, trigger: done) { _, _ in attempt?.solved == true || finishedStory }
        .sheet(isPresented: $settings) { HintSettings(canSample: scene.story || done) }
        .sheet(item: $selected, onDismiss: {
            if let jump { model.route.append(jump); self.jump = nil }
        }) { selection in
            WordInspector(line: scene.lines[selection.line], selection: selection, scene: scene,
                          requested: { attempt?.ask($0) }) { key, context in
                jump = .read(key, context?.text, false, at: context?.index)
            }
        }
    }

    private var material: some View {
        PassageMaterial(scene: scene, breaks: breaks, pinned: source, savedKey: savedKey, translated: translations) {
            model.stopSpeaking()
            attempt?.ask(.word)
            selected = $0
        }
    }

    private var tools: some View {
        VStack(alignment: .leading, spacing: 3) {
            WordFlow(gap: 8, lineGap: 3) {
                utility("Words", icon: "text.word.spacing", label: "words", active: breaks) {
                    breaks.toggle()
                    if breaks { attempt?.ask(.boundary) }
                }
                utility("Hear", icon: "speaker.wave.2", label: "hear", active: heard) {
                    attempt?.ask(.sound)
                    heard = true
                    model.say(scene.text)
                }
                if scene.story {
                    utility(translations ? "Hide English" : "English", icon: "character.book.closed",
                            label: "translation", active: translations) { translations.toggle() }
                } else if !done {
                    utility("Clue", icon: "lightbulb", label: "hint", active: clue) {
                        clue.toggle()
                        if clue { attempt?.ask(.cue) }
                    }
                }
                if heard {
                    utility("Slowly", icon: "tortoise", label: "slow") {
                        attempt?.ask(.sound)
                        model.say(scene.text, slowly: true)
                    }
                    utility("Stop", icon: "stop.fill", label: "stop") { model.stopSpeaking(); heard = false }
                }
            }
            Text("Tap any word for hints.").font(.footnote).foregroundStyle(Color.secondaryInk)
        }
    }

    private func utility(_ text: String, icon: String, label: String, active: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: icon)
                .font(.subheadline.weight(.medium)).foregroundStyle(active ? Color.paper : Color.jade)
                .padding(.horizontal, 11).frame(minHeight: 44)
                .background(active ? Color.jade : Color.wash, in: RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("scene." + label)
        .walk("scene." + label, action)
    }

    @ViewBuilder private func choose(_ decision: Decision) -> some View {
        Text(decision.question).font(.book(23)).accessibilityAddTraits(.isHeader)
        if let i = lastMiss, decision.wrong.indices.contains(i) {
            Label(decision.wrong[i], systemImage: "arrow.counterclockwise")
                .font(.body).fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color.vermilion).accessibilityIdentifier("scene.retry")
        }
        if scene.heldOut && !choices {
            Text("Think of your answer first. You can still use any of the reading tools.")
                .font(.callout).foregroundStyle(Color.secondaryInk)
            Button("See the choices") { choices = true }
                .buttonStyle(ReadingAction()).accessibilityIdentifier("scene.commit")
                .walk("scene.commit") { choices = true }
        } else {
            let shapes = scene.format == .shapes
            let layout = shapes ? AnyLayout(WordFlow(gap: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
            layout {
                ForEach(decision.choices.indices, id: \.self) { i in
                    answerButton(decision.choices[i], index: i, shapes: shapes)
                }
            }
        }
        WordFlow(gap: 26, lineGap: 1) {
            Button("Show me") { submit(nil) }.frame(minHeight: 44)
                .accessibilityIdentifier("scene.show").walk("scene.show") { submit(nil) }
            Button("Skip") { submit(nil, skip: true) }.frame(minHeight: 44)
                .accessibilityIdentifier("scene.skip").walk("scene.skip") { submit(nil, skip: true) }
        }.buttonStyle(.plain).foregroundStyle(Color.secondaryInk).font(.subheadline.weight(.medium))
    }

    private func answerButton(_ value: String, index: Int, shapes: Bool) -> some View {
        let wrong = lastMiss == index
        let background: Color = wrong ? Color.vermilion.opacity(0.075) : .slip
        let outline: Color = wrong ? .vermilion : .rule
        let pieces = ["请": "speech on the left", "晴": "sun on the left", "清": "water on the left",
                      "情": "heart on the left", "睛": "eye on the left"]
        let label = pieces[value].map { value + ", " + $0 } ?? value
        return Button { submit(index) } label: {
            HStack(spacing: 10) {
                if !shapes {
                    Image(systemName: wrong ? "arrow.counterclockwise" : "circle")
                        .foregroundStyle(wrong ? Color.vermilion : .secondaryInk)
                }
                Text(value).font(shapes ? .chinese(33) : scene.format == .saying ? .chinese(25) : .body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                if !shapes { Spacer(minLength: 0) }
            }
            .padding(.horizontal, shapes ? 9 : 14).padding(.vertical, 10)
            .frame(minWidth: 52, minHeight: 52)
            .background(background, in: RoundedRectangle(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).stroke(outline, lineWidth: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
        .accessibilityValue(wrong ? "Try again" : "")
        .accessibilityIdentifier("scene.choice.\(index)")
        .walk("scene.choice.\(index)") { submit(index) }
    }

    @ViewBuilder private func result(_ decision: Decision) -> some View {
        if attempt?.skipped == true {
            Text("Skipped").font(.book(25))
            Text("You can leave this line here.").foregroundStyle(Color.secondaryInk)
            if !recorded && model.localIntact {
                Button("Try saving progress again") { finish() }.frame(minHeight: 44)
            }
            Button("Back") { dismiss() }.buttonStyle(ReadingAction())
        } else {
            let correct = attempt?.solved == true
            Label(correct ? "You got it" : "One way to read it", systemImage: correct ? "checkmark.circle.fill" : "book")
                .font(.headline).foregroundStyle(Color.jade).accessibilityIdentifier("scene.result")
            Text(decision.choices[decision.answer]).font(.book(24)).accessibilityIdentifier("scene.key")
            Text(decision.why).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if let translation = scene.translation {
                DisclosureGroup("Full translation") {
                    Text(translation).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                }.tint(.jade)
            }
            if scene.format == .shapes {
                ShapeComparison(focus: scene.focus)
                ComponentPracticeLink(letter: scene.focus)
            }
            ending
        }
    }

    @ViewBuilder private var ending: some View {
        if scene.heldOut {
            Text("This check stays on this device. You can inspect it in Reading record.")
                .font(.footnote).foregroundStyle(Color.secondaryInk)
            Button("Back to comparison") { dismiss() }.buttonStyle(ReadingAction())
        } else {
            let key = scene.focus
            VStack(alignment: .leading, spacing: 10) {
                if scene.story { LabelLine("After reading", tint: .jade) }
                Text(scene.note).font(.callout).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                Button { model.open(key) } label: {
                    HStack {
                        Text(key).font(.chinese(26)).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote)
                    }.frame(minHeight: 50).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("scene.focus")
                WordFlow(gap: 18, lineGap: 2) {
                    SaveFromReading(key: key, pin: scene.source(of: key))
                    Button {
                        model.say(key)
                    } label: { Label("Hear it", systemImage: "ear").frame(minHeight: 44) }
                    if let related = scene.related {
                        Button { model.open(related) } label: {
                            Label(related, systemImage: "arrow.triangle.branch").frame(minHeight: 44)
                        }.accessibilityLabel("Compare with " + related)
                    }
                }.font(.subheadline.weight(.medium)).foregroundStyle(Color.jade).buttonStyle(.plain)
                if scene.format == .saying, let entry = model.library.items[key] {
                    DisclosureGroup("Where the saying comes from", isExpanded: $showContrast) {
                        Origin(item: entry).padding(.top, 9)
                    }.tint(.jade)
                }
            }
            .padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 15))
            if let next = nextScene {
                Button { replace(with: .passage(next.id)) } label: {
                    Label(next.title, systemImage: "arrow.right")
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }.buttonStyle(ReadingAction()).accessibilityIdentifier("scene.next")
                    .walk("scene.next") { replace(with: .passage(next.id)) }
            }
            if let due = model.local.progress.pendingReturn(scene), due > .now {
                Text("This line will come back \(due.formatted(date: .abbreviated, time: .shortened)).")
                    .font(.callout).foregroundStyle(Color.secondaryInk)
            } else if let due = nextChange {
                Text("A different line returns \(due.formatted(date: .abbreviated, time: .shortened)).")
                    .font(.callout).foregroundStyle(Color.secondaryInk)
            }
            WordFlow(gap: 24) {
                Button("Done") { dismiss() }.frame(minHeight: 44)
                Button("All readings") {
                    if model.route.dropLast().last == .readings { dismiss() }
                    else { replace(with: .readings) }
                }.frame(minHeight: 44)
            }.font(.headline).foregroundStyle(Color.jade)
        }
        if !recorded && model.localIntact {
            Button("Try saving progress again") { finish() }.frame(minHeight: 44)
        }
    }

    private var nextChange: Date? {
        let parent = scene.parent ?? scene.id
        let progress = model.local.progress
        return ReadingRoom.passages.filter { $0.parent == parent && $0.id != scene.id && !$0.heldOut }
            .compactMap { progress.pendingReturn($0) }.filter { $0 > .now }.min()
    }

    private var nextScene: Passage? {
        if let next = scene.following {
            if next.parent == nil || (model.local.progress.due(next) ?? .distantFuture) <= .now { return next }
        }
        if let family = scene.family, family % 2 == 1, scene.parent == nil {
            return ReadingRoom.series(family + 1).first
        }
        if scene.id == 103 { return ReadingRoom.stories.first }
        return nil
    }

    private func replace(with destination: Destination) {
        guard !model.route.isEmpty else { return }
        model.stopSpeaking()
        model.route = Array(model.route.dropLast()) + [destination]
    }

    private func begin() {
        let progress = model.local.progress
        if started {
            if let attempt {
                let latest = progress.latest(attempt)
                if latest != attempt {
                    self.attempt = latest
                    choices = true
                    recorded = latest.finished
                }
            }
            return
        }
        started = true
        if !scene.story {
            attempt = progress.start(scene, previousReview: model.notebook.lastReview(of: scene.focus))
        }
        if source != nil || attempt?.choices.isEmpty == false { choices = true }
        model.updateLocal { $0.progress.begin(scene) }
    }

    private func storeUnfinished() {
        guard let attempt, !attempt.finished, scene.heldOut || model.local.progress.keepingAttempts,
              model.local.progress.unfinished[scene.id] != attempt else { return }
        model.updateLocal { $0.progress.pause(attempt) }
    }

    private func updateClock() {
        let now = ContinuousClock.now
        if let clock { extraTime += clock.duration(to: now) }
        let add = Int(extraTime.components.seconds)
        if add > 0 { attempt?.addTime(add); extraTime -= .seconds(add) }
        clock = visible && !settings && phase == .active && !done ? now : nil
    }

    private func submit(_ option: Int?, skip: Bool = false) {
        guard attempt?.finished == false else { return }
        updateClock()
        if let option { attempt?.choose(option) }
        else if skip { attempt?.skip() }
        else { attempt?.reveal() }
        if done { finish() }
    }

    private func finishStory() {
        guard !finishedStory else { return }
        finishedStory = true
        finish()
    }

    private func finish() {
        model.stopSpeaking()
        heard = false
        recorded = model.updateLocal { local in
            local.progress.finish(scene, attempt: attempt)
        }
    }
}

private struct ShapeComparison: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    let focus: String
    var body: some View {
        WordFlow(gap: 9, centered: true) {
            ForEach(["请", "清", "情", "晴", "睛"], id: \.self) { key in
                let shared = model.library.forms[key]?.parts.firstIndex(where: { $0.symbol == "青" })
                Button { model.say(key == "睛" ? "眼睛" : key) } label: {
                    VStack(spacing: 3) {
                        PrintedText(text: key, face: .brush, size: type.isAccessibilitySize ? 65 : 46, part: shared, tint: .jade)
                        if let word = model.library.items[key] {
                            Text(model.pronunciation(word)).font(.footnote).foregroundStyle(Color.jade)
                        }
                    }.padding(.vertical, 6)
                        .background(focus == key ? Color.jade.opacity(0.09) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain).accessibilityLabel(key == "睛" ? "Hear 眼睛" : "Hear \(key)")
                .accessibilityIdentifier("compare." + key)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
