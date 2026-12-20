import SwiftUI
import HanziKit

struct ComparisonScreen: View {
    @Environment(ReaderModel.self) private var model
    @State private var baseline = [Int: ReadingPilot.StartingPoint]()
    @State private var erase = false
    @State private var day = 7
    @State private var expanded = false
    var body: some View {
        Page(gap: 16) {
            TopBar("Personal comparison") {}
        } content: {
            if let pilot = model.local.progress.pilot {
                TimelineView(.periodic(from: .now, by: 15)) { clock in
                    VStack(alignment: .leading, spacing: 16) {
                        active(pilot, now: clock.date)
                    }
                }
                Rule()
                Button("End and delete comparison", role: .destructive) { erase = true }.frame(minHeight: 44)
                    .accessibilityIdentifier("compare.end")
            } else { introduction }
        }
        .onDisappear { model.stopSpeaking() }
        .alert("End and delete this comparison?", isPresented: $erase) {
            Button("Delete", role: .destructive) {
                if model.updateLocal({ $0.progress.endComparison() }) { baseline = [:] }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes practice times, starting levels, and answers. Lines you opened remain marked as seen for future comparisons.")
        }
    }

    @ViewBuilder private var introduction: some View {
        Text("What helps you read a new line?").font(.book(27))
        Text("Try eight pairs of topics. Practice one of each pair on cards, the other on cards and a scene. Each gets up to 90 seconds. Take breaks whenever you like.")
        Text("After 7 and 28 days, try a different line from each topic. Both checks start in print. The first check is also practice.")
        Text("Starting this comparison keeps levels, times, help, choices, and retries here, even when ordinary attempt history is off. You can inspect or delete the results. Your review schedule stays the same.")
            .font(.callout).foregroundStyle(Color.secondaryInk)
        Rule()
        Text("What do you recognize?").font(.book(23))
        Text("Choose what you knew before opening this page. Play a word if you need to check whether you know it by ear.")
            .font(.subheadline).foregroundStyle(Color.secondaryInk)
        ForEach(1...16, id: \.self) { family in
            if let scene = ReadingRoom.series(family).first {
                if !family.isMultiple(of: 2) { LabelLine(ReadingRoom.topic(family), tint: .jade) }
                let stack = AnyLayout(HStackLayout(spacing: 6))
                stack {
                    Tool("speaker.wave.2", "Hear \(scene.focus)", "baseline.sound.\(family)") { model.say(scene.focus) }
                    Text(scene.focus).font(.chinese(22)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Menu {
                        ForEach(ReadingPilot.StartingPoint.allCases, id: \.self) { answer in
                            Button(answer.title) { baseline[family] = answer }
                        }
                    } label: {
                        Label(baseline[family]?.title ?? "Choose", systemImage: "chevron.down")
                            .font(.callout.weight(.medium)).foregroundStyle(Color.jade)
                            .padding(.horizontal, 10).frame(minHeight: 44)
                            .background(Color.wash, in: RoundedRectangle(cornerRadius: 12))
                    }.accessibilityIdentifier("baseline.\(family)")
                }
                Rule()
            }
        }
        let remaining = 16 - baseline.count
        if remaining == 0 {
            Button("Start and keep results on this device") { start() }.buttonStyle(ReadingAction())
                .accessibilityIdentifier("compare.start")
        } else {
            Text("Choose \(remaining) more to start.").foregroundStyle(Color.secondaryInk)
        }
    }

    private func start() {
        guard model.local.progress.pilot == nil, baseline.count == 16 else { return }
        model.stopSpeaking()
        var pilot = ReadingPilot(baseline: baseline)
        for id in model.local.progress.started {
            if let old = ReadingRoom.passage(id) { pilot.markOpened(old) }
        }
        model.updateLocal { $0.progress.pilot = pilot }
    }

    @ViewBuilder private func active(_ pilot: ReadingPilot, now: Date) -> some View {
        let pending = pilot.pending(at: now)
        let finished = pilot.rounds.values.filter { $0.date != nil }.count
        let dates = ReadingRoom.passages.compactMap { p -> Date? in
            guard p.heldOut, pilot.checks[p.id] == nil, let due = pilot.due(p), due > now else { return nil }
            return due
        }
        Text("\(finished) of 16 practiced").font(.book(25))
        ProgressView(value: Double(finished), total: 16).tint(.jade)
        if let check = pending.first {
            let seen = model.local.progress.started.contains(check.id)
            let resume = model.local.progress.unfinished[check.id] != nil
            Text("\(pending.count) \(pending.count == 1 ? "check" : "checks") ready").font(.headline)
            Button { model.route.append(.passage(check.id)) } label: {
                Label("\(resume ? "Resume" : seen ? "Practice" : "Read") · \(check.chapter)", systemImage: "doc.text")
            }.buttonStyle(ReadingAction()).accessibilityIdentifier("compare.check")
        }
        if let next = dates.min() {
            Text("Next check · " + next.formatted(date: .abbreviated, time: .shortened))
                .font(.footnote).foregroundStyle(Color.secondaryInk)
        }
        if let family = pilot.nextTraining {
            let mode = pilot.mode(family)
            let remaining = ReadingPilot.duration - (pilot.rounds[family]?.seconds ?? 0)
            Text(ReadingRoom.topic(family) + " · " + mode.title).font(.headline)
            Button { model.route.append(.training(family)) } label: {
                Label("Practice · \(remaining)s", systemImage: "play")
            }.buttonStyle(ReadingAction()).accessibilityIdentifier("compare.practice")
        }
        Rule()
        Text("New lines").font(.book(24))
        Picker("Check", selection: $day) {
            Text("Day 7").tag(7)
            Text("Day 28").tag(28)
        }.pickerStyle(.segmented)
        forMode(pilot, mode: .cards, now: now)
        forMode(pilot, mode: .scenes, now: now)
        Text("Each answer changes one group’s total by one in eight. A short comparison can suggest what to try next. Different difficulty, time spent, other practice, and chance all matter.")
            .font(.footnote).foregroundStyle(Color.secondaryInk)
        DisclosureGroup("Inspect each topic", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(pilot.order, id: \.self) { family in
                    familyDetails(family, pilot: pilot)
                    Rule()
                }
            }.padding(.top, 12)
        }.tint(.jade)
    }

    @ViewBuilder private func forMode(_ pilot: ReadingPilot, mode: ReadingPilot.Mode, now: Date) -> some View {
        let result = pilot.results(day: day, mode: mode, at: now)
        let training = pilot.rounds.filter { pilot.mode($0.key) == mode }.values
        VStack(alignment: .leading, spacing: 7) {
            LabelLine(mode.title, tint: .jade)
            Text("\(result.independent) / \(result.assigned) unaided").font(.book(23))
            Text("\(result.ready) due · \(result.untried) awaiting a decision")
            if result.attempted > 0 {
                Text("Among attempted lines · \(result.independent) of \(result.attempted) unaided")
            }
            if let seconds = result.average { Text("\(seconds)s on average for those correct decisions.") }
            Text("\(result.helped) right with help · \(result.wrong) missed first · \(result.skipped) skipped")
            Text("\(result.revealed) answers opened · \(result.practice) practice only · \(result.retries) retries")
            Text("\(result.assisted) used help before choosing.")
            Text("Study · \(training.reduce(0) { $0 + $1.seconds })s · \(training.reduce(0) { $0 + $1.showings }) prompts")
                .foregroundStyle(Color.secondaryInk)
        }
        .font(.subheadline).fixedSize(horizontal: false, vertical: true)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.slip, in: RoundedRectangle(cornerRadius: 15))
    }

