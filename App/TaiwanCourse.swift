import SwiftUI
import HanziKit
import AmbientKit

struct TaiwanCourse: View {
    @Environment(ReaderModel.self) private var model
    @State private var plan = false
    @State private var retry: PublicQuiz?

    var body: some View {
        Page(gap: 17) {
            TopBar("Taiwan") {
                Tool("character.book.closed", "Scripts and sound", "course.language") { model.route.append(.language) }
                    .walk("course.language") { model.route.append(.language) }
                Tool("bell", "Everyday practice", "course.alerts") { model.route.append(.notificationOptions) }
                    .walk("course.alerts") { model.route.append(.notificationOptions) }
            }
        } content: {
            let record = model.course.everyday
            SessionPicker(record: record)
            PracticeWeek(record: record)
            if let question = model.ambient.lastMiss {
                Button { retry = question } label: {
                    Label("Try a recent question again", systemImage: "arrow.clockwise")
                        .frame(minHeight: 44)
                }.foregroundStyle(Color.jade)
            }
            if model.order == .simplified {
                Button {
                    model.preferences.chooseTaiwan()
                } label: {
                    Label("Put Traditional first and hear Taiwan Mandarin", systemImage: "character.bubble")
                        .font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                        .frame(minHeight: 44)
                }.foregroundStyle(Color.jade).accessibilityIdentifier("course.chooseTaiwan")
            }
            StudyLink(title: "Help me say it", detail: "Large print, English, and optional audio. No history.",
                      symbol: "text.bubble", id: "course.help") { model.route.append(.help) }
            StudyLink(title: "Private lessons", detail: "Open a separate space for care, family, and school.",
                      symbol: "lock", id: "course.private") { model.route.append(.personal) }
            Rule()
            LabelLine("Everyday conversations", tint: .jade)
            TopicTiles(personal: false)
            StudyLink(title: "Follow a story", detail: "A lunch in the rain or a delivery mix-up.",
                      symbol: "books.vertical", id: "course.stories") { model.route.append(.stories) }
            StudyLink(title: "Everyday word bank", detail: "Find a local phrase, save a word, or review what’s due.",
                      symbol: "text.magnifyingglass", id: "course.words") { model.route.append(.wordBank("")) }
            StudyLink(title: "Read a sign", detail: "Choose a photo or type either script.",
                      symbol: "text.viewfinder", id: "course.sign") { model.route.append(.camera) }
            StudyLink(title: "Everyday practice", detail: "Try a notification quiz or add the widget.",
                      symbol: "bell", id: "course.quizzes") { model.route.append(.notificationOptions) }
            Rule()
            DisclosureGroup("A 12-week route", isExpanded: $plan) { WeekPlan() }
                .font(.headline).tint(.jade)
            Text("All scenes are fictional. Dates, prices, routes, and office procedures are examples. Tap a speaker for the installed Taiwan Mandarin voice.")
                .font(.footnote).foregroundStyle(Color.secondaryInk)
        }
        .sheet(item: $retry) { question in
            VStack {
                HStack {
                    Text("Practice again").font(.book(22))
                    Spacer()
                    Tool("xmark", "Close", "retry.close") { retry = nil }
                }.padding(.horizontal, 16).padding(.top, 10)
                EverydayQuiz(quiz: question, traditional: model.ambient.options.traditional,
                             preview: true, replay: true)
            }.background(Color.paper).presentationDetents([.medium, .large])
        }
    }
}

private struct PracticeWeek: View {
    @Environment(ReaderModel.self) private var model
    let record: CourseRecord
    @AppStorage("study.minutesGoal") private var goal = 30
    @State private var expanded = false

    private func quizCount(_ count: Int) -> String {
        count == 1 ? "1 quiz answer" : "\(count) quiz answers"
    }

