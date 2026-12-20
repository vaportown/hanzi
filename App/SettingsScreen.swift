import SwiftUI
import UniformTypeIdentifiers
import HanziKit

private struct NotebookDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw NotebookError.unreadable }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct SettingsScreen: View {
    @Environment(ReaderModel.self) private var model
    @State private var signingIn = false
    @State private var exporting = false
    @State private var importing = false
    @State private var document: NotebookDocument?
    @State private var proposed: Data?
    @State private var checking = false
    @State private var status: String?
    @State private var notice: String?
    @State private var privacy = false
    @State private var licenses = false
    @State private var selected: String?
    @State private var hints = false

    var body: some View {
        Page {
            TopBar("Settings") {}
        } content: {
            row("Hints, lettering, and touch", "paintpalette", "settings.hints") { hints = true }
            Rule()
            SyncSection()
            Rule()
            account
            Rule()
            library
            Rule()
            backup
            Rule()
            about
        }
        .sheet(isPresented: $hints) { HintSettings() }
        .sheet(isPresented: $signingIn) { VaporProfile() }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "Hanzi Notebook") { result in
            document = nil
            switch result {
            case .success: notice = "Saved a copy to Files."
            case .failure: notice = "Couldn’t save the notebook. Check available space in Files."
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let file = try result.get()
                let scoped = file.startAccessingSecurityScopedResource()
                defer { if scoped { file.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                let limit = 24 * 1024 * 1024
                guard let data = try handle.read(upToCount: limit), data.count < limit else {
                    throw NotebookError.invalidBackup
                }
                proposed = data
            } catch {
                notice = "Couldn’t read this file. Choose a Hanzi notebook exported from Settings."
            }
        }
        .alert(model.progressIntact ? "Combine notebooks?" : "Restore this backup?", isPresented: Binding(
            get: { proposed != nil }, set: { if !$0 { proposed = nil } }
        ), presenting: proposed) { data in
            Button(model.progressIntact ? "Combine" : "Restore") {
                do { try model.restore(data); notice = "Notes combined. Duplicate entries were skipped." }
                catch { notice = "Couldn’t import this file. Your notebook is unchanged." }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(model.progressIntact
                 ? "Saved items and reviews will be combined in time order. The most recent bookmark choice wins."
                 : "Your original unreadable file will be kept separately. You can resume saving in the restored notebook.")
        }
        .sheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            if let selected { LicenseText(file: selected) }
        }
    }

    private var account: some View {
        VStack(alignment: .leading, spacing: 11) {
            LabelLine("Notebook", tint: .jade)
            if model.profile == nil {
                Text("Guest notebook").font(.book(23))
                Text("Everything works offline. Sign in with your Vapor email for a separate local notebook.")
                    .font(.subheadline).foregroundStyle(Color.secondaryInk)
                row("Sign in with Vapor", "person.crop.circle", "profile") { signingIn = true }
            } else {
                Text("Vapor notebook").font(.book(23))
                Text("Your notes stay on this device. Sign in again to reopen this notebook.")
                    .font(.subheadline).foregroundStyle(Color.secondaryInk)
                row("Sign out and return to guest", "rectangle.portrait.and.arrow.right", "profile.leave") {
                    do { try model.changeProfile(nil) }
                    catch { model.issue = "Couldn’t switch notebooks. Export a copy before trying again." }
                }
            }
        }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 11) {
            LabelLine("Offline library", tint: .jade)
            Text("Edition \(model.library.edition)").font(.book(23))
            Text("\(model.library.characters.count) characters and \(model.library.cells.filter { !$0.isEmpty }.count) words, phrases and sayings.")
                .font(.subheadline).foregroundStyle(Color.secondaryInk)
            row(checking ? "Checking…" : "Check for updates", "arrow.clockwise", "updates") {
                checking = true
                status = nil
                Task {
                    defer { checking = false }
                    do {
                        guard !ReaderModel.rehearsal else { throw PackError.download }
                        if let library = try await model.shelf.refresh() {
                            model.library = library
                            status = "Edition \(library.edition) is ready to read offline."
                        } else { status = "Your library is up to date." }
                    } catch {
                        status = "Couldn’t update. You can keep reading this edition offline."
                    }
                }
            }.disabled(checking)
            if let status {
                Text(status).font(.subheadline).accessibilityIdentifier("updates.status")
            }
        }
    }

