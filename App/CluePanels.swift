import SwiftUI
import HanziKit

struct ContrastExercise: View {
    @Environment(ReaderModel.self) private var model
    let key: String
    @State private var expanded = false

    var body: some View {
        if model.library.supportsForms, let item = Taiwan.contrasts[key] {
            VStack(alignment: .leading, spacing: 10) {
                Label(item.title, systemImage: "arrow.left.arrow.right")
                    .font(.headline).foregroundStyle(Color.jade)
                Text(item.cue)
                Rule()
                Text(item.task).font(.body.weight(.medium))
                if expanded {
                    Text(item.answer).foregroundStyle(Color.jade)
                    if let source = item.source, source.scheme == "https", let host = source.host {
                        Link(destination: source) {
                            Label(host, systemImage: "arrow.up.right.square")
                                .font(.footnote).frame(minHeight: 44)
                        }
                    }
                }
                Button(expanded ? "Hide answer" : "Check my answer") { expanded.toggle() }
                    .frame(minHeight: 44).foregroundStyle(Color.jade)
                    .accessibilityIdentifier("contrast.check")
            }
            .lineSpacing(3).padding(15)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 15)).id(key)
            .onChange(of: key) { expanded = false }
        }
    }
}

/// A paired sign, receipt, or note. The learner can switch between the two
/// versions, point to the changed detail, and replay its original context.
struct SituationGraphic: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    let scene: Conversation
    @State private var changed = true

    var body: some View {
        if let sign = Taiwan.visuals[scene.id] {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Show the detail from", selection: $changed) {
                    Text("First reply").tag(false)
                    Text("Changed reply").tag(true)
                }.pickerStyle(.segmented).accessibilityIdentifier("detail.version")
                let line = changed ? scene.change : scene.reply
                let note = changed ? sign.changed : sign.first
                let graphic = changed ? sign.changedImage : sign.firstImage
                let spoken = note.replacingOccurrences(of: "→ 再", with: "，再")
                    .replacingOccurrences(of: "→", with: "，再")
                    .replacingOccurrences(of: "①", with: "第一張").replacingOccurrences(of: "②", with: "第二張")
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 15))
                    : AnyLayout(HStackLayout(spacing: 16))
                let signboard = scene.topic == .travel
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(changed ? "第二次" : "第一次").font(.callout.bold())
                        Spacer()
                        Text(changed ? "02" : "01").font(.body.monospacedDigit().weight(.bold))
                    }
                    .foregroundStyle(signboard ? Color.white : Color.jade)
                    Rectangle().fill((signboard ? Color.white : Color.jade).opacity(0.5)).frame(height: 1)
                    layout {
                        Image(systemName: graphic)
                            .font(.system(size: 28, weight: .medium))
                            .frame(width: 54, height: 54)
                            .foregroundStyle(signboard ? .black : Color.paper)
                            .background(signboard ? Color.yellow : Color.jade,
                                        in: RoundedRectangle(cornerRadius: 9)).accessibilityHidden(true)
                        Text(note).font(.system(.title2, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(signboard ? Color.white : Color.ink)
                    }
                }
                .environment(\.locale, Locale(identifier: "zh-Hant-TW"))
                .padding(18)
                .background(signboard ? Color(red: 0.06, green: 0.22, blue: 0.27) : Color.slip,
                            in: RoundedRectangle(cornerRadius: signboard ? 10 : 16))
                .overlay { RoundedRectangle(cornerRadius: signboard ? 10 : 16).stroke(Color.rule) }
                .accessibilityElement(children: .combine)
                .accessibilityLabel((changed ? "Changed reply. " : "First reply. ") + spoken)
                Text(line.english).font(.subheadline).foregroundStyle(Color.secondaryInk)
                SpeakLine(line: line, label: "Hear it again", other: true)
                Text("Practice note · fictional example").font(.caption).foregroundStyle(Color.secondaryInk)
            }
            .onChange(of: changed) { model.stopSpeaking() }
        }
    }
}

struct NextConversation: View {
    @Environment(ReaderModel.self) private var model
    @State private var next: Conversation?

    var body: some View {
        Group {
            if let next {
                ConversationLesson(scene: next)
            } else {
                Page { TopBar("Conversation") {} } content: {
                    Text("No conversation is available.").foregroundStyle(Color.secondaryInk)
                }
            }
        }
        .onAppear {
            if next == nil { next = model.course.everyday.suggestions().first }
        }
    }
}
