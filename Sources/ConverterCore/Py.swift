import Foundation

/// Python behaviours the converters depend on, so the Swift port gives the same numbers and the same text.
public enum Py {
    /// repr(float): shortest round-trip digits; fixed notation unless the exponent is < -4 or >= 16
    public static func floatRepr(_ d: Double) -> String {
        if d.isNaN { return "nan" }
        if d.isInfinite { return d < 0 ? "-inf" : "inf" }
        // Swift's description already gives the shortest round-trip digits; only the layout differs
        let desc = "\(d)"
        var s = Substring(desc)
        var sign = ""
        if s.hasPrefix("-") { sign = "-"; s = s.dropFirst() }
        var mant = s, exp = 0
        if let e = s.firstIndex(where: { $0 == "e" || $0 == "E" }) {
            mant = s[..<e]
            exp = Int(s[s.index(after: e)...].replacingOccurrences(of: "+", with: ""))!
        }
        var intPart = mant, frac: Substring = ""
        if let dot = mant.firstIndex(of: ".") { intPart = mant[..<dot]; frac = mant[mant.index(after: dot)...] }
        var digits = String(intPart) + String(frac)
        var decpt = intPart.count + exp           // value = 0.DIGITS x 10^decpt
        while digits.hasPrefix("0") && digits.count > 1 { digits.removeFirst(); decpt -= 1 }
        while digits.hasSuffix("0") && digits.count > 1 { digits.removeLast() }
        if digits == "0" { return sign + "0.0" }
        if decpt <= -4 || decpt > 16 {
            let e = decpt - 1
            let m = digits.count > 1 ? String(digits.first!) + "." + digits.dropFirst() : digits
            return sign + m + "e" + (e < 0 ? "-" : "+") + (abs(e) < 10 ? "0" : "") + String(abs(e))
        }
        if decpt <= 0 { return sign + "0." + String(repeating: "0", count: -decpt) + digits }
        if decpt >= digits.count { return sign + digits + String(repeating: "0", count: decpt - digits.count) + ".0" }
        let k = digits.index(digits.startIndex, offsetBy: decpt)
        return sign + digits[..<k] + "." + digits[k...]
    }

    /// float as Python's json module writes it
    public static func floatJSON(_ d: Double) -> String {
        if d.isNaN { return "NaN" }
        if d.isInfinite { return d < 0 ? "-Infinity" : "Infinity" }
        return floatRepr(d)
    }

    /// str()/repr() of a JSON value as Python prints it (numbers, strings, lists)
    public static func repr(_ v: JSON) -> String {
        switch v {
        case .null: return "None"
        case .bool(let b): return b ? "True" : "False"
        case .int(let i): return String(i)
        case .double(let d): return floatRepr(d)
        case .string(let s): return stringRepr(s)
        case .array(let a): return "[" + a.map(repr).joined(separator: ", ") + "]"
        case .object(let o): return "{" + o.pairs.map { stringRepr($0.0) + ": " + repr($0.1) }.joined(separator: ", ") + "}"
        }
    }
    /// str() of a JSON value: like repr, but a bare string prints without quotes
    public static func str(_ v: JSON) -> String { if case .string(let s) = v { return s }; return repr(v) }

    public static func stringRepr(_ s: String) -> String {
        let q: Character = (s.contains("'") && !s.contains("\"")) ? "\"" : "'"
        var out = String(q)
        for u in s.unicodeScalars {
            switch u {
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if Character(u) == q { out += "\\" + String(q) }
                else if u.value < 0x20 || u.value == 0x7F { out += String(format: "\\x%02x", u.value) }
                else { out.unicodeScalars.append(u) }
            }
        }
        return out + String(q)
    }
    public static func listRepr(_ items: [String]) -> String { "[" + items.map(stringRepr).joined(separator: ", ") + "]" }

    /// characters str.strip() removes
    static let whitespace: Set<UInt32> = [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x1C, 0x1D, 0x1E, 0x1F, 0x20, 0x85, 0xA0, 0x1680,
                                          0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009,
                                          0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000]
    public static func strip(_ s: String) -> String {
        let u = Array(s.unicodeScalars)
        var a = 0, b = u.count
        while a < b, whitespace.contains(u[a].value) { a += 1 }
        while b > a, whitespace.contains(u[b - 1].value) { b -= 1 }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: u[a..<b])
        return String(out)
    }
    public static func lower(_ s: String) -> String { s.lowercased() }
    public static func isASCII(_ s: String) -> Bool { s.unicodeScalars.allSatisfy { $0.value < 128 } }

    /// round(x): half to even
    public static func round(_ x: Double) -> Double { x.rounded(.toNearestOrEven) }
    /// round(x, ndigits): correctly rounded on the exact binary value, as CPython does
    public static func round(_ x: Double, _ ndigits: Int) -> Double {
        guard x.isFinite else { return x }
        return Double(String(format: "%.\(ndigits)f", x)) ?? x
    }

    /// f-string formatting of a float, e.g. fmt(x, "7.2f") for f"{x:7.2f}"
    public static func fmt(_ x: Double, _ spec: String) -> String { String(format: "%" + spec, x) }

    /// code-point string order (Python's str comparison)
    public static func less(_ a: String, _ b: String) -> Bool {
        a.unicodeScalars.lexicographicallyPrecedes(b.unicodeScalars) { $0.value < $1.value }
    }

    /// os.path.splitext
    public static func splitext(_ path: String) -> (String, String) {
        let slash = path.lastIndex(of: "/").map { path.index(after: $0) } ?? path.startIndex
        let name = path[slash...]
        guard let dot = name.lastIndex(of: ".") else { return (path, "") }
        // leading dots of the file name are not an extension
        if name[name.startIndex..<dot].allSatisfy({ $0 == "." }) { return (path, "") }
        return (String(path[..<dot]), String(path[dot...]))
    }
    /// os.path.abspath: made absolute against the working directory and normalised, symlinks left alone
    public static func abspath(_ path: String) -> String {
        let full = path.hasPrefix("/") ? path : FileManager.default.currentDirectoryPath + "/" + path
        var parts: [Substring] = []
        for p in full.split(separator: "/", omittingEmptySubsequences: true) {
            if p == "." { continue }
            if p == ".." { if !parts.isEmpty { parts.removeLast() }; continue }
            parts.append(p)
        }
        return "/" + parts.joined(separator: "/")
    }
    /// os.path.basename
    public static func basename(_ path: String) -> String {
        guard let s = path.lastIndex(of: "/") else { return path }
        return String(path[path.index(after: s)...])
    }
}

/// a stable sort (Python's sort is stable; Swift's is not guaranteed to be)
extension Array {
    func stableSorted(by less: (Element, Element) -> Bool) -> [Element] {
        enumerated().sorted { a, b in
            if less(a.element, b.element) { return true }
            if less(b.element, a.element) { return false }
            return a.offset < b.offset
        }.map(\.element)
    }
}