    @ViewBuilder private func familyDetails(_ family: Int, pilot: ReadingPilot) -> some View {
        if let first = ReadingRoom.series(family).first {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(first.title) · \(first.focus)").font(.headline)
                Text(pilot.mode(family).title + " · " + (pilot.baseline[family]?.title ?? "Unknown"))
                if let round = pilot.rounds[family] {
                    let why = round.stop == .timed ? "Time up" : round.stop == .done ? "Finished early" : "Paused"
                    Text("\(why) · \(round.seconds)s · \(round.showings) prompts")
                    Text("\(round.help) hints · \(round.retries) retries")
                    if pilot.mode(family) == .scenes && round.showings < 2 {
                        Text("No scene shown").foregroundStyle(Color.vermilion)
                    }
                } else { Text("Waiting to start") }
                if pilot.otherPractice.contains(family) {
                    Text("Also opened in Everyday readings.").foregroundStyle(Color.vermilion)
                }
                ForEach(ReadingRoom.passages.filter { $0.heldOut && $0.family == family }) { scene in
                    if let check = pilot.checks[scene.id] {
                        LabelLine(scene.chapter)
                        AttemptDetails(attempt: check, scene: scene)
                    } else if let due = pilot.due(scene) {
                        Text(scene.chapter + " · " + due.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(Color.secondaryInk)
                    }
                }
            }.font(.subheadline).foregroundStyle(Color.ink)
        }
    }
}
