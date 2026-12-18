import SwiftUI
import SafariServices
import HanziKit

private struct VerificationPage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let page = SFSafariViewController(url: url)
        page.dismissButtonStyle = .done
        return page
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct VaporProfile: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var challenge: VaporIdentity.Challenge?
    @State private var browser = false
    @State private var attempt = 0
    @State private var copy = false
    @State private var failure: String?
    @State private var confirmed: VaporIdentity.Account?
    let client = VaporIdentity()

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack {
                Seal(size: 36)
                Spacer()
                Tool("xmark", "Cancel", "profile.cancel") { dismiss() }
            }
            Text("A notebook of your own").font(.book(28))
            Text("Use your Vapor email to open a separate notebook on this iPhone. You can move it to another device by exporting a copy.")
            if !model.notebook.marks.isEmpty && confirmed == nil {
                Toggle("Add a copy of my guest notes", isOn: $copy).tint(.jade)
                Text("Your guest notebook will stay on this phone.").font(.footnote).foregroundStyle(Color.secondaryInk)
            }
            if let failure {
                Text(failure).foregroundStyle(Color.vermilion).accessibilityIdentifier("profile.failure")
                Button("Try again") { self.failure = nil; attempt += 1 }
                    .buttonStyle(ReadingAction())
            } else if let confirmed {
                Text("Email verified").font(.headline).foregroundStyle(Color.jade)
                if !confirmed.disconnected {
                    Text("Vapor couldn’t confirm disconnection. Open your Vapor devices and remove “Hanzi on iPhone” if it’s listed.")
                        .font(.footnote)
                }
                Button("Open my notebook") {
                    do {
                        try model.changeProfile(confirmed.id, bringNotes: copy)
                        dismiss()
                    } catch {
                        failure = "Couldn’t open that notebook. Your existing notes are safe."
                        self.confirmed = nil
                    }
                }.buttonStyle(ReadingAction())
            } else if let challenge {
                Text(challenge.code).font(.title.bold().monospaced()).tracking(2)
                Text("Match the code on vapor.town, sign in and approve Hanzi on iPhone. Come back here once you’re done.")
                    .font(.subheadline).foregroundStyle(Color.secondaryInk)
                Button("Continue to Vapor") { browser = true }.buttonStyle(ReadingAction())
                HStack { ProgressView(); Text("Waiting for approval…").font(.footnote) }
            } else {
                ProgressView("Contacting Vapor…")
            }
            Spacer()
        }
        .padding(22).foregroundStyle(Color.ink).background(Color.paper.ignoresSafeArea())
        .sheet(isPresented: $browser) {
            if let challenge { VerificationPage(url: challenge.url).ignoresSafeArea() }
        }
        .task(id: attempt) {
            challenge = nil
            do {
                guard !ReaderModel.rehearsal else { throw VaporIdentity.Problem.unavailable }
                let current = try await client.start()
                challenge = current
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(current.delay))
                    if let account = try await client.poll(current) {
                        try Task.checkCancellation()
                        browser = false
                        confirmed = account
                        return
                    }
                }
            } catch VaporIdentity.Problem.expired {
                browser = false
                failure = "This code has expired. Try again for a new code."
            } catch {
                if !Task.isCancelled {
                    browser = false
                    failure = "Couldn’t reach Vapor. You can keep reading as a guest."
                }
            }
        }
    }
}
