import SwiftUI
import HanziKit

extension Passage {
    var symbol: String {
        switch format {
        case .message: "message"
        case .receipt: "list.bullet.rectangle"
        case .note: "note.text"
        case .notice: "signpost.right"
        case .board: "rectangle.split.3x1"
        case .story: "bubble.left.and.bubble.right"
        case .shapes: "square.split.2x1"
        case .saying: "quote.bubble"
        }
    }
}

/// A river, an arched bridge and the last train across it. The drawing
/// scales separately from the title to leave space for larger type.
private struct Crossing: View {
    var body: some View {
        Canvas { c, size in
            let k = min(size.width / 125, size.height / 88)
            c.translateBy(x: (size.width - 125 * k) / 2, y: (size.height - 88 * k) / 2)
            c.scaleBy(x: k, y: k)
            func line(_ points: [(CGFloat, CGFloat)], _ color: Color, _ width: CGFloat) {
                var p = Path()
                for (i, xy) in points.enumerated() {
                    let pt = CGPoint(x: xy.0, y: xy.1)
                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
                c.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            c.fill(Path(ellipseIn: CGRect(x: 76, y: 4, width: 26, height: 26)), with: .color(.vermilion))
            var hills = Path()
            hills.move(to: CGPoint(x: 0, y: 48))
            hills.addCurve(to: CGPoint(x: 69, y: 26), control1: CGPoint(x: 42, y: 39), control2: CGPoint(x: 34, y: -7))
            hills.addCurve(to: CGPoint(x: 125, y: 34), control1: CGPoint(x: 91, y: 51), control2: CGPoint(x: 103, y: 8))
            hills.addLine(to: CGPoint(x: 125, y: 54))
            hills.addLine(to: CGPoint(x: 0, y: 54))
            c.fill(hills, with: .color(.jade.opacity(0.14)))
            for x: CGFloat in [7, 45, 83] {
                var arch = Path()
                arch.move(to: CGPoint(x: x, y: 68))
                arch.addCurve(to: CGPoint(x: x + 37, y: 68), control1: CGPoint(x: x + 4, y: 48),
                              control2: CGPoint(x: x + 34, y: 48))
                c.stroke(arch, with: .color(.jade), lineWidth: 2)
            }
            line([(3, 51), (122, 51)], .jade, 2.7)
            for x: CGFloat in [17, 44, 71] {
                c.fill(Path(roundedRect: CGRect(x: x, y: 39, width: 25, height: 10), cornerRadius: 2), with: .color(.jade))
                for dx: CGFloat in [3, 8, 13, 18] { line([(x + dx, 43), (x + dx + 2, 43)], .paper, 2.4) }
            }
            line([(21, 35), (11, 35)], .jade.opacity(0.6), 1.3)
            line([(14, 40), (6, 40)], .jade.opacity(0.6), 1.3)
            line([(3, 69), (31, 69)], .jade, 1.6)
            line([(40, 69), (103, 69)], .jade, 1.6)
            line([(110, 69), (123, 69)], .jade, 1.6)
            line([(22, 74), (52, 74)], .jade.opacity(0.6), 1.4)
            line([(72, 75), (115, 75)], .jade.opacity(0.6), 1.4)
            line([(46, 80), (88, 80)], .jade.opacity(0.4), 1.4)
        }.accessibilityHidden(true)
    }
}

struct ReadingTeaser: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    @AppStorage("reading.topic") private var topic = -1
    @AppStorage("cards.everyday") private var everyday = true
    let now: Date

    var body: some View {
        let progress = model.local.progress
        let next = progress.suggestion(at: now, topic: topic, everyday: everyday)
        VStack(alignment: .leading, spacing: 7) {
            if let next {
                Button { model.route.append(.passage(next.id)) } label: {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 7) {
                            LabelLine(next.chapter, tint: .jade)
                            Text(next.title).font(.book(24)).fixedSize(horizontal: false, vertical: true)
                            if next.id == 101 {
                                Text("我还没到。").font(.custom("HanziBook-Regular", size: 24, relativeTo: .body))
                            } else {
                                Text(next.label).font(.subheadline).foregroundStyle(Color.secondaryInk)
                            }
                        }
                        Spacer(minLength: 0)
                        if !type.isAccessibilitySize {
                            ReadingVignette(for: next).frame(width: type >= .xxxLarge ? 71 : 99, height: 80)
                        }
                    }
                    .padding(.top, 6).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("readings.start")
                .walk("readings.start") { model.route.append(.passage(next.id)) }
            }
            WordFlow(gap: 22, lineGap: 1) {
                if let next {
                    Button { model.route.append(.passage(next.id)) } label: {
                        Label(next.id == progress.current ? "Continue" : "Read this", systemImage: "arrow.right")
                            .frame(minHeight: 44)
                    }.foregroundStyle(Color.vermilion).accessibilityIdentifier("readings.resume")
                }
                Button { model.route.append(.readings) } label: {
                    Label("All readings", systemImage: "books.vertical").frame(minHeight: 44)
                }.foregroundStyle(Color.jade).accessibilityIdentifier("readings.all")
            }.buttonStyle(.plain).font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 17).padding(.vertical, 9)
        .background(Color.jade.opacity(0.065), in: RoundedRectangle(cornerRadius: 17))
    }
}