    var body: some View {
        let week = record.week(answers: record.privateStudy ? [:] : model.ambient.days)
        let minutes = week.reduce(0) { $0 + $1.minutes }
        let answers = week.reduce(0) { $0 + $1.answers }
        let today = week.last?.minutes ?? 0
        let days = week.filter { $0.minutes >= goal }.count
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(week) { day in
                        VStack(spacing: 5) {
                            ZStack(alignment: .bottom) {
                                Capsule().fill(Color.wash)
                                Capsule().fill(Color.jade)
                                    .frame(height: 54 * min(1, CGFloat(day.minutes) / CGFloat(goal)))
                            }.frame(width: 12, height: 54)
                            if !record.privateStudy {
                                Circle().fill(day.answers > 0 ? Color.vermilion : Color.wash)
                                    .frame(width: 8, height: 8)
                            }
                            Text(day.date, format: .dateTime.weekday(.narrow)).font(.caption.bold())
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide)) +
                            ", \(day.minutes) \(day.minutes == 1 ? "minute" : "minutes")" +
                            (record.privateStudy ? "" : ", " + quizCount(day.answers)))
                    }
                }
                Text("\(minutes) min · \(days) of 7 days at goal").font(.headline)
                if !record.privateStudy {
                    Label(quizCount(answers), systemImage: "circle.fill")
                        .font(.subheadline).foregroundStyle(Color.vermilion)
                    Picker("Daily session goal", selection: $goal) {
                        Text("30 min").tag(30)
                        Text("60 min").tag(60)
                    }.pickerStyle(.segmented)
                }
                Text(record.privateStudy ?
                    "Only private sessions count here. Minutes stay in this space." :
                    "Bars show timed minutes from finished everyday sessions. Dots mark days you answered a notification or widget. Private practice stays separate.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }.padding(.vertical, 10)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Today · \(today) of \(goal) min").font(.headline)
                Text("Last seven days").font(.subheadline).foregroundStyle(Color.secondaryInk)
            }.frame(minHeight: 44)
        }.tint(.jade)
    }
}

struct SessionPicker: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let record: CourseRecord
    var topic: Topic?
    @State private var minutes = 30
    @State private var confirmReplacement = false

    private func start() {
        guard let first = record.suggestions(in: topic).first else { return }
        model.route.append(.immersion(minutes, first.id, record.privateStudy))
    }

    var body: some View {
        if let next = record.suggestions(in: topic).first {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    LabelLine(record.due(next.key) == nil ? "Your next conversation" : "Practice again", tint: .jade)
                    Spacer()
                    Text(next.topic.script).font(.custom("Songti TC", size: 24)).foregroundStyle(Color.vermilion)
                }
                Text(next.title).font(.book(26))
                Text(next.situation).font(.subheadline).foregroundStyle(Color.secondaryInk)
                Picker("Session length", selection: $minutes) {
                    ForEach([5, 30, 60], id: \.self) { value in Text("\(value) min").tag(value) }
                }.pickerStyle(.segmented)
                let sample = StudySession(minutes: minutes, scene: next.id)
                let vertical = typeSize >= .xxLarge
                let layout = vertical ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 5))
                layout {
                    ForEach(StudyBlock.allCases, id: \.self) { part in
                        let time = sample.seconds[part.rawValue] / 60
                        let color = part == .respond || part == .listen ? Color.vermilion : Color.jade
                        if vertical {
                            HStack {
                                Circle().fill(color).frame(width: 8, height: 8)
                                Text(part.title)
                                Spacer(minLength: 8)
                                Text("\(time) min").monospacedDigit()
                            }.font(.subheadline).accessibilityElement(children: .combine)
                        } else {
                            VStack(spacing: 5) {
                                Capsule().fill(color).frame(height: 4)
                                Text("\(time)m").font(.subheadline.monospacedDigit().bold())
                                Text(part.title).font(.caption2).foregroundStyle(Color.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }.frame(maxWidth: .infinity)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(part.title), \(time) minutes")
                        }
                    }
                }
                if let session = record.resume, let scene = Taiwan.scene(session.scene, privateStudy: record.privateStudy) {
                    Button {
                        model.route.append(.immersion(0, scene.id, record.privateStudy))
                    } label: {
                        Label("Resume \(session.block.title.lowercased()) · \(scene.title)", systemImage: "play.fill")
                    }.buttonStyle(ReadingAction(fill: .jade)).accessibilityIdentifier("course.resume")
                    .walk("course.resume") { model.route.append(.immersion(0, scene.id, record.privateStudy)) }
                }
                Button {
                    if record.resume == nil { start() } else { confirmReplacement = true }
                } label: {
                    Text(record.resume == nil ? "Start \(minutes) minutes" : "Start a new session")
                }
                .buttonStyle(ReadingAction(fill: record.resume == nil ? .jade : .secondaryInk))
                .accessibilityIdentifier("course.start")
                .walk("course.start") { start() }
            }
            .padding(16).background(Color.slip, in: RoundedRectangle(cornerRadius: 17))
            .alert("Replace the paused session?", isPresented: $confirmReplacement) {
                Button("Cancel", role: .cancel) {}
                Button("Start over", role: .destructive) { start() }
            } message: {
                Text(record.privateStudy && !model.course.saving ?
                     "Ratings last until you close private lessons." : "Completed practice and card ratings stay saved.")
            }
        }
    }
}

