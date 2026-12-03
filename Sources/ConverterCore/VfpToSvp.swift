import Foundation

/// VOX Factory project (.vfp) -> SynthV Studio 2 project (.svp): a port of vfp2svp.py.
///
/// - every VOX Factory vocal track -> one SynthV track, all its notes in the track's main group
/// - notes: only the notes a clip actually shows; position = ticks + (startQuarter - offsetQuarter); lyric = the note's name
/// - notes never overlap, silences up to `gap` ticks (default 1/32 note) are closed, and a '+'/'-' note is always joined
///   to the note before it (SynthV does not sing '+' after a silence)
/// - tempo / time signature: VOX Factory's single tempo
/// - voice: left empty (SynthV's own "no voice" database entry); languageOverride = the track's language
/// - audio tracks (e.g. Inst): the audio is extracted next to the .svp and loaded as a SynthV instrumental track
public enum VfpToSvp {
    static let BLICK = 705_600_000.0, PPQ = 480.0
    static let ACCENT_LANG = ["ko-kr": "korean", "ja-jp": "japanese", "en-us": "english", "zh-cn": "mandarin"]

    public struct VocalReport {
        public let name: String
        public let notes: Int, holds: Int
        public let language: String
        public let trimmed: Int, joined: Int, closed: Int, pitchPoints: Int
        public let warnings: [String]
    }
    public struct AudioReport { public let name: String; public let file: String; public let duration: Double; public let offsetSeconds: Double }
    public struct Result {
        public let output: String
        public let bpm: JSON
        public let meter: (JSON, JSON)
        public let lines: [String]              // the report lines vfp2svp.py prints
        public let vocals: [VocalReport]
        public let audio: [AudioReport]
        public var text: String {
            (["\(output)", "  SynthV version 203 | tempo \(Py.str(bpm)) | meter \(Py.str(meter.0))/\(Py.str(meter.1))"]
             + lines.map { "  " + $0 }).joined(separator: "\n")
        }
    }

    // ---------------------------------------------------------------- SynthV Studio 2 templates (as SV2 saves them, version 203)
    static var TAKES: JSON { ["activeTakeId": 0, "takes": [["id": 0, "seedDuration": 0, "seedPitch": 0, "seedTimbre": 0, "liked": false]]] }
    static var NO_VOICE: JSON { ["name": "", "language": "", "languageOverride": "", "backendType": "", "version": "-2"] }
    static let PARAMS = ["pitchDelta", "vibratoEnv", "loudness", "tension", "breathiness", "voicing", "gender", "toneShift", "mouthOpening"]
    static var MIXER: JSON {
        ["gainDecibel": 0.0, "pan": 0.0, "mute": false, "solo": false, "display": true, "fxPresetName": "",
         "fxParams": ["room": ["enabled": false, "positionX": 0.0, "positionY": 0.0, "size": 15.0, "reflectionGain": 0.0],
                      "postRoomEq": ["enabled": false, "filters": [["freq": 117.69999694824219, "gain": 0.0, "q": 0.709999978542328],
                                                                   ["freq": 692.7999877929688, "gain": 0.0, "q": 0.709999978542328],
                                                                   ["freq": 4077.699951171875, "gain": 0.0, "q": 0.709999978542328]],
                                     "lowShelf": ["freq": 25.0, "gain": 0.0]],
                      "compressor": ["enabled": false, "attack": 0.0, "ratio": 4.0, "threshold": -10.0],
                      "reverb": ["enabled": false, "type": "clean", "preDelay": 0.050000000745058, "decay": 1.0, "dryWetRatio": 0.5]]]
    }
    static let COLORS = ["ff7db235", "ff4794cb", "ffd6604c", "ffa36ad4", "ffe0a83a", "ff3fbfa0"]
    static func uid() -> String { UUID().uuidString.lowercased() }

