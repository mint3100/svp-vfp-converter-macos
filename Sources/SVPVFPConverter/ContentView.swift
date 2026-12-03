import SwiftUI
import ConverterCore

struct ContentView: View {
    @EnvironmentObject var model: ConverterModel
    @State private var dropTargeted = false

    var body: some View {
        Form {
            Section { DropZone(targeted: dropTargeted) }

            Section("변환 방향") {
                Picker("방향", selection: $model.direction) {
                    ForEach(Direction.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if model.input != nil && !model.inputMatchesDirection {
                    Label("이 방향에는 .\(model.direction.inputExt) 파일이 필요합니다.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }

            if model.inputMatchesDirection && model.inputError == nil {
                if model.direction == .svpToVfp { SvpOptions() } else { VfpOptions() }
            }

            Section("저장 위치") {
                Picker("저장 위치", selection: $model.saveBesideInput) {
                    Text("입력 파일과 같은 폴더").tag(true)
                    Text("다른 폴더").tag(false)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                if !model.saveBesideInput {
                    HStack {
                        Text(model.folder?.path ?? "폴더를 고르세요")
                            .foregroundStyle(model.folder == nil ? .secondary : .primary)
                            .lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("폴더 선택…") { model.chooseFolder() }
                    }
                }
                if let out = model.outputURL {
                    LabeledContent("출력 파일") {
                        Text(out.lastPathComponent).textSelection(.enabled)
                    }
                    if FileManager.default.fileExists(atPath: out.path) {
                        Text("같은 이름의 파일이 이미 있습니다. 변환하면 덮어쓸지 묻습니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Spacer()
                    if model.running { ProgressView().controlSize(.small) }
                    Button { model.convertTapped() } label: {
                        Label("변환", systemImage: "arrow.triangle.2.circlepath").frame(minWidth: 90)
                    }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                    .disabled(!model.canConvert)
                }
            }

            if let failure = model.failure {
                Section {
                    Label(failure, systemImage: "xmark.octagon.fill")
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
            }
            if let s = model.summary { SummaryView(summary: s) }
        }
        .formStyle(.grouped)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            model.load(url)
            return true
        } isTargeted: { dropTargeted = $0 }
        .confirmationDialog("같은 이름의 파일이 이미 있습니다. 덮어쓸까요?", isPresented: $model.askOverwrite) {
            Button("덮어쓰기", role: .destructive) { model.convert() }
            Button("취소", role: .cancel) {}
        } message: {
            Text(model.outputURL?.path ?? "")
        }
    }
}

struct DropZone: View {
    @EnvironmentObject var model: ConverterModel
    let targeted: Bool

    var body: some View {
        VStack(spacing: 10) {
            if let input = model.input {
                HStack(spacing: 12) {
                    Image(systemName: input.pathExtension.lowercased() == "svp" ? "music.note.list" : "waveform")
                        .font(.system(size: 28))
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(input.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
                        if let err = model.inputError {
                            Text(err).font(.callout).foregroundStyle(.red)
                        } else {
                            Text(model.inputInfo).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("다른 파일…") { model.chooseInput() }
                }
            } else {
                Image(systemName: "square.and.arrow.down.on.square")
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
                Text(".svp 또는 .vfp 파일을 여기에 끌어다 놓으세요").font(.headline)
                Button("파일 열기…") { model.chooseInput() }
            }
        }
        .frame(maxWidth: .infinity, minHeight: model.input == nil ? 130 : 56)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(targeted ? Color.accentColor : Color.secondary.opacity(0.35),
                              style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: model.input == nil ? [6, 4] : []))
        )
    }
}

struct SvpOptions: View {
    @EnvironmentObject var model: ConverterModel

    var body: some View {
        Section {
            ForEach($model.svTracks) { $t in
                Toggle(isOn: $t.selected) {
                    HStack {
                        Text(t.name)
                        if t.muted { Text("음소거").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Text("노트 \(t.notes)개").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
        } header: {
            Text("변환할 트랙")
        } footer: {
            Text("기본: 노트가 있고 음소거되지 않은 모든 트랙").font(.caption).foregroundStyle(.secondary)
        }

        Section("옵션") {
            LabeledContent("반주 (선택)") {
                HStack {
                    if let inst = model.instrumental {
                        Text(inst.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Button { model.instrumental = nil } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless).help("반주 빼기")
                    } else {
                        Text("없음").foregroundStyle(.secondary)
                    }
                    Button("선택…") { model.chooseInstrumental() }
                }
            }
            if model.instrumental != nil {
                Text(model.ffmpeg != nil
                     ? "ffmpeg로 44.1kHz 스테레오 WAV로 바꿔 0초에 넣습니다 (스크립트와 같은 결과)."
                     : "ffmpeg가 없어 macOS 기본 기능(AVFoundation)으로 바꿉니다. 44.1kHz WAV는 스크립트와 같고, mp3 등은 시작 위치가 수십 ms 다를 수 있습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker("가사 언어", selection: $model.language) {
                ForEach(Language.allCases) { Text($0.title).tag($0) }
            }
            Toggle("템포 자동", isOn: $model.autoTempo)
            if model.autoTempo {
                LabeledContent("사용할 템포") { Text(model.autoTempoText).foregroundStyle(.secondary) }
            } else {
                LabeledContent("템포 (BPM)") {
                    TextField("BPM", value: $model.tempo, format: .number)
                        .frame(width: 90)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
    }
}

struct VfpOptions: View {
    @EnvironmentObject var model: ConverterModel

    static func gapName(_ g: Int) -> String {
        switch g {
        case 0: return "메우지 않음"
        case 60: return "32분음표 (기본)"
        case 120: return "16분음표"
        case 240: return "8분음표"
        case 480: return "4분음표"
        default: return String(format: "%.3g박", Double(g) / 480)
        }
    }

    var body: some View {
        Section {
            Stepper(value: $model.gap, in: 0...1920, step: 30) {
                LabeledContent("짧은 쉼 메우기") {
                    Text("\(model.gap)틱 이하 · \(Self.gapName(model.gap))").monospacedDigit()
                }
            }
        } header: {
            Text("옵션")
        } footer: {
            Text("SynthV가 여는 순간 띄우는 정리 경고창을 막기 위해, 이 길이 이하의 쉼은 앞 노트를 늘려 메웁니다. 반주 같은 오디오 트랙은 svp 옆에 따로 꺼내 연결합니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