struct TopicTiles: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    let personal: Bool

    var body: some View {
        let topics = Topic.allCases.filter { $0.isPrivate == personal && !model.course.record(personal).hidden.contains($0) }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: size.isAccessibilitySize ? 265 : 146), spacing: 12)],
                  alignment: .leading, spacing: 12) {
            ForEach(topics) { topic in
                Button { model.route.append(.topic(topic)) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top) {
                            Text(topic.script).font(.custom("Songti TC", size: 33, relativeTo: .title2))
                                .foregroundStyle(Color.jade)
                            Spacer()
                            Image(systemName: topic.symbol).font(.title3).foregroundStyle(Color.vermilion)
                        }
                        Text(topic.title).font(.headline).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("\(Taiwan.scenes(in: topic).count) scenes · \(Taiwan.terms(in: topic).count) terms")
                            .font(.caption).foregroundStyle(Color.secondaryInk)
                    }.padding(14).frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
                        .background(Color.slip, in: RoundedRectangle(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).stroke(Color.rule, lineWidth: 0.6) }
                }.buttonStyle(.plain).accessibilityIdentifier("course.topic.\(topic.id)")
                    .walk("course.topic.\(topic.id)") { model.route.append(.topic(topic)) }
            }
        }
    }
}

struct PrivateCourse: View {
    @Environment(ReaderModel.self) private var model
    @State private var erase = false
    private var course: CourseState { model.course }

    var body: some View {
        Page(gap: 17) {
            TopBar("Private lessons") {
                Tool("text.bubble", "Help me say it", "private.help") { model.route.append(.help) }
            }
        } content: {
            if !course.opened {
                Label("On this device", systemImage: "lock").foregroundStyle(Color.jade).font(.headline)
                Text("Choose what to keep").font(.book(28))
                Text("Practice appointments, reproductive care, pregnancy, family routines, and school conversations. Choose any topic in any order.")
                Text("These fictional examples teach language. Ask your care team to confirm instructions and arrange qualified interpretation for decisions, consent, or results.")
                    .font(.subheadline).foregroundStyle(Color.secondaryInk)
                Button { course.enter(remember: false) } label: { Text("Practice without history") }
                    .buttonStyle(ReadingAction(fill: .jade)).accessibilityIdentifier("private.transient")
                    .walk("private.transient") { course.enter(remember: false) }
                Text("Your session is discarded when you leave this space. Any saved progress stays untouched.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
                Button { course.enter(remember: true) } label: {
                    Label("Use device-only history", systemImage: "lock.shield")
                }.buttonStyle(.bordered).tint(.jade).accessibilityIdentifier("private.local")
                Text("Optional progress uses a protected file excluded from backup. It stays out of the notebook, iCloud sync, exports, widgets, notifications, and shortcuts.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            } else {
                Label(course.saving ? "Device-only progress" : "No history", systemImage: "lock.fill")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.jade)
                TopicTiles(personal: true)
                SessionPicker(record: course.personal)
                PracticeWeek(record: course.personal)
                let hidden = course.personal.hidden.sorted { $0.id < $1.id }
                if !hidden.isEmpty {
                    DisclosureGroup("Paused topics") {
                        ForEach(hidden) { topic in
                            Button("Resume \(topic.title)") { course.edit(true) { $0.toggle(topic) } }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                    }.tint(.jade)
                }
                Button("Close this session") { course.close(); model.stopSpeaking() }
                    .buttonStyle(.bordered).tint(.jade)
            }
            Rule()
            Button("Delete private history", role: .destructive) { erase = true }
                .frame(minHeight: 44)
        }
        .alert("Delete private history?", isPresented: $erase) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { model.stopSpeaking(); course.erase() }
        } message: { Text("Deletes this device’s private progress, word lists, and paused topics. Your everyday practice stays intact.") }
        .privacySensitive()
    }
}

struct TopicScreen: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let topic: Topic

