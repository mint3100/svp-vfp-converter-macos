import Foundation

/// SynthV Studio project (.svp) -> VOX Factory project (.vfp), assembled from scratch: a port of svp2vfp.py.
///
/// The project is written the way VOX Factory 0.18.0 itself writes one, with its own rules for the parts that decide
/// whether generation works:
///   - lyrics -> syllables: Korean via the app's jamo tables, Japanese via wanakana + the app's respelling
///   - "-" (hold) notes take the second half of the previous syllable; never syllable "-"
///   - clips are cut where the gap between notes is longer than one bar, as the app's MIDI import does
///   - every note sits fully inside its clip; notes are sorted; no voice ID (instrument null)
/// VOX Factory has one tempo: notes are placed by absolute time from the SynthV tempo map, so an instrumental that
/// starts at 0 s stays in sync.
public enum SvpToVfp {
    static let BLICK = 705_600_000.0, PPQ = 480.0
    static let C5 = 0.018, PX = 0.004, DC = 4 * 0.018           // app's note spacing constants
    public static let VERSION = "0.18.0"

    public struct Options {
        public var inst: String?
        public var tracks: [String]?
        public var tempo: Double?
        public var lang: String?
        public init(inst: String? = nil, tracks: [String]? = nil, tempo: Double? = nil, lang: String? = nil) {
            self.inst = inst; self.tracks = tracks; self.tempo = tempo; self.lang = lang
        }
    }
    public struct Clip { public let start: Double; public let end: Double; public let notes: Int }
    public struct TrackReport {
        public let name: String, language: String
        public let notes: Int, holds: Int
        public let clips: [Clip]
        public let warnings: [String]
    }
    public struct Result {
        public let output: String
        public let bpm: JSON
        public let timeSignature: JSON
        public let tracks: [TrackReport]
        public let problems: [String]           // verify(): empty = every check passed
        public let audioTool: String?

        /// the text svp2vfp.py prints
        public var text: String {
            var lines = ["\(output)", "  VOX Factory \(VERSION) | tempo \(Py.str(bpm)) | time signature \(Py.repr(timeSignature)) | voice ID none"]
            for t in tracks {
                lines.append("  track '\(t.name)' (\(t.language)): \(t.notes) notes, \(t.holds) holds, \(t.clips.count) clips "
                             + t.clips.map { "[\(Py.fmt($0.start, "g"))-\(Py.fmt($0.end, "g"))q:\($0.notes)]" }.joined(separator: " "))
                lines += t.warnings.map { "    ! " + $0 }
            }
            lines.append("  check: " + (problems.isEmpty ? "OK (notes inside clips, sorted, no empty/'-' syllables, no voice ID)"
                                                          : Py.listRepr(problems)))
            return lines.joined(separator: "\n")
        }
    }

