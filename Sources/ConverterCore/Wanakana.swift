// Ported from wanakana 5.3.1 (https://github.com/WaniKani/WanaKana), which carries this notice:
//
//   The MIT License (MIT)
//   Copyright (c) 2013 WaniKani Community Github
//
//   Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
//   documentation files (the "Software"), to deal in the Software without restriction, including without limitation
//   the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to
//   permit persons to whom the Software is furnished to do so, subject to the following conditions:
//
//   The above copyright notice and this permission notice shall be included in all copies or substantial portions of
//   the Software.
//
//   THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
//   WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS
//   OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
//   OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
import Foundation

/// Kana -> romaji, a port of `toRomaji` from wanakana 5.3.1 (MIT License, https://github.com/WaniKani/WanaKana)
/// with its default options (Hepburn, long vowel marks converted). Only what vf_syllable.js uses is ported.
/// Like the JavaScript original it works on UTF-16 code units.
enum Wanakana {
    typealias U = [UInt16]

    final class Node {
        var value: U?
        var children: [UInt16: Node] = [:]
        init(_ value: U? = nil) { self.value = value }
        func copy(_ map: (U) -> U) -> Node {
            let n = Node(value.map(map))
            for (k, c) in children { n.children[k] = c.copy(map) }
            return n
        }
    }

    static func u(_ s: String) -> U { Array(s.utf16) }

    static let BASIC_ROMAJI: [(String, String)] = [
        ("あ", "a"), ("い", "i"), ("う", "u"), ("え", "e"), ("お", "o"),
        ("か", "ka"), ("き", "ki"), ("く", "ku"), ("け", "ke"), ("こ", "ko"),
        ("さ", "sa"), ("し", "shi"), ("す", "su"), ("せ", "se"), ("そ", "so"),
        ("た", "ta"), ("ち", "chi"), ("つ", "tsu"), ("て", "te"), ("と", "to"),
        ("な", "na"), ("に", "ni"), ("ぬ", "nu"), ("ね", "ne"), ("の", "no"),
        ("は", "ha"), ("ひ", "hi"), ("ふ", "fu"), ("へ", "he"), ("ほ", "ho"),
        ("ま", "ma"), ("み", "mi"), ("む", "mu"), ("め", "me"), ("も", "mo"),
        ("ら", "ra"), ("り", "ri"), ("る", "ru"), ("れ", "re"), ("ろ", "ro"),
        ("や", "ya"), ("ゆ", "yu"), ("よ", "yo"),
        ("わ", "wa"), ("ゐ", "wi"), ("ゑ", "we"), ("を", "wo"),
        ("ん", "n"),
        ("が", "ga"), ("ぎ", "gi"), ("ぐ", "gu"), ("げ", "ge"), ("ご", "go"),
        ("ざ", "za"), ("じ", "ji"), ("ず", "zu"), ("ぜ", "ze"), ("ぞ", "zo"),
        ("だ", "da"), ("ぢ", "ji"), ("づ", "zu"), ("で", "de"), ("ど", "do"),
        ("ば", "ba"), ("び", "bi"), ("ぶ", "bu"), ("べ", "be"), ("ぼ", "bo"),
        ("ぱ", "pa"), ("ぴ", "pi"), ("ぷ", "pu"), ("ぺ", "pe"), ("ぽ", "po"),
        // in wanakana "ゔぁ" etc. are two-character keys at the top of the tree, which a lookup by one character never
        // reaches: only "ゔ" is live, so they are left out here
        ("ゔ", "vu"),
    ]
    static let SPECIAL_SYMBOLS: [(String, String)] = [
        ("。", "."), ("、", ","), ("：", ":"), ("・", "/"), ("！", "!"), ("？", "?"), ("〜", "~"), ("ー", "-"),
        ("「", "‘"), ("」", "’"), ("『", "“"), ("』", "”"), ("［", "["), ("］", "]"), ("（", "("), ("）", ")"),
        ("｛", "{"), ("｝", "}"), ("　", " "),
    ]
    static let AMBIGUOUS_VOWELS = ["あ", "い", "う", "え", "お", "や", "ゆ", "よ"]
    static let SMALL_Y: [(String, String)] = [("ゃ", "ya"), ("ゅ", "yu"), ("ょ", "yo")]
    static let SMALL_Y_EXTRA: [(String, String)] = [("ぃ", "yi"), ("ぇ", "ye")]
    static let SMALL_AIUEO: [(String, String)] = [("ぁ", "a"), ("ぃ", "i"), ("ぅ", "u"), ("ぇ", "e"), ("ぉ", "o")]
    static let YOON_KANA = ["き", "に", "ひ", "み", "り", "ぎ", "び", "ぴ", "ゔ", "く", "ふ"]
    static let YOON_EXCEPTIONS: [(String, String)] = [("し", "sh"), ("ち", "ch"), ("じ", "j"), ("ぢ", "j")]
    static let SMALL_KANA: [(String, String)] = [("っ", ""), ("ゃ", "ya"), ("ゅ", "yu"), ("ょ", "yo"),
                                                 ("ぁ", "a"), ("ぃ", "i"), ("ぅ", "u"), ("ぇ", "e"), ("ぉ", "o")]
    static let SOKUON_WHITELIST: [Character: String] = ["b": "b", "c": "t", "d": "d", "f": "f", "g": "g", "h": "h",
                                                         "j": "j", "k": "k", "m": "m", "p": "p", "q": "q", "r": "r",
                                                         "s": "s", "t": "t", "v": "v", "w": "w", "x": "x", "z": "z"]

