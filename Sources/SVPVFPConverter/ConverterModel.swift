import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ConverterCore

enum Direction: String, CaseIterable, Identifiable {
    case svpToVfp, vfpToSvp
    var id: String { rawValue }
    var title: String { self == .svpToVfp ? "SynthV → VOX Factory" : "VOX Factory → SynthV" }
    var inputExt: String { self == .svpToVfp ? "svp" : "vfp" }
    var outputExt: String { self == .svpToVfp ? "vfp" : "svp" }
}

enum Language: String, CaseIterable, Identifiable {
    case auto, ko, ja
    var id: String { rawValue }
    var title: String { ["auto": "자동 (가사로 판별)", "ko": "한국어", "ja": "일본어"][rawValue]! }
}

struct TrackChoice: Identifiable {
    let id: Int
    let name: String
    let notes: Int
    let muted: Bool
    var selected: Bool
}

/// what the app shows after a conversion
struct Summary {
    struct Row: Identifiable {
        let id = UUID()
        let name: String, language: String
        let notes: Int, holds: Int
        let detail: String
        let warnings: Int
    }
    let output: URL
    let extraFiles: [URL]
    let headline: String
    let rows: [Row]
    let warnings: [String]
    let problems: [String]
    let report: String
}

@MainActor
final class ConverterModel: ObservableObject {
    static let shared = ConverterModel()

    // input
    @Published var input: URL?
    @Published var direction: Direction = .svpToVfp
    @Published var inputInfo = ""
    @Published var inputError: String?
    @Published var svTracks: [TrackChoice] = []
    @Published var vfTracks: [VfpToSvp.VFTrack] = []
    private var inspection: SvpToVfp.Inspection?

    // svp -> vfp options
    @Published var instrumental: URL?
    @Published var autoTempo = true
    @Published var tempo: Double = 120
    @Published var language: Language = .auto
    // vfp -> svp options
    @Published var gap = 60

    // output
    @Published var saveBesideInput = true
    @Published var folder: URL?

    // state
    @Published var running = false
    @Published var summary: Summary?
    @Published var failure: String?
    @Published var askOverwrite = false

    let ffmpeg = Audio.findFFmpeg()

    var inputMatchesDirection: Bool { input?.pathExtension.lowercased() == direction.inputExt }

    var outputURL: URL? {
        guard let input, inputMatchesDirection else { return nil }
        let dir = saveBesideInput ? input.deletingLastPathComponent() : folder
        guard let dir else { return nil }
        return dir.appendingPathComponent(input.deletingPathExtension().lastPathComponent).appendingPathExtension(direction.outputExt)
    }

    var canConvert: Bool {
        guard !running, outputURL != nil, inputError == nil else { return false }
        if direction == .svpToVfp { return svTracks.contains { $0.selected } && (autoTempo || tempo > 0) }
        return true
    }

    var selectedTrackNames: [String]? {
        guard let inspection else { return nil }
        let chosen = svTracks.filter(\.selected).map(\.name)
        // the default selection (every unmuted track with notes) is passed as "no --tracks", as the script does
        return Set(chosen) == Set(inspection.defaultSelection) && chosen.count == inspection.defaultSelection.count ? nil : chosen
    }

    var autoTempoText: String {
        guard let inspection else { return "" }
        guard let bpm = inspection.mainTempo(selected: selectedTrackNames) else { return "트랙을 고르세요" }
        let changes = inspection.tempos.count > 1 ? " · 템포 변화 \(inspection.tempos.count)개 중 노래가 가장 많은 구간" : ""
        return "\(Self.bpmText(bpm)) BPM\(changes)"
    }