    var body: some View {
        let state = model.course.record(topic.isPrivate)
        Page(gap: 17) {
            TopBar(topic.title) {}
        } content: {
            Text(topic.script).font(.custom("Songti TC", size: 42, relativeTo: .title))
                .foregroundStyle(Color.jade)
            StudyLink(title: "Word bank", detail: "\(Taiwan.terms(in: topic).count) terms in both scripts",
                      symbol: "character.book.closed", id: "topic.vocabulary") { model.route.append(.vocabulary(topic)) }
            DisclosureGroup("Start a timed session here") {
                SessionPicker(record: state, topic: topic).padding(.top, 12)
            }.tint(.jade)
            LabelLine("You start, they reply", tint: .jade)
            ForEach(Taiwan.scenes(in: topic)) { scene in
                let due = state.due(scene.key)
                let detail = due.map { $0 <= Date() ? "Due for practice" : "Next review " + $0.formatted(date: .abbreviated, time: .shortened) }
                StudyLink(title: scene.title, detail: detail ?? scene.situation,
                          symbol: due != nil ? "clock.arrow.circlepath" : "bubble.left.and.bubble.right",
                          id: "scene.\(scene.id)") { model.route.append(.conversation(scene.id, topic.isPrivate)) }
                Rule()
            }
            if topic.isPrivate {
                Text("Fictional practice. Ask the office or care team to confirm details.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
                Button("Pause this topic") {
                    if model.course.edit(true, { $0.toggle(topic) }) { dismiss() }
                }.buttonStyle(.bordered).tint(.jade)
            }
        }
    }
}

private struct WeekPlan: View {
    private let stages = [
        ("First two days", "Confirm a time, ask for slower speech, and get an address in writing."),
        ("Weeks 1 and 2", "Follow a changed exit, order two meals, and correct the order."),
        ("Weeks 3 and 4", "Ask which desk, document, and fee the speaker means. Read back the next appointment."),
        ("Weeks 5 and 6", "Ask for the full name of a test, who it concerns, and what its limits are."),
        ("Weeks 7 and 8", "Compare check-in and exam times. Ask someone to explain directly to the patient."),
        ("Weeks 9 and 10", "Practice a childcare handoff. Tell a picture-book story in three sentences."),
        ("Weeks 11 and 12", "Read a teacher’s note, check the pickup gate, and ask for a meeting.")
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(stages, id: \.0) { stage in
                VStack(alignment: .leading, spacing: 4) {
                    Text(stage.0).font(.subheadline.bold()).foregroundStyle(Color.jade)
                    Text(stage.1).font(.body)
                }
            }
            Text("Move any topic to today or skip it. Keep one session each week for an outing or a story.")
                .font(.footnote).foregroundStyle(Color.secondaryInk)
        }.padding(.top, 12)
    }
}