    private var backup: some View {
        VStack(alignment: .leading, spacing: 9) {
            LabelLine("Move your notes", tint: .jade)
            Text("The file contains bookmarks, reading history, stamp progress and review ratings. Keep it somewhere private.")
                .font(.subheadline).foregroundStyle(Color.secondaryInk)
            row("Export to Files", "square.and.arrow.up", "export") {
                do {
                    document = try NotebookDocument(model.notebook.backup())
                    exporting = true
                } catch { notice = "Couldn’t prepare a copy." }
            }.disabled(!model.progressIntact)
            row(model.progressIntact ? "Import a notebook" : "Restore a backup", "square.and.arrow.down", "import") {
                importing = true
            }
            if let notice { Text(notice).font(.subheadline) }
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 14) {
            DisclosureGroup("How to read a page", isExpanded: $privacy) {
                Text("The short note is a memory aid or usage tip. A separate form history or story links to a reference. Sound clues can be centuries old. Some parts are only shapes in today’s writing. Pinyin shows dictionary tones. 一 and 不 can change tone in speech. The iPhone voice may choose a different reading for an isolated character.")
                    .frame(maxWidth: .infinity, alignment: .leading).font(.subheadline)
            }
            Text("Photo recognition runs here. Hanzi saves no photos. With iCloud on, your notebook shares reading history, bookmarks, and review dates across devices. Library updates use GitHub. Sign-in uses vapor.town. Hanzi has no ads or tracking.")
                .font(.subheadline).foregroundStyle(Color.secondaryInk)
            DisclosureGroup("Credits and licenses", isExpanded: $licenses) {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Make Me a Hanzi supplies the stroke outlines and decomposition data. SwiftFSRS schedules practice. CUHK and Taiwan’s Ministry of Education provide historical references. Nearby words use BGE and ShuffleSnap. Hanzi Book is a subset of Noto Serif CJK SC.")
                        .font(.subheadline)
                    ForEach(["MakeMeAHanzi.txt", "ARPHICPL.TXT", "LGPL.txt", "GPL.txt", "FSRS.txt", "HanziBook.txt", "Hanzi.txt"], id: \.self) { file in
                        row(file, "doc.text", "notice." + file) { selected = file }
                    }
                }
            }
            if let url = URL(string: "https://github.com/vaportown/hanzi") {
                Link("Source and reading notes", destination: url)
            }
            Text("Hanzi " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""))
                .font(.caption).foregroundStyle(Color.secondaryInk)
        }.tint(Color.jade)
    }

    private func row(_ name: String, _ symbol: String, _ key: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(name, systemImage: symbol)
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
            }.frame(minHeight: 44).foregroundStyle(Color.jade).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(key)
    }
}

private struct LicenseText: View {
    @Environment(\.dismiss) private var dismiss
    let file: String
    @State private var bodyText = ""
    var body: some View {
        VStack {
            HStack {
                Text(file).font(.headline)
                Spacer()
                Tool("xmark", "Close", "license.close") { dismiss() }
            }
            ScrollView { Text(bodyText).font(.caption).textSelection(.enabled) }
        }.padding().foregroundStyle(Color.ink).background(Color.paper.ignoresSafeArea())
            .task {
                let path = Bundle.main.bundleURL.appendingPathComponent("Library/Notices/" + file)
                bodyText = (try? String(contentsOf: path, encoding: .utf8)) ?? "See the source repository for this license."
            }
    }
}