    // ---------------------------------------------------------------- default templates, as VOX Factory 0.18.0 writes them
    static var TIMBRE: JSON { ["loudness": [], "intensity": [], "breathiness": [], "voicing": [], "gender": [], "tone_shift": []] }
    static var CLIP_META: JSON { ["style": "Normal.A", "accent": "en-us", "transpose": 0, "harmonicRatio": 1, "pitchDetection": "Accurate"] }
    static func clipTpl(_ kind: String) -> JSON {
        ["type": .string(kind), "lengthType": kind == "vocal" ? "quarter" : "time", "name": "", "startQuarter": 0,
         "offsetQuarter": 0, "length": 0, "noteBank": [:], "noteOrder": [], "pitchPointBank": [:], "pitchPointOrder": [],
         "timbreBank": TIMBRE, "nextNoteIndex": 0, "useSource": true, "pinnedAudioDataOrder": [],
         "audioDataOrder": [], "audioDataQuarter": 0, "metadata": CLIP_META]
    }
    static func noteTpl() -> JSON {
        ["time": 0, "midi": 60, "name": "", "syllable": "", "velocity": .double(100.0 / 127.0), "duration": 0, "ticks": 0,
         "durationTicks": 0, "noteType": nil, "vibratoDepth": nil, "preBend": nil, "postBend": nil,
         "harmonicRatio": nil, "correctionParam": ["modulation": 1, "center": 0],
         "vibratoParam": ["amplitude": 0, "frequency": 5, "start": 0, "phase": 0, "fadeIn": 0.2, "fadeOut": 0.2],
         "growlParam": ["start": 0, "duration": 0]]
    }
    static func devices(_ on: Bool) -> [JSON] {
        [["type": "audioEffect", "name": "simpleCompressor", "state": ["on": .bool(on), "preset": "normal"],
          "params": ["mix": 0.5, "threshold": -21, "knee": 0, "ratio": 8, "attack": 0.005, "release": 0.05, "makeupGain": 4.5]],
         ["type": "audioEffect", "name": "simpleDeEsser", "state": ["on": .bool(on), "preset": "normal"],
          "params": ["frequency": 4120, "threshold": -28, "ratio": 16, "amount": 1, "splitMode": true]],
         ["type": "audioEffect", "name": "simpleEQ", "state": ["on": .bool(on), "preset": "lead"],
          "params": ["scale": 1, "highpassFreq": 70, "highpassQ": 1, "lowBandFreq": 600, "lowBandGain": -3, "lowBandQ": 1,
                     "lowMidBandFreq": 500, "lowMidBandGain": 0, "lowMidBandQ": 1, "midBandFreq": 750, "midBandGain": -3,
                     "midBandQ": 1, "highMidBandFreq": 1500, "highMidBandGain": 0, "highMidBandQ": 1, "highBandFreq": 10000,
                     "highBandGain": 1.5, "highBandQ": 0.3, "lowpassFreq": 20000, "lowpassQ": 1]],
         ["type": "audioEffect", "name": "simpleConvolver", "state": ["on": .bool(on), "preset": "stPatricksChurch2"],
          "params": ["mix": 0.25, "preDelay": 0.01, "impulseResponseKey": "reverbjs_StPatricksChurchPatringtonPosition2"]]]
    }
    static var AUDIO_VIEW: JSON {
        ["view": "waveform", "colormap": "Heated Metal", "window": "Hann", "windowSize": 1024, "hopSize": 256,
         "fMin": 27.5, "fMax": nil, "levelMin": nil, "levelMax": nil, "levelScale": "dB", "numBins": 230, "binsPerOctave": 24]
    }
    static let COLORS = ["#7878f1", "#f17878", "#78c8f1", "#a078f1", "#f1b478", "#78f1a0"]

    // ---------------------------------------------------------------- SynthV reading
    static let HOLD: Set<String> = ["-", "+", "+~", "ー"]                 // SynthV slur marks, Japanese long-vowel mark
    static let SKIP: Set<String> = ["br", "cl", "sil", "sp", "pau", ""]

    struct SVNote { var onset: Double; var duration: Double; var pitch: Double; var lyrics: String }
    public struct SVTrack {
        public let name: String
        let notes: [SVNote]
        public let mute: Bool
        let dbLang: String
        public var noteCount: Int { notes.count }
    }

    static func num(_ v: JSON?, _ what: String) throws -> Double {
        guard let d = v?.number else { throw ConverterError("svp 형식 오류: '\(what)' 값이 없습니다") }
        return d
    }

    static func loadJSON(_ path: String) throws -> JSON {
        var data = try Data(contentsOf: URL(fileURLWithPath: path))
        while data.last == 0 { data.removeLast() }                       // SynthV pads its files with NUL bytes
        do { return try JSONParser.parse(data) }
        catch { throw ConverterError("svp 파일을 읽을 수 없습니다 (\(error))") }
    }

    /// the SynthV tracks of a project, each with every note of its main group and unmuted note groups
    public static func readTracks(_ path: String) throws -> [SVTrack] { try readSvp(path).1 }

