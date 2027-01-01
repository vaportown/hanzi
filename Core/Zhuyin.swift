import Foundation

/// Transcribe the curated, syllable-aligned citation reading. This deliberately
/// doesn't infer tones from glyphs, segment sentences or apply tone sandhi.
public enum Zhuyin {
    private static let initials = [
        "b":"ㄅ", "p":"ㄆ", "m":"ㄇ", "f":"ㄈ", "d":"ㄉ", "t":"ㄊ", "n":"ㄋ", "l":"ㄌ",
        "g":"ㄍ", "k":"ㄎ", "h":"ㄏ", "j":"ㄐ", "q":"ㄑ", "x":"ㄒ", "zh":"ㄓ", "ch":"ㄔ", "sh":"ㄕ",
        "r":"ㄖ", "z":"ㄗ", "c":"ㄘ", "s":"ㄙ"
    ]
    private static let finals = [
        "":"", "a":"ㄚ", "o":"ㄛ", "e":"ㄜ", "ê":"ㄝ", "ai":"ㄞ", "ei":"ㄟ", "ao":"ㄠ", "ou":"ㄡ",
        "an":"ㄢ", "en":"ㄣ", "ang":"ㄤ", "eng":"ㄥ", "er":"ㄦ",
        "i":"ㄧ", "ia":"ㄧㄚ", "ie":"ㄧㄝ", "iao":"ㄧㄠ", "iu":"ㄧㄡ", "ian":"ㄧㄢ", "in":"ㄧㄣ",
        "iang":"ㄧㄤ", "ing":"ㄧㄥ", "iong":"ㄩㄥ", "io":"ㄧㄛ",
        "u":"ㄨ", "ua":"ㄨㄚ", "uo":"ㄨㄛ", "uai":"ㄨㄞ", "ui":"ㄨㄟ", "uan":"ㄨㄢ",
        "un":"ㄨㄣ", "uang":"ㄨㄤ", "ueng":"ㄨㄥ", "ong":"ㄨㄥ",
        "ü":"ㄩ", "üe":"ㄩㄝ", "üan":"ㄩㄢ", "ün":"ㄩㄣ"
    ]
    private static let zeroInitial = [
        "yi":"i", "ya":"ia", "yo":"io", "ye":"ie", "yao":"iao", "you":"iu", "yan":"ian",
        "yin":"in", "yang":"iang", "ying":"ing", "yong":"iong",
        "wu":"u", "wa":"ua", "wo":"uo", "wai":"uai", "wei":"ui", "wan":"uan", "wen":"un",
        "wang":"uang", "weng":"ueng", "yu":"ü", "yue":"üe", "yuan":"üan", "yun":"ün"
    ]
    private static let tones: [UInt32: String] = [0x304:"", 0x301:"ˊ", 0x30c:"ˇ", 0x300:"ˋ"]

    public static func syllable(_ input: String) -> String? {
        if input == "r" { return "ㄦ" }
        var mark: String?
        var base = ""
        for unit in input.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
            if let tone = tones[unit.value] { mark = tone }
            else { base.unicodeScalars.append(unit) }
        }
        base = base.precomposedStringWithCanonicalMapping
        var initial = ""
        if let zero = zeroInitial[base] { base = zero }
        else {
            let pair = String(base.prefix(2))
            initial = initials[pair] != nil ? pair : String(base.prefix(1))
            if initials[initial] == nil { initial = "" }
            base = String(base.dropFirst(initial.count))
            if ["zh", "ch", "sh", "r", "z", "c", "s"].contains(initial), base == "i" { base = "" }
            if ["j", "q", "x"].contains(initial), base.hasPrefix("u") { base = "ü" + base.dropFirst() }
        }
        guard let final = finals[base], !initial.isEmpty || !final.isEmpty else { return nil }
        let body = (initials[initial] ?? "") + final
        return mark.map { body + $0 } ?? "˙" + body
    }

    public static func line(_ syllables: String) -> String? {
        var output = [String]()
        for syllable in syllables.split(whereSeparator: \.isWhitespace) {
            guard let result = self.syllable(String(syllable)) else { return nil }
            output.append(result)
        }
        return output.isEmpty ? nil : output.joined(separator: " ")
    }
}
