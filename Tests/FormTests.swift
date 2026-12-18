import CoreText
import Foundation
import Testing
@testable import HanziKit

private let folder = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Library")

/// Include labels, older spellings and even the examples in the English cues.
/// Some extension characters silently fall back to a LastResort placeholder.
@Test func ChineseFormsRender() throws {
    let base = CTFontCreateWithName("PingFangSC-Regular" as CFString, 25, nil)
    var symbols = Set<Unicode.Scalar>()
    for file in ["reader.json", "dictionary.json"] {
        let source = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
        for unit in source.unicodeScalars where unit.properties.isIdeographic || (0x2E80...0x31EF).contains(unit.value) {
            symbols.insert(unit)
        }
    }
    #expect(symbols.contains("饣"))
    for symbol in symbols {
        let text = String(symbol)
        let length = text.utf16.count
        let font = CTFontCreateForString(base, text as CFString, CFRange(location: 0, length: length))
        var glyphs = [CGGlyph](repeating: 0, count: length)
        var input = Array(text.utf16)
        let ok = CTFontGetGlyphsForCharacters(font, &input, &glyphs, length)
        let name = CTFontCopyPostScriptName(font) as String
        #expect(ok && glyphs.contains(where: { $0 != 0 }) && !name.contains("LastResort"),
                "Missing Chinese glyph \(text) with \(name)")
    }
}

/// Sample the actual filled outlines. A stroke may be completely obscured by
/// later strokes, but a selectable part must have some visible ink of its own.
private func canTap(_ partIndex: Int, of brush: Brush) -> Bool {
    let rect = CGRect(x: 0, y: 0, width: 248, height: 248)
    let transform = brush.transform(in: rect)
    for stroke in brush.parts[partIndex].strokes {
        let path = brush.paths[stroke]
        let bounds = path.boundingBoxOfPath
        for row in [6, 3, 9, 1, 11, 4, 8, 2, 10, 5, 7] {
            for col in 1...11 {
                let point = CGPoint(x: bounds.minX + bounds.width * CGFloat(col) / 12,
                                    y: bounds.minY + bounds.height * CGFloat(row) / 12)
                guard path.contains(point) else { continue }
                let tap = point.applying(transform)
                if rect.contains(tap), let hit = brush.hit(at: tap, in: rect, tolerance: 0),
                   brush.partIndex(for: hit) == partIndex { return true }
            }
        }
    }
    return false
}

@Test func everyPartHasReachableInk() throws {
    let library = try Library.bundled(at: folder)
    for key in library.characters {
        let brush = try #require(library.brush(for: key))
        for (index, part) in brush.parts.enumerated() {
            #expect(canTap(index, of: brush), "Couldn’t select \(key) part \(index) with \(part.symbol)")
        }
    }
    #expect(library.forms["兔"]?.parts.last?.strokes == [7])
    #expect(library.forms["州"]?.parts.first?.strokes == [1, 3, 5])
    #expect(library.forms["字"]?.parts.map(\.role) == [.meaning, .sound])
    #expect(library.forms["前"]?.parts.map(\.symbol) == ["䒑", "月", "刂"])
    #expect(library.forms["毛"]?.parts.first?.role == .whole)
    #expect(library.families["昜"]?.contains("场") == true)
    #expect(library.families["昜"]?.contains("汤") == true)
}

@Test func shapesAndHistoriesAreDistinct() throws {
    let library = try Library.bundled(at: folder)
    let covered = library.characters.filter { library.items[$0]?.source != nil && library.items[$0]?.history != nil }
    #expect(covered.count == library.characters.count)
    #expect(covered.count >= 865)
    #expect(library.collections.flatMap(\.terms).filter { library.items[$0]?.history != nil }.count >= 72)
    #expect(library.items["饭"]?.source == "飯")
    #expect(library.items["画蛇添足"]?.source?.hasPrefix("moe") == true)
    #expect(library.forms["茶"]?.parts.first { $0.symbol == "人" }?.role == .shape)
    #expect(library.forms["茶"]?.parts.first { $0.symbol == "艹" }?.role == .meaning)
    #expect(library.forms["课"]?.parts.first { $0.symbol == "果" }?.role == .sound)
}