    /// what the app shows before converting: tracks, tempo changes, time signature
    public struct Inspection {
        public let tracks: [SVTrack]
        public let tempos: [Double]
        public let meter: String
        let tempo: [Tempo]
        /// the tracks converted by default: every unmuted track with notes
        public var defaultSelection: [String] { tracks.filter { !$0.notes.isEmpty && !$0.mute }.map(\.name) }
        /// the tempo the conversion would use for these tracks (nil = the default selection)
        public func mainTempo(selected only: [String]?) -> Double? {
            let sel = tracks.filter { !$0.notes.isEmpty && (only == nil || only!.contains($0.name)) && (only != nil || !$0.mute) }
            if sel.isEmpty || tempo.isEmpty { return nil }
            return SvpToVfp.mainTempo(tempo, sel.flatMap(\.notes)).number
        }
    }
    public static func inspect(_ path: String) throws -> Inspection {
        let (p, tracks) = try readSvp(path)
        let tempo = (p["time"]?["tempo"]?.array ?? []).compactMap { t -> Tempo? in
            guard let pos = t["position"]?.number, let b = t["bpm"], let bpm = b.number else { return nil }
            return Tempo(position: pos, bpm: bpm, raw: b)
        }
        let m = p["time"]?["meter"]?.array?.first
        let meter = "\(m?["numerator"].map(Py.str) ?? "?")/\(m?["denominator"].map(Py.str) ?? "?")"
        return Inspection(tracks: tracks, tempos: tempo.map(\.bpm), meter: meter, tempo: tempo)
    }

    static func readSvp(_ path: String) throws -> (JSON, [SVTrack]) {
        let p = try loadJSON(path)
        var lib: [String: JSON] = [:]
        for g in p["library"]?.array ?? [] { if let id = g["uuid"]?.string { lib[id] = g } }
        guard let tracksJSON = p["tracks"]?.array else { throw ConverterError("svp 형식 오류: tracks가 없습니다") }
        var tracks: [SVTrack] = []
        for t in tracksJSON {
            let mr = t["mainRef"] ?? [:]
            func note(_ n: JSON, _ off: Double, _ poff: Double) throws -> SVNote {
                SVNote(onset: try num(n["onset"], "onset") + off, duration: try num(n["duration"], "duration"),
                       pitch: try num(n["pitch"], "pitch") + poff, lyrics: n["lyrics"]?.string ?? "")
            }
            var notes: [SVNote] = try (t["mainGroup"]?["notes"]?.array ?? []).map {
                try note($0, mr["blickOffset"]?.number ?? 0, mr["pitchOffset"]?.number ?? 0)
            }
            for g in t["groups"]?.array ?? [] {
                if g["isMuted"]?.truthy == true { continue }
                guard let gid = g["groupID"]?.string, let lg = lib[gid] else { throw ConverterError("svp 형식 오류: 노트 그룹을 찾을 수 없습니다") }
                let off = try num(g["blickOffset"], "blickOffset"), poff = g["pitchOffset"]?.number ?? 0
                notes += try (lg["notes"]?.array ?? []).map { try note($0, off, poff) }
            }
            notes = notes.stableSorted { $0.onset < $1.onset }
            let db = mr["database"] ?? [:]
            let lang = (db["languageOverride"]?.truthy == true ? db["languageOverride"] : db["language"])?.string ?? ""
            let name = Py.strip(t["name"]?.string ?? "")
            tracks.append(SVTrack(name: name.isEmpty ? "Vocal" : name, notes: notes,
                                  mute: t["mixer"]?["mute"]?.truthy ?? false, dbLang: lang))
        }
        return (p, tracks)
    }

    struct Tempo { let position: Double; let bpm: Double; let raw: JSON }

    static func makeSec(_ tempo: [Tempo]) -> (Double) -> Double {
        let tempo = tempo.stableSorted { $0.position < $1.position }
        return { blick in
            var t = 0.0
            for (i, tp) in tempo.enumerated() {
                let nxt = i + 1 < tempo.count ? tempo[i + 1].position : Double.infinity
                if blick <= nxt { return t + (blick - tp.position) / BLICK * 60 / tp.bpm }
                t += (nxt - tp.position) / BLICK * 60 / tp.bpm
            }
            return t
        }
    }

