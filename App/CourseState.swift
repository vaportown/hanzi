import SwiftUI
import HanziKit

@MainActor @Observable final class CourseState {
    let directory: URL
    private(set) var everyday = CourseRecord(privateStudy: false)
    private(set) var personal = CourseRecord(privateStudy: true)
    private(set) var saving = false
    private(set) var opened = false
    private(set) var healthy = true
    var notice: String?
    // A disappearing timer may checkpoint after its successor has started.
    // Only the most recently presented timer can save or finish.
    var activeTimer: UUID?

    init(root: URL) {
        directory = root.appendingPathComponent("Course", isDirectory: true)
        do { everyday = try read(personal: false) }
        catch { healthy = false; notice = "Course progress is unavailable. You can practice without saving." }
    }

    private var privateFolder: URL { directory.appendingPathComponent("Local", isDirectory: true) }

    private func read(personal: Bool) throws -> CourseRecord {
        let empty = CourseRecord(privateStudy: personal)
        let record = try DeviceFiles.read(CourseRecord.self, in: personal ? privateFolder : directory,
                                          file: empty.filename) ?? empty
        guard record.privateStudy == personal else { throw NotebookError.unreadable }
        return record
    }

    func enter(remember: Bool) {
        close()
        do {
            if remember { personal = try read(personal: true) }
            saving = remember
            opened = true
        } catch { notice = "Couldn’t read local progress. You can practice without history." }
    }

    func close() {
        saving = false
        personal = CourseRecord(privateStudy: true)
        opened = false
    }

    func erase() {
        close()
        do {
            try FileManager.default.removeItem(at: privateFolder)
        } catch CocoaError.fileNoSuchFile, CocoaError.fileReadNoSuchFile {
            return
        } catch { notice = "Couldn’t erase local practice. Unlock the device and try again." }
    }

    func record(_ isPrivate: Bool) -> CourseRecord { isPrivate ? personal : everyday }

    @discardableResult func submit(_ isPrivate: Bool, _ action: (inout CourseRecord) -> Bool) -> Bool {
        var changed = false
        let saved = edit(isPrivate) { changed = action(&$0) }
        if saved && !changed { notice = "This turn changed. Start a new turn to rate it." }
        return saved && changed
    }

    @discardableResult func edit(_ isPrivate: Bool, _ update: (inout CourseRecord) -> Void) -> Bool {
        guard !isPrivate || opened else { return false }
        var state = record(isPrivate)
        update(&state)
        guard state.privateStudy == isPrivate else { return false }
        do {
            if isPrivate ? saving : healthy {
                try DeviceFiles.write(state, in: isPrivate ? privateFolder : directory, file: state.filename)
            }
            if isPrivate { personal = state } else { everyday = state }
            return true
        } catch { notice = "Couldn’t save this practice. Check storage and try again."; return false }
    }
}

extension Destination {
    var sensitive: Bool {
        switch self {
        case .personal, .help, .clinicHelp: return true
        case .topic(let topic), .vocabulary(let topic): return topic.isPrivate
        case .conversation(_, let personal), .immersion(_, _, let personal): return personal
        default: return false
        }
    }
}

extension ReaderModel {
    var protectedStudy: Bool { route.contains(where: \.sensitive) }

    func play(_ line: MandarinLine, slowly: Bool = false, other: Bool = false) {
        say(line.traditional, slowly: slowly, voice: .taiwan, source: true, secondSpeaker: other)
    }
}

struct StudyLink: View {
    var title: String
    var detail: String
    var symbol: String
    var id: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title3).foregroundStyle(Color.jade)
                    .frame(width: 44, height: 48)
                    .background(Color.jade.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(Color.secondaryInk)
                }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Color.secondaryInk)
            }
            .frame(minHeight: 54).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(id).walk(id, action)
    }
}

struct SpeakLine: View {
    @Environment(ReaderModel.self) private var model
    let line: MandarinLine
    var label = "Hear this line"
    var other = false
    var context: String?
    private func audioLabel(_ title: String) -> String { context.map { title + ", " + $0 } ?? title }
    var body: some View {
        WordFlow(gap: 14) {
            Button { model.play(line, other: other) } label: {
                Label(label, systemImage: "speaker.wave.2.fill").frame(minHeight: 44)
            }
            .accessibilityLabel(audioLabel(label))
            .walk("line.play") { model.play(line, other: other) }
            Button { model.play(line, slowly: true, other: other) } label: {
                Label("Slower", systemImage: "tortoise").frame(minHeight: 44)
            }
            .accessibilityLabel(audioLabel("Slower"))
            Button { model.stopSpeaking() } label: {
                Image(systemName: "stop.fill").frame(minWidth: 44, minHeight: 44)
            }.accessibilityLabel(audioLabel("Stop speaking"))
        }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.jade)
    }
}

struct PhrasePanel: View {
    @Environment(ReaderModel.self) private var model
    let line: MandarinLine
    var heading: String?
    var other = false
    var large = false
    var pronunciation = true
    var translation = true
    var speaker = true
    @State private var comparing = false

    var body: some View {
        let order = large ? ReadingOrder.taiwan : model.preferences.order
        VStack(alignment: .leading, spacing: 9) {
            if let heading { LabelLine(heading, tint: .jade) }
            Text(line.face(order))
                .font(.custom(order.traditional ? "Songti TC" : "Songti SC",
                              size: large ? 37 : 29, relativeTo: .title2)).lineSpacing(4)
                .environment(\.locale, Locale(identifier: order.traditional ? "zh-Hant-TW" : "zh-Hans"))
                .accessibilityIdentifier("line.han")
            if pronunciation {
                if line.traditional != line.simplified {
                    Text(order.traditional ? line.simplified : line.traditional)
                        .font(.title3).foregroundStyle(Color.secondaryInk)
                        .environment(\.locale, Locale(identifier: order.traditional ? "zh-Hans" : "zh-Hant-TW"))
                        .accessibilityLabel((order.traditional ? "Simplified. " : "Traditional. ") +
                                            (order.traditional ? line.simplified : line.traditional))
                }
                Text(line.pinyin).font(.body.weight(.medium)).foregroundStyle(Color.jade)
                if model.preferences.showZhuyin, let zhuyin = line.zhuyin {
                    Text(zhuyin).font(.body).foregroundStyle(Color.secondaryInk)
                }
            }
            if translation { Text(line.english).font(.body).lineSpacing(3) }
            if speaker { SpeakLine(line: line, other: other, context: heading) }
            if pronunciation && !large, let writing = line.writing {
                Button {
                    model.stopSpeaking()
                    comparing = true
                } label: {
                    Label("Explore the characters", systemImage: "pencil.and.scribble")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .foregroundStyle(Color.jade)
                .accessibilityIdentifier("line.shapes")
                .walk("line.shapes") { comparing = true }
                .sheet(isPresented: $comparing) {
                    FormDetail(key: writing.simplified, traditional: writing.traditional,
                               initial: order.traditional ? writing.traditional : writing.simplified,
                               readings: writing.readings)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true).padding(16)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(Color.rule, lineWidth: 0.65) }
    }
}
