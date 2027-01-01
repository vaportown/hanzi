import SwiftUI
import HanziKit

struct Stories: View {
    @Environment(ReaderModel.self) private var model
    @State private var parcel = false
    @State private var step = 0
    @State private var text = false
    @State private var answer = false
    @State private var role = false

    private let images = ["Bagged lunch", "Rain cloud", "Umbrella", "Parcel", "Shop", "Umbrella"]
    private let messages = [
        ("At the food stall", "What do you need to remember?", "takeoutbag.and.cup.and.straw"),
        ("A call from Lin", "Tell Lin where you’ll wait.", "cloud.rain"),
        ("Lin calls back", "Confirm the object, the exit, and which side.", "umbrella"),
        ("A delivery", "Say where you’ll go and when.", "shippingbox"),
        ("A second look", "Check where your parcel is.", "storefront"),
        ("A message from Lin", "Who has the parcel? Explain your shopping.", "umbrella")
    ]

    private func move(_ to: Int) {
        model.stopSpeaking()
        text = false
        answer = false
        step = to
    }

    var body: some View {
        Page(gap: 18) {
            TopBar("Follow a story") {}
        } content: {
            Picker("Story", selection: $parcel) {
                Text("Rain at lunch").tag(false)
                Text("The parcel").tag(true)
            }.pickerStyle(.segmented)
            Toggle("Switch roles", isOn: $role).tint(.jade)
            if step < 3 {
                let id = (parcel ? 3 : 0) + step
                let message = messages[id]
                if let lines = Taiwan.stories[id], lines.count == 2 {
                    let heard = lines[role ? 1 : 0]
                    let reply = lines[role ? 0 : 1]
                    VStack(alignment: .leading, spacing: 12) {
                        LabelLine("Message \(step + 1) of 3", tint: .jade)
                        Text(message.0).font(.book(29))
                        Text(role ? "What might the other speaker have said first?" : message.1)
                        SpeakLine(line: heard, label: "Play message", other: !role)
                        if text || answer {
                            PhrasePanel(line: heard, pronunciation: answer, translation: answer, speaker: false)
                        } else {
                            Button("Read the message") { text = true }.tint(.jade).buttonStyle(.bordered)
                        }
                        if answer {
                            Label(role ? "The original message" : "One reply", systemImage: message.2)
                                .font(.headline).foregroundStyle(Color.jade)
                            PhrasePanel(line: reply, other: role)
                            Button(step == 2 ? "Tell the story" : "Next message") { move(step + 1) }
                                .buttonStyle(ReadingAction(fill: .jade))
                        } else {
                            Button("Compare after speaking") { answer = true; model.stopSpeaking() }
                                .buttonStyle(ReadingAction(fill: .jade))
                                .accessibilityIdentifier("story.reveal").walk("story.reveal") { answer = true }
                        }
                    }.id(id)
                }
            } else {
                LabelLine("From memory", tint: .jade)
                Text("Tell the story in three sentences").font(.book(27))
                HStack {
                    ForEach(0..<3, id: \.self) { i in
                        if i > 0 { Image(systemName: "arrow.right").foregroundStyle(Color.secondaryInk) }
                        let message = messages[i + (parcel ? 3 : 0)]
                        Image(systemName: message.2).font(.title)
                            .frame(maxWidth: .infinity, minHeight: 66)
                            .background(Color.wash, in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(Color.jade)
                            .accessibilityLabel(message.0 + ", " + images[i + (parcel ? 3 : 0)])
                    }
                }
                Text(parcel ? "Explain the mistake to Lin. Change the floor or the number of umbrellas." :
                        "Why did the meeting point change? Try a different lunch and a different exit.")
                Button(parcel ? "Back to lunch" : "Follow the parcel") { parcel.toggle() }
                    .buttonStyle(ReadingAction(fill: .jade))
            }
            if step > 0 {
                Button("Previous message") { move(step - 1) }.frame(minHeight: 44).foregroundStyle(Color.jade)
            }
        }
        .onChange(of: parcel) { move(0) }
        .onChange(of: role) { move(step) }
        .onDisappear { model.stopSpeaking() }
    }
}