    /// the tempo under which most of the singing happens
    static func mainTempo(_ tempo: [Tempo], _ notes: [SVNote]) -> JSON {
        if tempo.count == 1 { return tempo[0].raw }
        let tempo = tempo.stableSorted { $0.position < $1.position }
        var w: [(key: JSON, bpm: Double, weight: Double)] = []          // a dict keyed by bpm, in insertion order
        for n in notes {
            let at = max(n.onset, 0)
            let i = tempo.indices.last { tempo[$0].position <= at } ?? 0
            if let k = w.firstIndex(where: { $0.bpm == tempo[i].bpm }) { w[k].weight += n.duration }
            else { w.append((tempo[i].raw, tempo[i].bpm, n.duration)) }
        }
        var best = 0
        for k in w.indices where w[k].weight > w[best].weight { best = k }
        return w[best].key
    }

    // ---------------------------------------------------------------- conversion
    static func detectLang(_ track: SVTrack, _ forced: String?) -> String {
        if let forced, !forced.isEmpty { return forced }
        var ko = 0, ja = 0
        for n in track.notes { for c in n.lyrics.unicodeScalars { if Syllables.isHangul(c) { ko += 1 }; if Syllables.isKana(c) { ja += 1 } } }
        if ko > 0 || ja > 0 { return ko >= ja ? "ko" : "ja" }
        return ["korean": "ko", "japanese": "ja"][track.dbLang] ?? "ja"
    }

    /// -> the (name, syllable) units the SV note is sung as; [] = drop the note
    static func lyricUnits(_ lyric: String, _ lang: String, _ warn: (String) -> Void) -> [(String, String)] {
        let l = Py.strip(lyric)
        if HOLD.contains(l) { return [("-", "-")] }
        if SKIP.contains(Py.lower(l)) || l.hasPrefix(".") { warn("'\(l)' (breath/phoneme input) dropped"); return [] }
        if lang == "ko" {
            if l.unicodeScalars.allSatisfy(Syllables.isHangul) { return l.unicodeScalars.map { (String($0), Syllables.korean($0)) } }
            warn("'\(l)' is not hangul, used as written"); return [(l, Py.lower(l))]
        }
        let kana = l.unicodeScalars.contains(where: Syllables.isKana)
        if !kana { warn("'\(l)' is not kana, read as romaji") }
        let c = Syllables.japanese(kana ? l : Py.lower(l))
        return Array(zip(c.names, c.syl))
    }

    struct VNote { var ticks: Int; var durationTicks: Int; var midi: Int; var name: String; var syllable: String; var ons = 0 }

