import SwiftUI
import HanziKit

struct ChartLink: View {
    let personal: Bool
    let key: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: personal ? "bookmark" : "map")
                Text(personal ? "My words" : "Landmarks").lineLimit(1).minimumScaleFactor(0.7)
            }.font(.subheadline.weight(.medium))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .foregroundStyle(Color.jade).padding(.horizontal, 9).padding(.vertical, 6)
                .background(Color.jade.opacity(0.08), in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier(key).walk(key, action)
    }
}

/// The same grid as the panning map. Neither a tap on a pin nor a tap
/// on the field opens a reading or changes the notebook.
struct AtlasChart: View {
    @Environment(ReaderModel.self) private var model
    @State private var personal = false
    let center: String
    let close: () -> Void
    let visit: (String) -> Void

    var body: some View {
        let library = model.library
        let guide = library.landmarks
        let seen = model.notebook.seen.filter { guide.index(of: $0) != nil }
        let hasWords = !seen.isEmpty || model.notebook.saved.contains { guide.index(of: $0) != nil }
        let stops = personal ? guide.personalStops(in: model.notebook) :
            guide.stops.filter { library.picture(for: $0)?.drawable == true }
        VStack(spacing: 0) {
            TopBar(personal ? "My words" : "Landmarks", back: close) {
                if hasWords {
                    ChartLink(personal: !personal, key: "chart.words") { personal.toggle() }
                }
            }
            .walk("chart.close", close)
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 8) {
                        ViewThatFits(in: .horizontal) {
                            Text(personal ? "Saved words get a spot first, then recent reads." :
                                 "Tap a picture or a dot to explore from there.")
                            Text(personal ? "Saved and recent words." : "Tap a picture or dot.")
                        }
                        .font(.subheadline).foregroundStyle(Color.secondaryInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .fixedSize(horizontal: false, vertical: true)

                        plot(library: library, seen: seen, stops: stops)
                            .frame(minHeight: 376)
                        legend(seen: seen.count).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 6)
                    .frame(minHeight: geometry.size.height)
                }.scrollBounceBehavior(.basedOnSize)
            }
        }
        .background(Color.paper)
    }

    private func legend(seen: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                location
                Spacer(minLength: 12)
                progress(seen)
            }
            VStack(alignment: .leading, spacing: 6) {
                location
                progress(seen)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20).padding(.bottom, 6)
    }

    private var location: some View {
        Button { visit(center) } label: {
            HStack(spacing: 7) {
                Image(systemName: "scope").foregroundStyle(Color.vermilion)
                Text(center).font(.chinese(18))
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel("Find \(center) on the map")
            .accessibilityIdentifier("chart.locate")
            .walk("chart.locate") { visit(center) }
    }

    private func progress(_ seen: Int) -> some View {
        HStack(spacing: 7) {
            Circle().fill(Color.jade).frame(width: 8, height: 8)
            Group {
                if seen == 0 { Text("Open a word to leave a dot") }
                else if seen == 1 { Text("1 word explored") }
                else { Text("\(seen) words explored") }
            }.font(.footnote)
        }.foregroundStyle(Color.jade).accessibilityElement(children: .combine)
    }

    private func plot(library: Library, seen: Set<String>, stops: [String]) -> some View {
        let guide = library.landmarks
        return GeometryReader { geometry in
            // Width and height match the separation guaranteed by AtlasLandmarks.
            let size = geometry.size
            let w = max(44, min(54, (size.width - 52) / 7))
            let h = max(48, min(68, (size.height - 74) * 8 / 49 - 6))
            let field = CGRect(origin: .zero, size: size).insetBy(dx: w / 2 + min(10, max(3, (size.width - 314) / 2)), dy: h / 2 + 3)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    var unread = Path(), read = Path()
                    for key in library.cells where !key.isEmpty {
                        guard let p = guide.point(for: key) else { continue }
                        let point = project(p, in: field)
                        if seen.contains(key) { read.addEllipse(in: dot(point, radius: 2.25)) }
                        else { unread.addEllipse(in: dot(point, radius: 1.18)) }
                    }
                    context.fill(unread, with: .color(.rule))
                    context.fill(read, with: .color(.jade))
                    if let p = guide.point(for: center) {
                        let selected = project(p, in: field)
                        var cross = Path()
                        cross.move(to: CGPoint(x: field.minX, y: selected.y))
                        cross.addLine(to: CGPoint(x: field.maxX, y: selected.y))
                        cross.move(to: CGPoint(x: selected.x, y: field.minY))
                        cross.addLine(to: CGPoint(x: selected.x, y: field.maxY))
                        context.stroke(cross, with: .color(.vermilion.opacity(0.42)),
                                       style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { p in
                    let point = CGPoint(x: (p.x - field.minX) / field.width, y: (p.y - field.minY) / field.height)
                    if let word = guide.word(at: point) { visit(word) }
                }
                .accessibilityHidden(true)

                if let p = guide.point(for: center), !stops.contains(center) {
                    Circle().fill(Color.vermilion).frame(width: 10, height: 10)
                        .overlay { Circle().stroke(Color.paper, lineWidth: 2) }
                        .position(project(p, in: field))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }

                ForEach(stops, id: \.self) { term in
                    if let p = guide.point(for: term) {
                        pin(term, size: CGSize(width: w, height: h), seen: seen.contains(term))
                            .position(project(p, in: field))
                    }
                }
            }
        }
    }

    private func pin(_ term: String, size: CGSize, seen: Bool) -> some View {
        let selected = term == center
        let saved = model.notebook.saved.contains(term)
        let picture = model.library.picture(for: term).flatMap { term.count <= 3 && $0.drawable ? $0 : nil }
        let lines = model.library.items[term]?.atlasLines
        let status = saved ? "Saved. " : seen ? "Explored. " : ""
        return Button { visit(term) } label: {
            VStack(spacing: 2) {
                if let picture {
                    let count = CGFloat(picture.glyphs.count)
                    let band = min(28, size.height - 26)
                    let side = min(count == 1 ? band - 3 : 17, (size.width - 5) / (count * 1.29))
                    PictureStrip(picture: picture, size: side, tint: selected ? .paper : .jade)
                        .frame(height: band)
                }
                Text(lines?.joined(separator: "\n") ?? term).font(.chinese(term.count == 2 ? 17 : 15))
                    .multilineTextAlignment(.center)
                    .lineLimit(lines?.count ?? (picture == nil ? 3 : 1)).minimumScaleFactor(0.46)
            }.dynamicTypeSize(...DynamicTypeSize.xLarge)
                .padding(.horizontal, 2)
                .padding(.top, picture == nil && (seen || saved) ? 9 : 0)
                .frame(width: size.width, height: size.height)
                .foregroundStyle(selected ? Color.paper : Color.ink)
                .background(selected ? Color.vermilion : Color.slip, in: shape)
                .overlay { shape.strokeBorder(selected ? Color.vermilion : Color.rule, lineWidth: 1) }
                .overlay(alignment: .topLeading) {
                    if saved {
                        Image(systemName: "bookmark.fill").font(.system(size: 9))
                            .foregroundStyle(selected ? Color.paper : Color.vermilion)
                            .padding(.leading, 8).offset(y: -1)
                    } else if seen {
                        Circle().fill(selected ? Color.paper : Color.jade)
                            .frame(width: 5, height: 5).padding(.leading, 6).padding(.top, 3)
                    }
                }
                .shadow(color: Color.black.opacity(0.07), radius: 2, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(term + ". " + status + (picture?.label ?? ""))
        .accessibilityHint("Visit this word on the map")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("landmark." + term)
        .walk("landmark." + term) { visit(term) }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 13, style: .continuous) }

    private func project(_ point: CGPoint, in area: CGRect) -> CGPoint {
        CGPoint(x: area.minX + area.width * point.x, y: area.minY + area.height * point.y)
    }

    private func dot(_ p: CGPoint, radius: CGFloat) -> CGRect {
        CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
    }
}
