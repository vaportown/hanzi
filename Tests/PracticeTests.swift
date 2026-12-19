import Foundation
import Testing
@testable import HanziKit

/// The transcripts are also the fallback when a photo loses a character.
/// Read the same text readers can copy, including the actual gate numbers.
@Test func readPracticePicturesAsPastedText() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let lib = try Library.bundled(at: root.appendingPathComponent("Library"))
    let file = root.appendingPathComponent("Docs/Practice/README.md")
    let markdown = try String(contentsOf: file, encoding: .utf8)
    let transcripts = markdown.components(separatedBy: "```text\n").dropFirst()
        .compactMap { $0.components(separatedBy: "```").first }
    #expect(transcripts.count == 6)
    let rail = try #require(transcripts.first { $0.contains("检票口变更了") })
    #expect(rail.contains("D213 重庆西 10:32 3B"))
    #expect(rail.contains("D213 2B → 3B"))
    struct Sample: Decodable {
        struct Region: Decodable {
            let label: String
            let spoken: String?
        }
        let id: String
        let regions: [Region]
    }
    let scenes = try JSONDecoder().decode([Sample].self,
        from: Data(contentsOf: root.appendingPathComponent("Docs/Practice/Signs.json")))
    #expect(scenes.count == transcripts.count)
    let departures = try #require(scenes.first { $0.id == "rail" })
    let directions = try #require(scenes.first { $0.id == "airport" })
    #expect(directions.regions.allSatisfy { $0.spoken?.contains("arrow") == true })
    #expect(directions.regions.first { $0.label == "行李提取" }?.spoken?.contains("left arrow") == true)
    for row in departures.regions.suffix(5) {
        let spoken = try #require(row.spoken)
        let reference = row.label == "检票口变更了" ? "D213 2B → 3B" :
            try #require(rail.split(separator: "\n").first { $0.contains(row.label) }).description
        let details = reference.replacingOccurrences(of: "→", with: "to").split(separator: " ")
        #expect(details.count >= 4 && details.allSatisfy { spoken.contains($0) })
    }
    for (scene, text) in zip(scenes, transcripts) {
        let matches = lib.signMatches(lib.segments(in: text))
        let pieces = try scene.regions.map { row in
            let parts = lib.signMatches(lib.segments(in: row.label))
            let match = try #require(parts.first)
            #expect(parts.count == 1 && matches.contains(match), "Unknown label \(row.label) on \(scene.id)")
            #expect([match.key, match.price].compactMap { $0 }.joined(separator: " ") == row.label)
            return match
        }
        let lesson = try #require(SignListening(pieces, library: lib, notebook: Notebook()))
        #expect(Set(lesson.lines.map(\.key)) == Set(pieces.map(\.key).filter { $0.count > 1 }))
    }
    var phrases = Set<String>()
    var prices = [String: String]()
    for text in transcripts {
        let parts = lib.segments(in: text)
        #expect(parts.map(\.text).joined() == text)
        for part in parts where !part.known {
            #expect(!part.text.unicodeScalars.contains { (0x3400...0x9fff).contains($0.value) },
                    "Unrecognized text in \(part.text)")
        }
        for match in lib.signMatches(parts) {
            phrases.insert(match.key)
            if let price = match.price { prices[match.key] = price }
        }
    }
    #expect(prices == ["回锅肉": "28元", "水煮鱼": "38元", "鱼香茄子": "22元",
                      "干锅花菜": "26元", "拍黄瓜": "12元", "蛋花汤": "8元"])
    #expect(phrases.isSuperset(of: ["我想吃你做的菜", "想家了", "我也想你", "暂停营业", "二十四小时营业",
                                  "换乘", "行李提取", "国内出发", "登机口", "重庆西", "检票口变更了"]))
    #expect(Set(lib.families["扌"] ?? []).isSuperset(of: ["拍", "打", "换", "提"]))
    #expect(Set(lib.families["占"] ?? []).isSuperset(of: ["店", "站", "点"]))
}