    static func convertTrack(_ track: SVTrack, _ lang: String, _ sec: (Double) -> Double, _ bpm: Double, _ barQ: Double)
        throws -> (clips: [(Double, Double, [VNote])], notes: [VNote], warns: [String]) {
        var warns: [String] = []
        var raw: [(Double, Double, Int, String, String)] = []         // (start s, end s, pitch, name, syllable)
        for n in track.notes {
            let s0 = sec(n.onset), s1 = sec(n.onset + n.duration)
            let units = lyricUnits(n.lyrics, lang) { warns.append("\(Py.fmt(s0, "7.2f"))s \($0)") }
            if units.count > 1 { warns.append("\(Py.fmt(s0, "7.2f"))s '\(n.lyrics)' has \(units.count) syllables, note split evenly") }
            let cnt = Double(units.count)
            for (k, (nm, sy)) in units.enumerated() {
                let a = s0 + (s1 - s0) * Double(k) / cnt, b = s0 + (s1 - s0) * Double(k + 1) / cnt
                raw.append((a, b, Int(n.pitch), nm, sy))
            }
        }
        // ticks at the single VOX Factory tempo; trim overlaps
        var notes: [VNote] = []
        for (a, b, pitch, nm, sy) in raw {
            let tk = Int(Py.round(a * bpm / 60 * PPQ)), te = Int(Py.round(b * bpm / 60 * PPQ))
            if let prev = notes.last, prev.ticks + prev.durationTicks > tk {
                if tk <= prev.ticks { warns.append("\(Py.fmt(a, "7.2f"))s '\(nm)' starts on top of '\(prev.name)', dropped"); continue }
                warns.append("\(Py.fmt(a, "7.2f"))s '\(prev.name)' overlapped the next note, shortened")
                notes[notes.count - 1].durationTicks = tk - prev.ticks
            }
            notes.append(VNote(ticks: tk, durationTicks: max(1, te - tk), midi: pitch, name: nm, syllable: sy))
        }
        var items = notes.map { Syllables.Item(name: $0.name, syllable: $0.syllable) }
        Syllables.finalize(&items)
        for i in notes.indices { notes[i].syllable = items[i].syllable; notes[i].ons = items[i].ons }
        let sec2 = { (k: Int) -> Double in Double(k) / PPQ * 60 / bpm }
        // a hold after a syllable without a vowel (e.g. Japanese "ん" -> "ng") gets an empty half and would be skipped:
        // lengthen the note before it over the hold instead
        var merged: [VNote] = []
        for n in notes {
            if n.name == "-" && n.syllable.isEmpty, let p = merged.last, !p.syllable.isEmpty {
                merged[merged.count - 1].durationTicks = n.ticks + n.durationTicks - p.ticks
                warns.append("\(Py.fmt(sec2(n.ticks), "7.2f"))s hold after '\(p.name)' (\(p.syllable), no vowel) merged into that note")
                continue
            }
            merged.append(n)
        }
        notes = merged
        for n in notes where n.syllable.isEmpty {
            warns.append("\(Py.fmt(sec2(n.ticks), "7.2f"))s note '\(n.name)' has no syllable (hold with nothing before it)")
        }
        // the app's spacing check: note i is skipped at synthesis if a later note starts too soon after it
        for (i, n) in notes.enumerated() {
            for m in notes[(i + 1)...] {
                let d = sec2(m.ticks) - sec2(n.ticks)
                if d >= DC { break }
                if d < Double(m.ons) * C5 + PX {
                    warns.append("\(Py.fmt(sec2(n.ticks), "7.2f"))s '\(n.name)' is followed too closely by '\(m.name)' (\(Py.fmt(d * 1000, ".0f")) ms): VOX Factory will skip it")
                    break
                }
            }
        }
        // clips: the app's cutClipAutoIntervals (cut where the gap is longer than one bar)
        var prevEnd = 0.0
        var cuts: [(Double, Double?)] = [(0.0, nil)]
        for (i, n) in notes.enumerated() {
            let h = Double(n.ticks) / PPQ, g = i > 0 ? prevEnd : 0.0
            if barQ < h - g {
                let f = (h / barQ).rounded(.down) * barQ
                if f > cuts[cuts.count - 1].0 {
                    cuts[cuts.count - 1].1 = i > 0 ? (g / barQ).rounded(.up) * barQ : f
                    cuts.append((f, nil))
                }
            }
            prevEnd = Double(n.ticks + n.durationTicks) / PPQ
        }
        cuts[cuts.count - 1].1 = prevEnd                             // the app ends the last clip at the last note's end
        var clips: [(Double, Double, [VNote])] = []
        for (a, b) in cuts {
            let b = b!
            let inside = notes.filter { a * PPQ <= Double($0.ticks) && Double($0.ticks + $0.durationTicks) <= b * PPQ }
            if !inside.isEmpty { clips.append((a, b, inside)) }
        }
        guard clips.reduce(0, { $0 + $1.2.count }) == notes.count else {
            throw ConverterError("'\(track.name)': 어느 구간에도 들어가지 않는 노트가 있습니다 (a note fell outside every clip)")
        }
        return (clips, notes, warns)
    }