    static func group(_ name: String) -> JSON {
        var params = JSONObject()
        for p in PARAMS { params[p] = ["mode": "cubic", "points": []] }
        return ["name": .string(name), "uuid": .string(uid()), "parameters": .object(params),
                "vocalModes": [:], "pitchControls": [], "notes": [], "musicalScale": ["type": "Major", "root": "C"]]
    }
    static func track(_ name: String, _ order: Int, language: String = "", audio: JSON? = nil, offset: Int = 0) -> JSON {
        let g = group("main")
        var db = NO_VOICE
        db["languageOverride"] = .string(language)
        var ref: JSON = ["uuid": .string(uid()), "groupID": g["uuid"]!, "blickAbsoluteBegin": 0, "blickAbsoluteEnd": -1,
                         "blickOffset": .int(offset), "pitchOffset": 0, "mute": false, "isInstrumental": .bool(audio != nil)]
        if let audio { ref["audio"] = audio }
        ref["database"] = db
        ref["dictionary"] = ""
        ref["voice"] = ["vocalModeInherited": true, "vocalModePreset": "", "vocalModeParams": [:], "choirSeatingSeparation": 0.699999988079071]
        ref["voicePresetName"] = ""
        ref["takes"] = TAKES
        ref["timestampLMR"] = 0
        ref["timestampLRSR"] = 0
        return ["name": .string(name), "dispColor": .string(COLORS[order % COLORS.count]), "dispOrder": .int(order),
                "renderEnabled": false, "mixer": MIXER, "mainGroup": g, "mainRef": ref, "groups": []]
    }
    static func svNote(_ onset: Int, _ duration: Int, _ pitch: Int, _ lyric: String) -> JSON {
        let hex = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        return ["uuid": .string(String(hex.prefix(16))), "musicalType": "singing", "lyrics": .string(lyric), "phonemes": "", "accent": "",
                "onset": .int(onset), "duration": .int(duration), "pitch": .int(pitch), "detune": 0,
                "attributes": ["muted": false, "evenSyllableDuration": true], "takes": TAKES]
    }

    // ---------------------------------------------------------------- reading
    public struct VFTrack { public let name: String; public let type: String; public let clips: Int; public let notes: Int }

    static func loadProject(_ path: String) throws -> (ZipReader, JSON) {
        let z: ZipReader
        do { z = try ZipReader(path: path) } catch { throw ConverterError("vfp 파일을 열 수 없습니다: \(error.localizedDescription)") }
        let data = try z.read("project.json")
        do { return (z, try JSONParser.parse(data)) }
        catch { throw ConverterError("vfp의 project.json을 읽을 수 없습니다 (\(error))") }
    }

    /// the tracks of a VOX Factory project, for a preview
    public static func readTracks(_ path: String) throws -> [VFTrack] {
        let (_, proj) = try loadProject(path)
        return (proj["trackOrder"]?.array ?? []).compactMap { idJ in
            guard let id = idJ.string, let t = proj["trackBank"]?[id] else { return nil }
            let clips = (t["clipOrder"]?.array ?? []).compactMap { $0.string.flatMap { t["clipBank"]?[$0] } }
            return VFTrack(name: t["name"]?.string ?? "", type: t["type"]?.string ?? "", clips: clips.count,
                           notes: clips.reduce(0) { $0 + ($1["noteOrder"]?.array?.count ?? 0) })
        }
    }

    /// notes fully inside the clip window, in project ticks (the app's isContained)
    static func visibleNotes(_ clip: JSON) -> [(Double, JSON)] {
        let oq = clip["offsetQuarter"]?.number ?? 0, len = clip["length"]?.number ?? 0, sq = clip["startQuarter"]?.number ?? 0
        let lo = oq * PPQ, hi = (oq + len) * PPQ
        let shift = (sq - oq) * PPQ
        var out: [(Double, JSON)] = []
        for k in clip["noteOrder"]?.array ?? [] {
            guard let key = k.string, let n = clip["noteBank"]?[key],
                  let tk = n["ticks"]?.number, let dt = n["durationTicks"]?.number else { continue }
            if lo <= tk && tk + dt <= hi { out.append((tk + shift, n)) }
        }
        return out
    }

