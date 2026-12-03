import Foundation

/// How VOX Factory spells and treats note syllables: a port of vf_syllable.js, plus the Korean jamo tables of
/// svp2vfp.py. Written for interoperability from observing the app's behaviour; not affiliated with the app's maker.
/// The JavaScript works on UTF-16 code units, and so does this port.
public enum Syllables {
    typealias U = [UInt16]
    static func u(_ s: String) -> U { Array(s.utf16) }
    static func s(_ u: U) -> String { String(decoding: u, as: UTF16.self) }

    // ---------------------------------------------------------------- syllable model
    static let CONSONANTS: Set<U> = Set(["m", "b", "p", "pp", "v", "f", "dh", "th", "n", "r", "rr", "l", "d", "t", "tt", "s",
                                         "ss", "z", "cc", "sh", "zh", "j", "ch", "sr", "zr", "cr", "y", "ng", "g", "k", "kk",
                                         "x", "h", "w", "'"].map(u))
    static let VOWELS: Set<U> = Set(["a", "ae", "ah", "ao", "e", "eo", "o", "i", "ih", "u", "uh", "eu", "ue"].map(u))
    static let VOWEL_PAIRS: [UInt16: U] = [0x61: u("eo"), 0x65: u("ou"), 0x6F: u("e"), 0x75: u("e")]
    static let H: UInt16 = 0x68, R: UInt16 = 0x72, N: UInt16 = 0x6E, G: UInt16 = 0x67
    static let SZC: Set<UInt16> = [0x73, 0x7A, 0x63]

    /// cut a spelling into symbols, longest match first: doubled letter, "?h", "sr/zr/cr", "ng", vowel pair
    static func symbols(_ text: U) -> [U] {
        var out: [U] = []
        var i = 0
        while i < text.count {
            let c = text[i]
            guard i + 1 < text.count else { out.append([c]); i += 1; continue }
            let n = text[i + 1]
            if n == c || n == H || (SZC.contains(c) && n == R) || (c == N && n == G)
                || (VOWEL_PAIRS[c]?.contains(n) ?? false) {
                out.append([c, n]); i += 2
            } else {
                out.append([c]); i += 1
            }
        }
        return out
    }

    struct Syllable {
        var onset: [U] = [], nucleus: [U] = [], coda: [U] = []
        init() {}
        init(_ text: String) { self.init(units: u(text)) }
        init(units: U) {
            for sym in symbols(units) {
                if CONSONANTS.contains(sym) && nucleus.isEmpty { onset.append(sym) }
                else if VOWELS.contains(sym) { nucleus.append(sym) }
                else if CONSONANTS.contains(sym) { coda.append(sym) }
                // anything else is not a VOX Factory symbol and is left out
            }
        }
        static func of(_ o: [U], _ n: [U], _ c: [U]) -> Syllable { var x = Syllable(); x.onset = o; x.nucleus = n; x.coda = c; return x }
        var string: String { s((onset + nucleus + coda).flatMap { $0 }) }
        /// split over `parts` notes: the first keeps the onset and the first vowel, the last gets every vowel and the
        /// coda, the ones in between hold the first vowel ("man" in 2 -> "ma" + "an", "kyo" in 3 -> "kyo" "o" "o")
        func split(_ parts: Int) -> [Syllable] {
            let first = nucleus.isEmpty ? [] : [nucleus[0]]
            return (0..<parts).map { k in
                if k == 0 { return .of(onset, first, []) }
                if k == parts - 1 { return .of([], nucleus, coda) }
                return .of([], first, [])
            }
        }
    }

    // ---------------------------------------------------------------- Japanese
    /// small kana stay with the kana before them (きょ, かっ ...)
    static let SMALL: Set<UInt32> = Set("ぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮʔ".unicodeScalars.map(\.value))
    static func moras(_ text: String) -> [String] {
        var out: [String] = []
        for c in text.unicodeScalars {
            if SMALL.contains(c.value) && !out.isEmpty { out[out.count - 1].unicodeScalars.append(c) }
            else { out.append(String(c)) }
        }
        return out
    }

    /// respelling applied to the romaji, in order: (from, to, all occurrences?)
    static let JA_RULES: [(String, String, Bool)] = [
        ("ei", "i", true), ("ey", "y", true), ("ou", "u", true), ("ou", "u", true),
        ("ua", "a", true), ("ue", "e", true), ("ui", "i", true), ("uo", "o", true), ("uu", "u", false),
        ("fy", "f", true), ("vy", "v", true),
        ("ʔ/k", "k/k", true), ("ʔ/t", "t/t", true), ("ʔ/p", "p/p", true),          // small tsu doubles the next consonant
        ("u", "eu", true),
        ("ɴ/k", "ng/k", true), ("ɴ/g", "ng/g", true),                               // ん assimilates to the next consonant
        ("ɴ/t", "n/t", true), ("ɴ/d", "n/d", true), ("ɴ/s", "n/s", true), ("ɴ/z", "n/z", true), ("ɴ/n", "n/n", true),
        ("ɴ/r", "n/r", true), ("ɴ/p", "m/p", true), ("ɴ/b", "m/b", true), ("ɴ/m", "m/m", true), ("ɴ", "ng", true),
    ]