    /// convert `input` (.svp) to `output` (.vfp); the output file is written (replaced if it exists)
    public static func convert(input: String, output out: String, options: Options = Options()) throws -> Result {
        let (p, tracks) = try readSvp(input)
        guard let tempoJSON = p["time"]?["tempo"]?.array, !tempoJSON.isEmpty else { throw ConverterError("svp 형식 오류: 템포가 없습니다") }
        let tempo = try tempoJSON.map { Tempo(position: try num($0["position"], "position"), bpm: try num($0["bpm"], "bpm"), raw: $0["bpm"]!) }
        let sec = makeSec(tempo)
        guard let meter = p["time"]?["meter"]?.array?.first, let numJ = meter["numerator"], let denJ = meter["denominator"],
              let nm = numJ.number, let dn = denJ.number else { throw ConverterError("svp 형식 오류: 박자표가 없습니다") }
        let barQ = nm * 4 / dn
        let only = options.tracks
        let sel = tracks.filter { !$0.notes.isEmpty && (only == nil || only!.contains($0.name)) && (only != nil || !$0.mute) }
        if sel.isEmpty {
            throw ConverterError("변환할 보컬 트랙이 없습니다 (no vocal track with notes selected); tracks: "
                                 + tracks.map { Py.stringRepr($0.name) }.joined(separator: ", "))
        }
        let bpmJ: JSON = (options.tempo.map { $0 != 0 } ?? false) ? .double(options.tempo!) : mainTempo(tempo, sel.flatMap(\.notes))
        let bpm = bpmJ.number!
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        let sid = String((0..<11).map { _ in alphabet.randomElement()! })
        var ctr: [String: Int] = [:]
        func key(_ kind: String) -> String { ctr[kind, default: 0] += 1; return "\(sid)-\(kind)\(ctr[kind]!)" }

        var trackBank = JSONObject(), trackOrder: [JSON] = [], audioDataBank = JSONObject()
        func newTrack(_ kind: String, _ name: String, _ color: String, _ devOn: Bool) -> (String, JSON) {
            var t: JSON = ["type": .string(kind), "name": .string(name), "instrument": nil, "h": 3, "color": .string(color),
                           "volume": 1, "pan": 0, "solo": false, "mute": false, "arm": false, "clipBank": [:], "clipOrder": [],
                           "devicePreset": "leadVocal", "deviceBank": [:], "deviceOrder": [], "audioViewProperty": AUDIO_VIEW]
            var bank = JSONObject(), order: [JSON] = []
            for d in devices(devOn) { let k = key("de"); bank[k] = d; order.append(.string(k)) }
            t["deviceBank"] = .object(bank); t["deviceOrder"] = .array(order)
            let k = key("tr")
            trackBank[k] = t; trackOrder.append(.string(k))       // reserve the position; filled in again below
            return (k, t)
        }

        var report: [TrackReport] = []
        for (ti, tr) in sel.enumerated() {
            let lg = detectLang(tr, options.lang)
            let (clips, notes, warns) = try convertTrack(tr, lg, sec, bpm, barQ)
            let (tk, vt0) = newTrack("vocal", tr.name, COLORS[ti % COLORS.count], true)
            var vt = vt0
            var clipBank = JSONObject(), clipOrder: [JSON] = []
            for (a, b, inside) in clips {
                var c = clipTpl("vocal")
                c["name"] = .string(inside.map(\.name).joined(separator: " "))
                c["startQuarter"] = .double(a); c["offsetQuarter"] = .double(a); c["length"] = .double(b - a)
                c["metadata"]?["accent"] = .string(["ko": "ko-kr", "ja": "ja-jp"][lg] ?? "en-us")
                var noteBank = JSONObject(), noteOrder: [JSON] = []
                for n in inside.stableSorted(by: { $0.ticks < $1.ticks }) {
                    var x = noteTpl()
                    x["time"] = .double(Double(n.ticks) / PPQ * 60 / bpm); x["midi"] = .int(n.midi)
                    x["name"] = .string(n.name); x["syllable"] = .string(n.syllable)
                    x["duration"] = .double(Double(n.durationTicks) / PPQ * 60 / bpm)
                    x["ticks"] = .int(n.ticks); x["durationTicks"] = .int(n.durationTicks)
                    let k = key("no"); noteBank[k] = x; noteOrder.append(.string(k))
                }
                c["noteBank"] = .object(noteBank); c["noteOrder"] = .array(noteOrder)
                let k = key("cl"); clipBank[k] = c; clipOrder.append(.string(k))
            }
            vt["clipBank"] = .object(clipBank); vt["clipOrder"] = .array(clipOrder)
            trackBank[tk] = vt
            report.append(TrackReport(name: tr.name, language: lg, notes: notes.count, holds: notes.filter { $0.name == "-" }.count,
                                      clips: clips.map { Clip(start: $0.0, end: $0.1, notes: $0.2.count) }, warnings: warns))
        }

        var zip = ZipWriter()
        zip.add("resources/", date: nil)
        var audioTool: String?
        if let inst = options.inst {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("svpvfp-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmp) }
            let wav = tmp.appendingPathComponent("inst.wav").path
            audioTool = try Audio.toWav(inst, wav)
            let (frames, sr, ch) = try Audio.wavInfo(wav)
            ctr["au", default: 0] += 1
            let akey = "\(sid)-au\(ctr["au"]!).wav"
            audioDataBank[akey] = ["sampleRate": .int(sr), "numberOfChannels": .int(ch), "sampleLength": .int(frames)]
            let (atk, at0) = newTrack("audio", "Inst", "#78a0f1", false)
            var at = at0
            var c = clipTpl("audio")
            c["name"] = .string(Py.splitext(Py.basename(inst)).0)
            c["length"] = .double(Double(frames) / Double(sr))
            c["sourceAudioDataKey"] = .string(akey); c["audioDataKey"] = .string(akey); c["audioDataOrder"] = [.string(akey)]
            let k = key("cl")
            at["clipBank"] = .object(JSONObject([(k, c)])); at["clipOrder"] = [.string(k)]
            trackBank[atk] = at
            zip.add("resources/\(akey)", try Data(contentsOf: URL(fileURLWithPath: wav)), mode: 0o644)
        }
        let proj: JSON = ["version": .string(VERSION), "projectName": .string(Py.splitext(Py.basename(out)).0), "tempo": bpmJ,
                          "timeSignature": [numJ, denJ], "loop": [0, 16], "master": ["volume": 1, "pan": 0],
                          "trackBank": .object(trackBank), "trackOrder": .array(trackOrder), "selectedTrackBank": [],
                          "selectedClipBank": [], "selectedNoteBank": [], "audioDataBank": .object(audioDataBank)]
        zip.add("project.json", Data(JSONWriter.compact(proj).utf8))
        try zip.finish().write(to: URL(fileURLWithPath: out))
        return Result(output: out, bpm: bpmJ, timeSignature: [numJ, denJ], tracks: report, problems: verify(proj), audioTool: audioTool)
    }

    /// check what generation depends on, in the written project
    static func verify(_ proj: JSON) -> [String] {
        var bad: [String] = []
        guard let bank = proj["trackBank"]?.object else { return ["no tracks"] }
        for tidJ in proj["trackOrder"]?.array ?? [] {
            guard let tid = tidJ.string, let t = bank[tid], t["type"]?.string == "vocal" else { continue }
            if t["instrument"]?.isNull == false { bad.append("\(t["name"]?.string ?? ""): voice ID set") }
            for cidJ in t["clipOrder"]?.array ?? [] {
                guard let cid = cidJ.string, let c = t["clipBank"]?[cid] else { continue }
                let ns = (c["noteOrder"]?.array ?? []).compactMap { $0.string.flatMap { c["noteBank"]?[$0] } }
                let lo = c["offsetQuarter"]!.number! * PPQ, hi = (c["offsetQuarter"]!.number! + c["length"]!.number!) * PPQ
                let ticks = ns.map { $0["ticks"]!.number! }
                if ns.contains(where: { $0["ticks"]!.number! < lo || $0["ticks"]!.number! + $0["durationTicks"]!.number! > hi }) {
                    bad.append("\(cid): note outside clip")
                }
                if ns.contains(where: { ["", "-"].contains($0["syllable"]?.string ?? "") }) { bad.append("\(cid): empty or '-' syllable") }
                if ticks != ticks.sorted() { bad.append("\(cid): notes not sorted") }
            }
        }
        return bad
    }
}