    static func bpmText(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v) }

    // MARK: - input

    func chooseInput() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["svp", "vfp"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsOtherFileTypes = true
        panel.canChooseDirectories = false
        panel.message = "변환할 SynthV(.svp) 또는 VOX Factory(.vfp) 프로젝트를 고르세요"
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }

    func load(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        guard ext == "svp" || ext == "vfp" else {
            failure = "\(url.lastPathComponent): .svp 또는 .vfp 파일만 변환할 수 있습니다."
            return
        }
        input = url
        direction = ext == "svp" ? .svpToVfp : .vfpToSvp
        summary = nil; failure = nil; inputError = nil
        svTracks = []; vfTracks = []; inspection = nil; inputInfo = ""
        do {
            if ext == "svp" {
                let ins = try SvpToVfp.inspect(url.path)
                inspection = ins
                let defaults = Set(ins.defaultSelection)
                svTracks = ins.tracks.enumerated().filter { $0.element.noteCount > 0 }.map {
                    TrackChoice(id: $0.offset, name: $0.element.name, notes: $0.element.noteCount, muted: $0.element.mute,
                                selected: defaults.contains($0.element.name) && !$0.element.mute)
                }
                if let bpm = ins.mainTempo(selected: nil) { tempo = bpm.rounded() }
                let tempos = ins.tempos.count > 1 ? "템포 \(ins.tempos.count)개 (\(ins.tempos.map(Self.bpmText).joined(separator: ", ")))"
                                                  : "템포 \(ins.tempos.first.map(Self.bpmText) ?? "?")"
                inputInfo = "SynthV 프로젝트 · 트랙 \(ins.tracks.count)개 (노트 있는 트랙 \(svTracks.count)개) · \(tempos) · \(ins.meter)박자"
                if svTracks.isEmpty { inputError = "노트가 있는 트랙이 없습니다." }
            } else {
                vfTracks = try VfpToSvp.readTracks(url.path)
                let vocal = vfTracks.filter { $0.type == "vocal" }, audio = vfTracks.filter { $0.type == "audio" }
                inputInfo = "VOX Factory 프로젝트 · 보컬 트랙 \(vocal.count)개 (노트 \(vocal.reduce(0) { $0 + $1.notes })개)"
                    + (audio.isEmpty ? "" : " · 오디오 트랙 \(audio.count)개")
            }
        } catch {
            inputError = error.localizedDescription
        }
    }

    func chooseInstrumental() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.message = "VOX Factory 프로젝트에 'Inst' 트랙으로 넣을 반주 음원을 고르세요"
        if panel.runModal() == .OK { instrumental = panel.url }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "선택"
        panel.message = "변환한 파일을 저장할 폴더를 고르세요"
        if panel.runModal() == .OK, let url = panel.url { folder = url; saveBesideInput = false }
    }

    // MARK: - converting

    func convertTapped() {
        guard let out = outputURL else { return }
        if FileManager.default.fileExists(atPath: out.path) { askOverwrite = true } else { convert() }
    }

    func convert() {
        guard let input, let out = outputURL else { return }
        running = true; summary = nil; failure = nil
        let dir = direction
        let opts = SvpToVfp.Options(inst: instrumental?.path, tracks: selectedTrackNames,
                                    tempo: autoTempo ? nil : tempo, lang: language == .auto ? nil : language.rawValue)
        let gap = Double(gap)
        Task.detached(priority: .userInitiated) {
            let result: Result<Summary, Error> = Result {
                dir == .svpToVfp
                    ? Self.summarize(try SvpToVfp.convert(input: input.path, output: out.path, options: opts))
                    : Self.summarize(try VfpToSvp.convert(input: input.path, output: out.path, gap: gap))
            }
            await MainActor.run {
                self.running = false
                switch result {
                case .success(let s): self.summary = s
                case .failure(let e): self.failure = e.localizedDescription
                }
            }
        }
    }

    nonisolated static func summarize(_ r: SvpToVfp.Result) -> Summary {
        let rows = r.tracks.map { t in
            Summary.Row(name: t.name, language: t.language == "ko" ? "한국어" : "일본어", notes: t.notes, holds: t.holds,
                        detail: "구간 \(t.clips.count)개", warnings: t.warnings.count)
        }
        let warnings = r.tracks.flatMap { t in t.warnings.map { "[\(t.name)] " + Py.strip($0) } }
        let audio = r.audioTool.map { " · 반주 변환: \($0)" } ?? ""
        return Summary(output: URL(fileURLWithPath: r.output), extraFiles: [],
                       headline: "VOX Factory \(SvpToVfp.VERSION) · 템포 \(Py.str(r.bpm)) · 박자 \(Py.repr(r.timeSignature)) · 목소리 비움\(audio)",
                       rows: rows, warnings: warnings, problems: r.problems, report: r.text)
    }

    nonisolated static func summarize(_ r: VfpToSvp.Result) -> Summary {
        let names = ["korean": "한국어", "japanese": "일본어", "english": "영어", "mandarin": "중국어"]
        var rows = r.vocals.map { v -> Summary.Row in
            var d: [String] = []
            if v.trimmed > 0 { d.append("겹침 \(v.trimmed)개 자름") }
            if v.joined > 0 { d.append("+/- \(v.joined)개 이음") }
            if v.closed > 0 { d.append("짧은 쉼 \(v.closed)개 메움") }
            if v.pitchPoints > 0 { d.append("피치 포인트 \(v.pitchPoints)개 제외") }
            return Summary.Row(name: v.name, language: names[v.language] ?? (v.language.isEmpty ? "-" : v.language),
                               notes: v.notes, holds: v.holds, detail: d.joined(separator: ", "), warnings: v.warnings.count)
        }
        rows += r.audio.map { a in
            Summary.Row(name: a.name, language: "오디오", notes: 0, holds: 0,
                        detail: "\(Py.basename(a.file)) (\(String(format: "%.1f", a.duration))초, \(String(format: "%.2f", a.offsetSeconds))초부터)",
                        warnings: 0)
        }
        let warnings = r.vocals.flatMap { $0.warnings }
        return Summary(output: URL(fileURLWithPath: r.output), extraFiles: r.audio.map { URL(fileURLWithPath: $0.file) },
                       headline: "SynthV 프로젝트 버전 203 · 템포 \(Py.str(r.bpm)) · 박자 \(Py.str(r.meter.0))/\(Py.str(r.meter.1)) · 목소리 비움",
                       rows: rows, warnings: warnings, problems: [], report: r.text)
    }

    func revealOutput() {
        guard let s = summary else { return }
        NSWorkspace.shared.activateFileViewerSelecting([s.output] + s.extraFiles)
    }

    func copyReport() {
        guard let s = summary else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s.report, forType: .string)
    }
}