    /// String.prototype.replace / replaceAll with a string pattern, on code units
    static func replace(_ text: U, _ from: U, _ to: U, all: Bool) -> U {
        guard !from.isEmpty, text.count >= from.count else { return text }
        var out: U = []
        var i = 0
        var done = false
        while i < text.count {
            if !done, i + from.count <= text.count, text[i..<i + from.count].elementsEqual(from) {
                out += to; i += from.count
                if !all { done = true }
            } else {
                out.append(text[i]); i += 1
            }
        }
        return out
    }
    static func replaceAll(_ text: String, _ from: String, _ to: String) -> String { s(replace(u(text), u(from), u(to), all: true)) }

    /// Japanese lyric -> VOX Factory syllable spelling (wanakana romaji + the app's respelling rules)
    public static func japanese(_ word: String) -> (names: [String], syl: [String]) {
        if word == "-" { return (["-"], ["-"]) }
        let names = moras(replaceAll(replaceAll(word, "ー", "-"), "＋", "+"))
        var marked = word
        for (a, b) in [("っ", "ʔ"), ("ッ", "ʔ"), ("ん", "ɴ"), ("ン", "ɴ")] { marked = replaceAll(marked, a, b) }
        var r = Wanakana.toRomaji(u(moras(marked).joined(separator: "/")))
        for (from, to, all) in JA_RULES { r = replace(r, u(from), u(to), all: all) }
        let parts = r.split(separator: 0x2F, omittingEmptySubsequences: false).map { Syllable(units: Array($0)).string }
        return (names, parts)
    }

    // ---------------------------------------------------------------- hold notes
    public struct Item {
        public var name: String, syllable: String, ons = 0
        public init(name: String, syllable: String) { self.name = name; self.syllable = syllable }
    }

    /// hold notes ("-") take the second half of the previous syllable, as the app does when a note is slurred;
    /// `ons` is the onset length the app uses when it checks how close two notes may start
    public static func finalize(_ items: inout [Item]) {
        for i in items.indices where items[i].name == "-" {
            if i == 0 || items[i - 1].syllable.isEmpty { items[i].syllable = ""; continue }
            let parts = Syllable(items[i - 1].syllable).split(2)
            items[i - 1].syllable = parts[0].string
            items[i].syllable = parts[1].string
        }
        for i in items.indices { items[i].ons = Syllable(items[i].syllable).onset.count }
    }

    // ---------------------------------------------------------------- Korean (onset + vowel + neutralised coda)
    static let ONS = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ").map(String.init)
    static let NUC = ["ㅏ", "ㅐ", "ㅑ", "ㅒ", "ㅓ", "ㅔ", "ㅕ", "ㅖ", "ㅗ", "ㅘ", "ㅙ", "ㅚ", "ㅛ", "ㅜ", "ㅝ", "ㅞ", "ㅟ", "ㅠ", "ㅡ", "ㅢ", "ㅣ"]
    static let COD = ["", "ㅋ", "ㅋ", "ㅋ", "ㄴ", "ㄴ", "ㄴ", "ㅌ", "ㄹ", "ㄹ", "ㄹ", "ㄹ", "ㄹ", "ㄹ", "ㄹ", "ㄹ", "ㅁ", "ㅍ", "ㅍ", "ㅌ",
                      "ㅌ", "ㅇ", "ㅌ", "ㅌ", "ㅋ", "ㅌ", "ㅍ", "ㅌ"]
    static let D0: [String: String] = [
        "ㄱ": "g", "ㄲ": "kk", "ㄴ": "n", "ㄷ": "d", "ㄸ": "tt", "ㄹ": "r", "ㅁ": "m", "ㅂ": "b", "ㅃ": "pp", "ㅅ": "s", "ㅆ": "ss",
        "ㅇ": "ng", "ㅈ": "j", "ㅉ": "cc", "ㅊ": "ch", "ㅋ": "k", "ㅌ": "t", "ㅍ": "p", "ㅎ": "h", "ㅏ": "a", "ㅐ": "ae",
        "ㅑ": "ya", "ㅒ": "yae", "ㅓ": "ah", "ㅔ": "e", "ㅕ": "yah", "ㅖ": "ye", "ㅗ": "o", "ㅘ": "wa", "ㅙ": "wae", "ㅚ": "we",
        "ㅛ": "yo", "ㅜ": "u", "ㅝ": "wah", "ㅞ": "we", "ㅟ": "wi", "ㅠ": "yu", "ㅡ": "eu", "ㅢ": "eui", "ㅣ": "i"]

    public static func isHangul(_ c: Unicode.Scalar) -> Bool { (0xAC00...0xD7A3).contains(c.value) }
    public static func isKana(_ c: Unicode.Scalar) -> Bool { (0x3040...0x30FF).contains(c.value) }

    public static func korean(_ ch: Unicode.Scalar) -> String {
        let i = Int(ch.value) - 0xAC00
        let s = i / 588, o = (i % 588) / 28, a = i % 28
        var ons = D0[ONS[s]]!; if ons == "ng" { ons = "" }
        var cod = D0[COD[a]] ?? ""; if cod == "r" { cod = "l" }
        return ons + D0[NUC[o]]! + cod
    }
}