struct BookLink: View {
    @Environment(ReaderModel.self) private var model
    let title: String
    let detail: String
    let icon: String
    let destination: Destination
    var body: some View {
        Button { model.route.append(destination) } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).foregroundStyle(Color.jade).font(.title3).frame(width: 26)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.book(20))
                    if !detail.isEmpty {
                        Text(detail).font(.footnote).foregroundStyle(Color.secondaryInk)
                    }
                }.fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.secondaryInk)
            }.frame(minHeight: 55).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct OriginalLineLink: View {
    @Environment(ReaderModel.self) private var model
    let key: String
    let source: BookmarkSource

    var body: some View {
        if let scene = ReadingRoom.passage(source.passage) {
            BookLink(title: "Back to the line", detail: scene.title, icon: "bookmark.fill", destination: .source(source, key))
                .accessibilityIdentifier("readings.source")
                .walk("readings.source") { model.route.append(.source(source, key)) }
        }
    }
}

struct ReadingSourceLink: View {
    @Environment(ReaderModel.self) private var model
    let key: String
    var offerNew = false

    var body: some View {
        if let source = model.notebook.source(for: key) {
            OriginalLineLink(key: key, source: source)
        } else if offerNew, let scene = ReadingRoom.link(for: key) {
            BookLink(title: scene.title, detail: "Read in context · " + scene.chapter, icon: scene.symbol,
                     destination: .passage(scene.id))
        }
    }
}

struct ReadingsScreen: View {
    @Environment(ReaderModel.self) private var model
    @AppStorage("reading.topic") private var topic = -1
    @State private var section = 0
    @State private var selected = 0
    @AppStorage("cards.topic") private var cardTopic = -1
    private let sections = ["The way home", "Everyday", "Stories", "Contrasts"]

