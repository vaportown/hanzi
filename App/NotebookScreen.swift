import SwiftUI
import HanziKit

struct NotebookScreen: View {
    @Environment(ReaderModel.self) private var model
    @AppStorage("pace") private var pace = 8
    @AppStorage("cards.everyday") private var everyday = true
    @State private var showPace = false
    @State private var showSkills = false
    @State private var allSaved = false
    @State private var allRecent = false

    var body: some View {
        let book = model.notebook
        let library = model.library
        let encountered = library.characters.filter(book.seen.contains).count
        let saved = library.order.filter(book.saved.contains)
        let recent = book.recent(limit: allRecent ? library.order.count : 7, in: library)
        Page {
            TopBar("Notebook", root: true) {
                SearchTool()
                Tool("gearshape", "Settings and account", "settings") { model.route.append(.settings) }
            }
        } content: {
            TimelineView(.periodic(from: .now, by: 60)) { clock in
                let options = CardPreferences.current.options()
                let due = book.due(at: clock.date, in: library).filter { options.includes($0, saved: book.saved) }
                let today = book.today(at: clock.date)
                VStack(alignment: .leading, spacing: 19) {
                    progress(count: encountered, today: today)
                    skillProgress
                    if !due.isEmpty {
                        LabelLine("\(due.count) ready to revisit", tint: .vermilion)
                        WordList(terms: Array(due.prefix(6)), mode: .hanzi, practice: true)
                    } else if let next = (everyday ? Deck.everydayCharacters : library.characters).first(where: { library.items[$0] != nil && !book.seen.contains($0) }) {
                        VStack(alignment: .leading, spacing: 6) {
                            LabelLine(everyday ? "Next in everyday basics" : "Next on the walk", tint: .jade)
                            Button {
                                model.open(next, within: everyday ? nil : library.uses[next]?.first)
                            } label: {
                                HStack(spacing: 14) {
                                    Text(model.spelling(next)).font(model.hanFont(42))
                                    if let place = library.placeFor[next] {
                                        Text(library.places[place].title).font(.book(20))
                                    } else { Text("Four-character expressions").font(.book(20)) }
                                    Spacer()
                                    Image(systemName: "arrow.right")
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("notebook.continue")
                        }
                    }
                    if book.reviewed == 0 {
                        Text("Open Cards for today’s flashcards, or choose “Practice this later” on a reading.")
                            .font(.subheadline).foregroundStyle(Color.secondaryInk)
                    } else if due.isEmpty {
                        Text("Nothing due yet. \(book.reviewed) in practice.").font(.subheadline).foregroundStyle(Color.secondaryInk)
                    }
                }
            }
            Rule()
            VStack(alignment: .leading, spacing: 9) {
                LabelLine("Reading on this device", tint: .jade)
                BookLink(title: "Reading record", detail: "\(model.local.progress.completed.count) finished · Optional results",
                         icon: "chart.bar", destination: .readingRecord).accessibilityIdentifier("notebook.record")
                BookLink(title: "Your excerpts", detail: "Saved from a photo or pasted text.", icon: "doc.text",
                         destination: .clippings).accessibilityIdentifier("notebook.clips")
            }
            if !library.stamps.isEmpty {
                Rule()
                AlbumLink()
            }
            Rule()
            VStack(alignment: .leading, spacing: 10) {
                Label("Saved", systemImage: "bookmark.fill").font(.book(21))
                if saved.isEmpty {
                    Text("Tap the bookmark on a dish, a sign or a character to keep it here.")
                        .font(.subheadline).foregroundStyle(Color.secondaryInk)
                } else {
                    WordList(terms: allSaved ? saved : Array(saved.prefix(6)))
                    if saved.count > 6 {
                        Button(allSaved ? "Show fewer" : "All \(saved.count) saved") { allSaved.toggle() }
                            .frame(minHeight: 44)
                    }
                }
            }
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recently read").font(.book(21))
                    WordList(terms: Array(recent.prefix(allRecent ? recent.count : 6)))
                    if recent.count > 6 {
                        Button(allRecent ? "Show fewer" : "See all recent") { allRecent.toggle() }.frame(minHeight: 44)
                    }
                }
            }
        }
    }

    private var skillProgress: some View {
        let traditional = model.preferences.writeTraditional && model.library.supportsForms
        let script = traditional ? "Traditional" : "Simplified"
        return DisclosureGroup(isExpanded: $showSkills) {
            let progress = CharacterProgress(model.notebook, in: model.library, traditional: traditional)
            VStack(alignment: .leading, spacing: 10) {
                status("Reading", progress.reading)
                status("Writing · " + script, progress.writing)
                Text(progress.both == 1 ? "1 character in review for both skills." :
                        "\(progress.both) characters in review for both skills.")
                    .font(.subheadline.weight(.semibold))
                if progress.readingOnly > 0 {
                    let gap = progress.readingOnly
                    Text("\(gap) \(gap == 1 ? "character is" : "characters are") further along in reading. Try Write from memory in Cards.")
                        .font(.subheadline)
                }
                Text("A character moves into review after its learning steps. Writing counts use your chosen script. Shared shapes count in either script.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
            .padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label("Reading and writing", systemImage: "pencil.line")
                .font(.headline).frame(minHeight: 44)
        }
        .tint(.jade)
        .accessibilityIdentifier("notebook.skills")
        .walk("notebook.skills") { showSkills.toggle() }
    }

    private func status(_ title: String, _ count: CharacterProgress.Counts) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.medium))
            Text("\(count.inReview) in review · \(count.started - count.inReview) learning")
                .font(.subheadline.monospacedDigit()).foregroundStyle(Color.secondaryInk)
            ProgressView(value: Double(count.inReview), total: Double(max(1, count.started)))
                .tint(.jade).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func progress(count: Int, today: Int) -> some View {
        let total = model.library.characters.count
        let daily = max(1, min(100, pace))
        let remaining = (max(total - count, 0) + daily - 1) / daily
        VStack(alignment: .leading, spacing: 13) {
            Button { showPace.toggle() } label: {
                HStack {
                    LabelLine("Exploring", tint: .jade)
                    Spacer()
                    Text("\(daily) a day").font(.subheadline.weight(.medium))
                    Image(systemName: showPace ? "chevron.up" : "chevron.down").font(.caption)
                }.frame(minHeight: 32).foregroundStyle(Color.jade).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("pace")
            Text("\(today) new \(today == 1 ? "character" : "characters") today").font(.book(26))
            ProgressView(value: Double(count), total: Double(total)).tint(.jade)
            Text("\(count) of \(total) characters explored").font(.subheadline).foregroundStyle(Color.secondaryInk)
            if showPace {
                Text("Set a pace for exploring characters. Choose your daily card limit in Cards.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
                HStack {
                    ForEach([5, 8, 12], id: \.self) { amount in
                        Button {
                            pace = amount
                        } label: {
                            Text("\(amount)").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(amount == daily ? Color.paper : Color.jade)
                                .background(amount == daily ? Color.jade : Color.wash, in: Capsule())
                        }.buttonStyle(.plain).accessibilityLabel("\(amount) characters a day")
                            .accessibilityAddTraits(amount == daily ? .isSelected : [])
                    }
                }
                Text(remaining == 0 ? "You’ve explored every character in this edition." :
                        "At this pace, about \(remaining) days to see each character once. Come back to any of them whenever you like.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
        }.padding(17).background(Color.slip, in: RoundedRectangle(cornerRadius: 16))
    }
}
