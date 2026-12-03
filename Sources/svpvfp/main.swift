// svpvfp: the Swift converters from the command line, with the same options and printed report as the Python scripts.
//
//   svpvfp svp2vfp <in.svp> [-o out.vfp] [--inst audio] [--tracks "A,B"] [--tempo BPM] [--lang ko|ja] [--force]
//   svpvfp vfp2svp <in.vfp> [-o out.svp] [--gap TICKS] [--force]
import Foundation
import ConverterCore

let usage = """
usage: svpvfp svp2vfp <in.svp> [-o out.vfp] [--inst audio] [--tracks "A,B"] [--tempo BPM] [--lang ko|ja] [--force]
       svpvfp vfp2svp <in.vfp> [-o out.svp] [--gap TICKS] [--force]
"""

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

var args = Array(CommandLine.arguments.dropFirst())

// `svpvfp vf-syllable ja|finalize < input.json`: the same as `node vf_syllable.js ja|finalize` (used to check the port)
if args.first == "vf-syllable", args.count == 2 {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    guard let items = try? JSONParser.parse(data).array else { fail("input must be a JSON array", code: 2) }
    var out: [JSON] = []
    switch args[1] {
    case "ja":
        for w in items {
            let r = Syllables.japanese(w.string ?? "")
            out.append(["names": .array(r.names.map { .string($0) }), "syl": .array(r.syl.map { .string($0) })])
        }
    case "finalize":
        var it = items.map { Syllables.Item(name: $0["name"]?.string ?? "", syllable: $0["syllable"]?.string ?? "") }
        Syllables.finalize(&it)
        out = it.map { ["name": .string($0.name), "syllable": .string($0.syllable), "ons": .int($0.ons)] }
    default: fail("usage: svpvfp vf-syllable ja|finalize < input.json", code: 2)
    }
    print(JSONWriter.compact(.array(out)), terminator: "")
    exit(0)
}

guard let mode = args.first, ["svp2vfp", "vfp2svp"].contains(mode) else { fail(usage, code: 2) }
args.removeFirst()

var input: String?
var opts: [String: String] = [:]
var force = false
var i = 0
while i < args.count {
    let a = args[i]
    switch a {
    case "--force": force = true
    case "-h", "--help": print(usage); exit(0)
    case "-o", "--out", "--inst", "--tracks", "--tempo", "--lang", "--gap":
        guard i + 1 < args.count else { fail("\(a): missing value\n" + usage, code: 2) }
        opts[a == "-o" ? "--out" : a] = args[i + 1]; i += 1
    default:
        if a.hasPrefix("-") || input != nil { fail("unexpected argument: \(a)\n" + usage, code: 2) }
        input = a
    }
    i += 1
}
guard let input else { fail(usage, code: 2) }

do {
    if mode == "svp2vfp" {
        let out = opts["--out"] ?? Py.splitext(input).0 + ".vfp"
        if FileManager.default.fileExists(atPath: out) && !force { fail("\(out) exists (use -o or --force)") }
        if let l = opts["--lang"], !["ko", "ja"].contains(l) { fail("--lang: choose from 'ko', 'ja'", code: 2) }
        var tempo: Double?
        if let t = opts["--tempo"] { guard let v = Double(t) else { fail("--tempo: invalid float value: '\(t)'", code: 2) }; tempo = v }
        let o = SvpToVfp.Options(inst: opts["--inst"], tracks: opts["--tracks"].map { $0.components(separatedBy: ",") },
                                 tempo: tempo, lang: opts["--lang"])
        let r = try SvpToVfp.convert(input: input, output: out, options: o)
        print(r.text)
        exit(r.problems.isEmpty ? 0 : 1)
    } else {
        let out = opts["--out"] ?? Py.splitext(input).0 + ".svp"
        if FileManager.default.fileExists(atPath: out) && !force { fail("\(out) exists (use -o or --force)") }
        var gap = 60.0
        if let g = opts["--gap"] { guard let v = Int(g) else { fail("--gap: invalid int value: '\(g)'", code: 2) }; gap = Double(v) }
        let r = try VfpToSvp.convert(input: input, output: out, gap: gap)
        print(r.text)
    }
} catch {
    fail("error: \(error.localizedDescription)")
}