    var body: some View {
        Page(gap: 16) {
            TopBar("Readings") {
                Tool("text.viewfinder", "Read a sign", "readings.scan") { model.route.append(.camera) }
                Tool("chart.bar", "Reading record", "readings.record") { model.route.append(.readingRecord) }
            }
        } content: {
            let progress = model.local.progress
            WordFlow(gap: 7, lineGap: 5) {
                ForEach(sections.indices, id: \.self) { i in
                    filter(sections[i], active: section == i) { section = i }
                        .accessibilityIdentifier("readings.section.\(i)")
                        .walk("readings.section.\(i)") { section = i }
                }
            }.tactile(.selection, trigger: section)
            if section == 0 {
                ReadingHeading(title: "The way home", drawing: .train)
                Text("Read a message, pick up dinner, and check a note. Try the next set in two days to see what changes.")
                    .foregroundStyle(Color.secondaryInk)
                readingList(ReadingRoom.wayHome)
                LabelLine("Two days later", tint: .jade)
                readingList(ReadingRoom.changes)
            } else if section == 1 {
                Text("Pick a setting").font(.book(27))
                WordFlow(gap: 7, lineGap: 4) {
                    ForEach(ReadingRoom.topics.indices, id: \.self) { i in
                        filter(ReadingRoom.topics[i], active: selected == i) { selected = i; topic = i }
                    }
                }.tactile(.selection, trigger: selected)
                Text("Start with a short line. New versions come back after 3 and 10 days. You can read ahead for practice.")
                    .font(.subheadline).foregroundStyle(Color.secondaryInk)
                Toggle("Start new cards with " + ReadingRoom.topics[selected], isOn: Binding(
                    get: { cardTopic == selected },
                    set: { cardTopic = $0 ? selected : -1 }
                )).font(.subheadline.weight(.medium)).tint(.jade)
                ForEach(ReadingRoom.starters(for: selected)) { scene in
                    Text(scene.title).font(.book(21))
                    readingList(scene.series)
                }
            } else if section == 2 {
                ReadingHeading(title: "Four bowls", drawing: .table)
                Text("One family’s messages, from getting dinner to writing the story. Tap a word to explore it. Read straight through if you like.")
                    .foregroundStyle(Color.secondaryInk)
                readingList(ReadingRoom.stories)
            } else {
                ReadingHeading(title: "Same piece, different word", drawing: .book)
                Text("Find 青 in five characters. Notice what changes on the left, then listen for what changes in the sound.")
                    .foregroundStyle(Color.secondaryInk)
                readingList(ReadingRoom.comparisons.filter { $0.format == .shapes })
                Text("Two ways to finish").font(.book(24))
                Text("Two stories, two judgments. Decide what someone added to the conversation.")
                    .foregroundStyle(Color.secondaryInk)
                readingList(ReadingRoom.comparisons.filter { $0.format == .saying })
            }
            if let next = progress.ready(at: .now).first {
                BookLink(title: "Ready to revisit", detail: next.title, icon: "clock", destination: .passage(next.id))
            }
            Rule()
            BookLink(title: "Your excerpts", detail: "Read something from a photo or clipboard.", icon: "doc.text",
                     destination: .clippings)
            BookLink(title: "Reading record", detail: "Progress, optional results, and a personal comparison.", icon: "chart.bar",
                     destination: .readingRecord)
            Text("Reading a line leaves your card dates alone. Only a grade changes a review date.")
                .font(.footnote).foregroundStyle(Color.secondaryInk)
        }
        .onAppear { if ReadingRoom.topics.indices.contains(topic) { selected = topic } }
    }

    private func filter(_ label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.subheadline.weight(.medium))
                .padding(.horizontal, 12).frame(minHeight: 44)
                .foregroundStyle(active ? Color.paper : Color.ink)
                .background(active ? Color.jade : Color.wash, in: Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }

    private func readingList(_ scenes: [Passage]) -> some View {
        let progress = model.local.progress
        return VStack(spacing: 0) {
            ForEach(scenes) { scene in
                let done = progress.completed[scene.id] != nil
                let number = scenes.firstIndex(of: scene).map { $0 + 1 } ?? 1
                Button { model.route.append(.passage(scene.id)) } label: {
                    HStack(spacing: 13) {
                        ZStack {
                            Circle().fill(done ? Color.jade : Color.wash)
                            if done { Image(systemName: "checkmark").foregroundStyle(Color.paper) }
                            else { Text("\(number)").font(.callout.monospacedDigit()).foregroundStyle(Color.jade) }
                        }.frame(width: 33, height: 33)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(scene.family == nil ? scene.title : scene.label)
                                .font(.headline).multilineTextAlignment(.leading)
                            Text(subtitle(scene)).font(.footnote).foregroundStyle(Color.secondaryInk)
                                .multilineTextAlignment(.leading)
                        }.fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 3)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.secondaryInk)
                    }.padding(.vertical, 13).frame(minHeight: 55).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("readings.\(scene.id)")
                .walk("readings.\(scene.id)") { model.route.append(.passage(scene.id)) }
                Rule()
            }
        }
    }

    private func subtitle(_ scene: Passage) -> String {
        let progress = model.local.progress
        if progress.current == scene.id { return "Continue" }
        if let date = progress.pendingReturn(scene) {
            if date <= .now { return "Ready to revisit" }
            return "Practice early · " + date.formatted(date: .abbreviated, time: .shortened)
        }
        if progress.completed[scene.id] != nil { return "Read again" }
        if let delay = scene.delay {
            return "Practice early · Returns after \(delay) days"
        }
        if scene.story {
            let terms = scene.distinctTerms(in: model.library)
            let visited = terms.intersection(model.notebook.seen).count
            let detail = visited > 0 ? " · \(visited) of \(terms.count) terms opened before" : ""
            return "\(scene.lines.count) messages" + detail
        }
        return scene.family == nil ? scene.label : "Start here"
    }
}

