import SwiftUI
import HanziKit

struct ReadingRecordScreen: View {
    @Environment(ReaderModel.self) private var model
    @State private var erase = false
    @State private var expand = false
    var body: some View {
        let record = model.local.progress
        let complete = record.completed.keys.compactMap(ReadingRoom.passage)
        let firsts = record.attempts.filter { !$0.preview }
        let unaided = firsts.filter { $0.first == .independent }.count
        Page(gap: 17) {
            TopBar("Reading record") {}
        } content: {
            LabelLine("On this device", tint: .jade)
            Text("\(complete.count) of \(ReadingRoom.passages.filter { !$0.heldOut }.count) readings")
                .font(.book(27))
            let stories = complete.filter(\.story).count
            Text("\(stories) \(stories == 1 ? "conversation" : "conversations") finished. A reread counts once. You can return to any line.")
                .font(.callout).foregroundStyle(Color.secondaryInk)
            BookLink(title: "All readings", detail: "Choose a setting or read the next episode.", icon: "books.vertical",
                     destination: .readings)
            if !complete.isEmpty {
                DisclosureGroup("Finished readings") {
                    ForEach(complete.sorted { (record.completed[$0.id] ?? .distantPast) > (record.completed[$1.id] ?? .distantPast) }) { scene in
                        BookLink(title: scene.title, detail: scene.label, icon: scene.symbol, destination: .passage(scene.id))
                    }
                }.tint(.jade)
            }
            Rule()
            Toggle("Keep my attempts", isOn: Binding(get: { record.keepingAttempts }, set: { flag in
                model.updateLocal { $0.progress.keepingAttempts = flag }
            })).font(.headline).tint(.jade).accessibilityIdentifier("record.keep")
            Text("Hanzi remembers opened and finished readings so you can pick up where you left off. Turn this on to keep your choices, active time, hints, and retries here. You can turn it off without losing past results.")
                .font(.footnote).foregroundStyle(Color.secondaryInk)
            if !record.attempts.isEmpty {
                VStack(alignment: .leading, spacing: 11) {
                    if firsts.isEmpty {
                        Text("Practice only").font(.book(22))
                        Text("You read ahead or returned to a familiar line. Try a new reading to track your first try.")
                            .font(.footnote).foregroundStyle(Color.secondaryInk)
                    } else {
                        Text("\(unaided) of \(firsts.count) on the first try without help").font(.book(22))
                        Text("The total includes skipped and revealed answers. Rereads and early practice stay out of the count.")
                            .font(.footnote).foregroundStyle(Color.secondaryInk)
                    }
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.jade.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                DisclosureGroup(record.attempts.count == 1 ? "Inspect this attempt" : "Inspect \(record.attempts.count) attempts", isExpanded: $expand) {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(record.attempts.reversed()) { attempt in
                            if let scene = ReadingRoom.passage(attempt.passage) {
                                AttemptDetails(attempt: attempt, scene: scene)
                                Rule()
                            }
                        }
                    }.padding(.top, 12)
                }.tint(.jade)
            }
            let pending = record.unfinished.values.filter { ReadingRoom.passage($0.passage)?.heldOut != true }
            if !pending.isEmpty {
                LabelLine("In progress")
                ForEach(pending.sorted { $0.date > $1.date }) { attempt in
                    if let scene = ReadingRoom.passage(attempt.passage) {
                        let detail = record.keepingAttempts
                            ? "\(attempt.seconds)s · \(attempt.choices.count) choices"
                            : "Start again without keeping answers"
                        BookLink(title: scene.title, detail: detail, icon: "pause.circle", destination: .passage(scene.id))
                    }
                }
            }
            Rule()
            BookLink(title: "Personal comparison", detail: record.pilot == nil
                     ? "Try cards and short scenes. Check new lines in a week, then in four."
                     : "Continue practice or see your results.", icon: "chart.bar.xaxis", destination: .comparison)
                .accessibilityIdentifier("record.compare")
            if record.keepingAttempts || record.pilot != nil || !record.attempts.isEmpty || !record.unfinished.isEmpty {
                Button("Delete results", role: .destructive) { erase = true }.frame(minHeight: 44)
                    .accessibilityIdentifier("record.delete")
            }
            Text("Results stay on this device and out of notebook exports. This record is separate from your card schedule.")
                .font(.footnote).foregroundStyle(Color.secondaryInk)
        }
        .alert("Delete all reading results?", isPresented: $erase) {
            Button("Delete results", role: .destructive) { model.updateLocal { $0.progress.forgetResults() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This ends any comparison, removes answers, times, and help use, and stops recording. Reading progress, saved excerpts, and cards stay in place.")
        }
    }
}

struct AttemptDetails: View {
    @Environment(ReaderModel.self) private var model
    let attempt: ReadingAttempt
    let scene: Passage
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(scene.title).font(.headline)
            Text(attempt.date.formatted(date: .abbreviated, time: .shortened))
                .font(.caption).foregroundStyle(Color.secondaryInk)
            Text(attempt.first?.title ?? "In progress").font(.callout.weight(.medium)).foregroundStyle(Color.jade)
            Text(scene.shown(model.order)).font(model.hanFont(20)).fixedSize(horizontal: false, vertical: true)
            if let q = scene.decision {
                Text(q.question)
                let answers = attempt.choices.compactMap { q.choices.indices.contains($0) ? q.choices[$0] : nil }
                if !answers.isEmpty { Text(answers.joined(separator: " → ")) }
                Text("Key · " + q.choices[q.answer]).foregroundStyle(Color.jade)
            }
            if attempt.solved && attempt.choices.count > 1 { Text("Solved on try \(attempt.choices.count)") }
            if attempt.revealed { Text("Answer opened") }
            if attempt.skipped { Text("Skipped") }
            if let seconds = attempt.firstSeconds { Text("\(seconds)s to decide · \(attempt.seconds)s total") }
            else { Text("\(attempt.seconds)s reading") }
            if !attempt.beforeFirst.isEmpty {
                Text("Before choosing · " + attempt.beforeFirst.map(\.title).joined(separator: ", "))
            }
            let later = attempt.help.filter { !attempt.beforeFirst.contains($0) }
            if !later.isEmpty { Text("After choosing · " + later.map(\.title).joined(separator: ", ")) }
            if let review = attempt.previousReview {
                Text("Previous reading grade · " + review.formatted(date: .abbreviated, time: .shortened))
            } else {
                Text("No earlier reading grade for \(scene.focus).")
            }
        }
        .font(.subheadline).foregroundStyle(Color.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