    static let tree: Node = {
        let root = Node()
        func subtree(_ s: String) -> Node {
            var n = root
            for c in u(s) {
                if n.children[c] == nil { n.children[c] = Node() }
                n = n.children[c]!
            }
            return n
        }
        func setTrans(_ s: String, _ t: String) { subtree(s).value = u(t) }
        for (k, v) in BASIC_ROMAJI { root.children[u(k)[0]] = Node(u(v)) }
        for (k, v) in SPECIAL_SYMBOLS { subtree(k).value = u(v) }
        for (k, v) in SMALL_Y + SMALL_AIUEO { setTrans(k, v) }
        for kana in YOON_KANA {
            let first = String(decoding: [subtree(kana).value![0]], as: UTF16.self)
            for (yk, yr) in SMALL_Y { setTrans(kana + yk, first + yr) }
            for (yk, yr) in SMALL_Y_EXTRA { setTrans(kana + yk, first + yr) }
        }
        for (kana, roma) in YOON_EXCEPTIONS {
            for (yk, yr) in SMALL_Y { setTrans(kana + yk, roma + String(yr.dropFirst())) }
            setTrans(kana + "ぃ", roma + "yi")
            setTrans(kana + "ぇ", roma + "e")
        }
        // っ: a copy of the tree so far with the first consonant doubled
        let tsu = Node()
        for (k, c) in root.children {
            tsu.children[k] = c.copy { v in
                guard let f = v.first, f < 128, let d = SOKUON_WHITELIST[Character(UnicodeScalar(UInt8(f)))] else { return v }
                return u(d) + v
            }
        }
        root.children[u("っ")[0]] = tsu
        for (k, v) in SMALL_KANA { setTrans(k, v) }
        for kana in AMBIGUOUS_VOWELS {
            setTrans("ん" + kana, "n'" + String(decoding: subtree(kana).value!, as: UTF16.self))
        }
        return root
    }()

    /// wanakana's applyMapping with convertEnding = true
    static func applyMapping(_ s: U) -> U {
        var out: U = []
        var i = 0
        outer: while i < s.count {
            let first = s[i]
            let start = tree.children[first]
            var value = start?.value ?? [first]
            var children = start?.children ?? [:]
            var j = i + 1
            while true {
                if j == s.count { out += value; break outer }
                if children.isEmpty { out += value; i = j; continue outer }
                guard let sub = children[s[j]] else { out += value; i = j; continue outer }
                value = sub.value ?? (value + [s[j]])
                children = sub.children
                j += 1
            }
        }
        return out
    }

    static let HIRAGANA_START: UInt16 = 0x3041, KATAKANA_START: UInt16 = 0x30A1, KATAKANA_END: UInt16 = 0x30FC
    static let LONG_DASH: UInt16 = 0x30FC, SLASH_DOT: UInt16 = 0x30FB
    static let LONG_VOWELS: [UInt16: String] = [0x61: "あ", 0x69: "い", 0x75: "う", 0x65: "え", 0x6F: "う"]
    static func isKatakana(_ c: UInt16) -> Bool { c >= KATAKANA_START && c <= KATAKANA_END }

    /// katakanaToHiragana(input, toRomaji, { isDestinationRomaji: true, convertLongVowelMark: true })
    static func katakanaToHiragana(_ input: U) -> U {
        var out: U = []
        var previousKana: U = []
        for (index, c) in input.enumerated() {
            if c == SLASH_DOT || (c == LONG_DASH && index < 1) || c == u("ヶ")[0] || c == u("ヵ")[0] {
                out.append(c); continue
            }
            if !previousKana.isEmpty && c == LONG_DASH && index > 0 {
                let romaji = toRomaji(previousKana).suffix(1)
                if isKatakana(input[index - 1]) && romaji == [0x6F] { out += u("お"); continue }
                if let r = romaji.first, let v = LONG_VOWELS[r] { out += u(v) }   // undefined joins as ""
                continue
            }
            if c != LONG_DASH && isKatakana(c) {
                let h = c - KATAKANA_START + HIRAGANA_START
                previousKana = [h]
                out.append(h); continue
            }
            previousKana = []
            out.append(c)
        }
        return out
    }

    static func toRomaji(_ input: U) -> U { applyMapping(katakanaToHiragana(input)) }
    static func toRomaji(_ input: String) -> String { String(decoding: toRomaji(u(input)), as: UTF16.self) }
}