    // ---------------------------------------------------------------- conversion
    /// convert `input` (.vfp) to `output` (.svp); the output file and extracted audio files are written (replaced if they exist)
    public static func convert(input vfp: String, output out: String, gap: Double = 60) throws -> Result {
        let (z, proj) = try loadProject(vfp)
        guard let bpmJ = proj["tempo"], let bpm = bpmJ.number else { throw ConverterError("vfp 형식 오류: 템포가 없습니다") }
        let ts = proj["timeSignature"]?.array ?? [4, 4]
        guard ts.count == 2 else { throw ConverterError("vfp 형식 오류: 박자표") }
        let (numJ, denJ) = (ts[0], ts[1])
        func q2b(_ ticks: Double) -> Int { Int(Py.round(ticks / PPQ * BLICK)) }
        var tracks: [JSON] = []
        var lines: [String] = []
        var vocals: [VocalReport] = []
        var audios: [AudioReport] = []
        let names = Set(z.names)

        for tidJ in proj["trackOrder"]?.array ?? [] {
            guard let tid = tidJ.string, let t = proj["trackBank"]?[tid] else { continue }
            let tname = t["name"]?.string ?? ""
            let clipIDs = (t["clipOrder"]?.array ?? []).compactMap(\.string)
            if t["type"]?.string == "vocal" {
                var seen = Set<[Double]>()
                var notes: [(tk: Int, dt: Double, midi: Double, lyric: String)] = []
                var accents: [(String, Int)] = []
                var pitchPts = 0
                var warns: [String] = []
                for cid in clipIDs {
                    guard let c = t["clipBank"]?[cid] else { continue }
                    pitchPts += c["pitchPointOrder"]?.array?.count ?? 0
                    for (tkf, n) in visibleNotes(c) {
                        let tk = Py.round(tkf)
                        let midi = n["midi"]?.number ?? 0
                        if seen.contains([tk, midi]) { continue }
                        seen.insert([tk, midi])
                        var lyric = Py.strip(n["name"]?.string ?? "")
                        if lyric.isEmpty {
                            let sy = Py.strip(n["syllable"]?.string ?? "")
                            let at = "\(tname) \(Py.fmt(tk / PPQ * 60 / bpm, ".2f"))s"
                            if sy.isEmpty {                 // VOX Factory does not sing a note without a syllable either
                                warns.append("\(at): note without lyric or syllable dropped"); continue
                            }
                            warns.append("\(at): note has no lyric, used VOX Factory spelling '\(sy)' (check it)")
                            lyric = sy
                        }
                        notes.append((Int(tk), n["durationTicks"]!.number!, midi, lyric))
                        let a = c["metadata"]?["accent"]?.string ?? "en-us"
                        if let k = accents.firstIndex(where: { $0.0 == a }) { accents[k].1 += 1 } else { accents.append((a, 1)) }
                    }
                }
                notes.sort { x, y in
                    if x.tk != y.tk { return x.tk < y.tk }
                    if x.dt != y.dt { return x.dt < y.dt }
                    if x.midi != y.midi { return x.midi < y.midi }
                    return Py.less(x.lyric, y.lyric)
                }
                var trimmed = 0, closed = 0, joined = 0
                if notes.count > 1 {
                    for i in 0..<(notes.count - 1) {
                        let a = notes[i], b = notes[i + 1]
                        let g = Py.round(Double(b.tk) - (Double(a.tk) + a.dt), 6)  // VF durations can be fractional ticks
                        if g < 0 {                                                   // SynthV notes must not overlap
                            notes[i].dt = Double(max(1, b.tk - a.tk)); trimmed += 1
                        } else if g > 0 && (b.lyric == "+" || b.lyric == "-") {      // '+'/'-' after a silence is not sung
                            notes[i].dt = Double(b.tk - a.tk); joined += 1            // in SynthV: join it to its word
                            if g > PPQ / 2 {
                                warns.append("\(tname) \(Py.fmt(Double(b.tk) / PPQ * 60 / bpm, ".2f"))s: '\(a.lyric)' extended over a \(Py.fmt(g / PPQ, ".2f"))-beat rest to reach its '\(b.lyric)'")
                            }
                        } else if 0 < g && g <= gap + 1e-6 {                          // SynthV flags short silences
                            notes[i].dt = Double(b.tk - a.tk); closed += 1
                        }
                    }
                }
                // language: from the lyrics' script when they are hangul/kana (a clip's accent can disagree, e.g. a
                // Korean "우" choir on an en-us clip), otherwise from the clips' accent
                var ko = 0, ja = 0
                for n in notes { for ch in n.lyric.unicodeScalars { if Syllables.isHangul(ch) { ko += 1 }; if Syllables.isKana(ch) { ja += 1 } } }
                var lang: String
                if ko > 0 || ja > 0 { lang = ko >= ja ? "korean" : "japanese" }
                else if !accents.isEmpty {
                    var best = 0
                    for k in accents.indices where accents[k].1 > accents[best].1 { best = k }
                    lang = ACCENT_LANG[accents[best].0] ?? ""
                } else { lang = "" }
                let latin = notes.map(\.lyric).filter { ["korean", "japanese"].contains(lang) && $0 != "+" && $0 != "-" && Py.isASCII($0) }
                if !latin.isEmpty {
                    warns.append("\(tname): \(latin.count) Latin-letter lyric(s) in a \(lang) track, SynthV may not pronounce them: "
                                 + Py.listRepr(Array(Set(latin)).sorted(by: Py.less)))
                }
                var st = track(tname, tracks.count, language: lang)
                st["mainGroup"]?["notes"] = .array(notes.map { svNote(q2b(Double($0.tk)), q2b($0.dt), Int($0.midi), $0.lyric) })
                tracks.append(st)
                let holds = notes.filter { $0.lyric == "-" }.count
                lines.append("vocal '\(tname)': \(notes.count) notes, \(holds) holds, language \(lang.isEmpty ? "-" : lang), voice empty"
                             + (trimmed > 0 ? ", \(trimmed) overlaps trimmed" : "")
                             + (joined > 0 ? ", \(joined) '+'/'-' notes joined to their word" : "")
                             + (closed > 0 ? ", \(closed) short gaps (<= \(Py.str(gapJSON(gap))) ticks) closed" : "")
                             + (pitchPts > 0 ? ", \(pitchPts) hand-drawn pitch points not carried over" : ""))
                lines += warns.map { "  ! " + $0 }
                vocals.append(VocalReport(name: tname, notes: notes.count, holds: holds, language: lang, trimmed: trimmed,
                                          joined: joined, closed: closed, pitchPoints: pitchPts, warnings: warns))
            } else if t["type"]?.string == "audio" {
                for (k, cid) in clipIDs.enumerated() {
                    guard let c = t["clipBank"]?[cid] else { continue }
                    let src = c["sourceAudioDataKey"]?.truthy == true ? c["sourceAudioDataKey"] : c["audioDataKey"]
                    guard let key = src?.string, !key.isEmpty, names.contains("resources/\(key)") else { continue }
                    let ext = Py.splitext(key).1
                    let dst = Py.splitext(out).0 + "_\(tname)\(k > 0 ? "_\(k + 1)" : "")\(ext)"
                    try z.read("resources/\(key)").write(to: URL(fileURLWithPath: dst))
                    let meta = proj["audioDataBank"]?[key] ?? [:]
                    var dur = 0.0
                    if meta["sampleRate"]?.truthy == true, let sl = meta["sampleLength"]?.number, let sr = meta["sampleRate"]?.number { dur = sl / sr }
                    if dur == 0 && ext == ".wav" { let w = try Audio.wavInfo(dst); dur = Double(w.frames) / Double(w.sampleRate) }
                    let nb = Int(dur * bpm / 60) + 1
                    let beats: [JSON] = (0..<max(0, nb)).map { .double(Double($0 * 60) / bpm) }
                    let abs = Py.abspath(dst)
                    let audio: JSON = ["filename": .string(abs), "duration": .double(dur), "bpm": bpmJ, "alternativeBPMs": [bpmJ], "beatLocations": .array(beats)]
                    // audio clip start in the timeline; the part before audioDataQuarter is silent in VOX Factory
                    let sq: Double = c["startQuarter"]?.number ?? 0
                    let oq: Double = c["offsetQuarter"]?.number ?? 0
                    let aq: Double = c["audioDataQuarter"]?.number ?? 0
                    let offset = q2b((sq - oq + aq) * PPQ)
                    tracks.append(track(tname, tracks.count, audio: audio, offset: offset))
                    let offS = Double(offset) / BLICK * 60 / bpm
                    lines.append("audio '\(tname)': \(Py.basename(dst)) (\(Py.fmt(dur, ".1f"))s) at \(Py.fmt(offS, ".2f"))s")
                    audios.append(AudioReport(name: tname, file: dst, duration: dur, offsetSeconds: offS))
                }
            }
        }
        let meter: JSON = ["index": 0, "numerator": numJ, "denominator": denJ]
        let tempo: JSON = ["position": 0, "bpm": bpmJ]
        let time: JSON = ["meter": [meter], "tempo": [tempo], "startTimeSeconds": 0.0]
        let render: JSON = ["destination": "", "filename": .string(Py.splitext(Py.basename(out)).0), "numChannels": 1,
                            "aspirationFormat": "noAspiration", "bitDepth": 24, "sampleRate": 48000, "exportMixDown": true,
                            "exportPitch": false, "bypassPan": false, "bypassGain": false, "bypassEffects": false]
        let svp: JSON = ["version": 203, "uuid": .string(uid()), "time": time, "library": [], "tracks": .array(tracks),
                         "renderConfig": render, "projectMixer": ["linkRoomSettings": true],
                         "loopBegin": 0, "loopEnd": 0, "loopEnabled": false]
        try Data(JSONWriter.compact(svp).utf8).write(to: URL(fileURLWithPath: out))
        return Result(output: out, bpm: bpmJ, meter: (numJ, denJ), lines: lines, vocals: vocals, audio: audios)
    }

    /// --gap is an int in the Python script
    static func gapJSON(_ g: Double) -> JSON { g == g.rounded() && abs(g) < 1e15 ? .int(Int(g)) : .double(g) }
}