/// Section art stays outside the text. No choice, known-word count, or
/// answer determines what the reader sees in a drawing.
struct ReadingVignette: View {
    enum Drawing { case train, table, book }
    let drawing: Drawing

    init(_ drawing: Drawing) { self.drawing = drawing }

    init(for scene: Passage) {
        switch scene.format {
        case .story, .receipt: drawing = .table
        case .saying, .shapes, .note: drawing = .book
        default: drawing = .train
        }
    }

    var body: some View {
        if drawing == .train {
            Crossing()
        } else {
            Canvas { c, size in
                let k = min(size.width / 125, size.height / 88)
                c.translateBy(x: (size.width - 125 * k) / 2, y: (size.height - 88 * k) / 2)
                c.scaleBy(x: k, y: k)
                func stroke(_ path: Path, _ color: Color = .jade, _ width: CGFloat = 2) {
                    c.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                }
                func line(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat, _ y: CGFloat,
                          _ color: Color = .jade, _ width: CGFloat = 2) {
                    var path = Path()
                    path.move(to: CGPoint(x: a, y: b))
                    path.addLine(to: CGPoint(x: x, y: y))
                    stroke(path, color, width)
                }

                c.fill(Path(ellipseIn: CGRect(x: 14, y: 8, width: 26, height: 26)), with: .color(.vermilion))
                if drawing == .table {
                    c.fill(Path(ellipseIn: CGRect(x: 14, y: 65, width: 98, height: 15)), with: .color(.jade.opacity(0.12)))
                    for dx: CGFloat in [0, 8] { line(73 + dx, 44, 97 + dx, 7, .jade, 2.6) }
                    for dx: CGFloat in [0, 10, 20] {
                        var steam = Path()
                        steam.move(to: CGPoint(x: 47 + dx, y: 31))
                        steam.addCurve(to: CGPoint(x: 47 + dx, y: 13),
                                       control1: CGPoint(x: 55 + dx, y: 23), control2: CGPoint(x: 37 + dx, y: 20))
                        stroke(steam, .jade.opacity(0.65))
                    }
                    var bowl = Path()
                    bowl.move(to: CGPoint(x: 24, y: 42))
                    bowl.addCurve(to: CGPoint(x: 100, y: 42), control1: CGPoint(x: 30, y: 80),
                                  control2: CGPoint(x: 94, y: 80))
                    bowl.closeSubpath()
                    c.fill(bowl, with: .color(.jade))
                    let rim = Path(ellipseIn: CGRect(x: 24, y: 35, width: 76, height: 13))
                    c.fill(rim, with: .color(.slip))
                    stroke(rim)
                    for x: CGFloat in [47, 57, 67, 77] {
                        line(x - 3, 53, x, 57, .paper, 1.5)
                        line(x, 57, x + 3, 53, .paper, 1.5)
                    }
                    line(51, 72, 73, 72, .jade, 3.5)
                } else {
                    for direction: CGFloat in [-1, 1] {
                        var page = Path()
                        page.move(to: CGPoint(x: 63, y: 32))
                        page.addQuadCurve(to: CGPoint(x: 63 + 45 * direction, y: 24),
                                          control: CGPoint(x: 63 + 24 * direction, y: 18))
                        page.addLine(to: CGPoint(x: 63 + 45 * direction, y: 65))
                        page.addQuadCurve(to: CGPoint(x: 63, y: 73), control: CGPoint(x: 63 + 24 * direction, y: 59))
                        page.closeSubpath()
                        c.fill(page, with: .color(.slip))
                        stroke(page)
                        for i: CGFloat in [0, 1, 2, 3] {
                            let x = 63 + direction * (10 + 8 * i)
                            line(x, 37 - 1.5 * i, x, 61 - 3 * i, .jade.opacity(0.53))
                        }
                        line(63 + 50 * direction, 31, 63 + 50 * direction, 70)
                        line(63 + 50 * direction, 70, 63 + 16 * direction, 72)
                    }
                    line(77, 24, 77, 45, .vermilion, 5)
                }
            }.accessibilityHidden(true)
        }
    }
}

struct ReadingHeading: View {
    let title: String
    let drawing: ReadingVignette.Drawing
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(title).font(.book(30)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if !type.isAccessibilitySize { ReadingVignette(drawing).frame(width: 94, height: 73) }
        }
    }
}
