# SVP-VFP Converter (macOS)

**Synthesizer V Studio 프로젝트(.svp) ↔ VOX Factory 프로젝트(.vfp) 변환기 — macOS 앱**

[svp-vfp-converter](https://github.com/mint3100/svp-vfp-converter)의 Python 변환 스크립트를 명령줄 없이 쓸 수 있게 만든 macOS 앱입니다.
변환 규칙을 그대로 Swift로 옮겨서, Python·Node.js 없이 동작합니다.

> English summary: A native macOS (SwiftUI) app for the [svp-vfp-converter](https://github.com/mint3100/svp-vfp-converter)
> scripts. It converts between Synthesizer V Studio 2 (`.svp`) and VOX Factory (`.vfp`) projects with the same rules,
> and gives byte-identical results. No Python or Node.js needed. Built with Claude (Anthropic).

---

## 내려받기

[Releases](https://github.com/mint3100/svp-vfp-converter-macos/releases)에서 `SVP-VFP-Converter-<버전>.dmg`를 받으세요.

1. dmg를 열고 `SVP-VFP Converter.app`을 Applications(응용 프로그램) 폴더로 끌어다 놓습니다.
2. **처음 열 때**: Apple 개발자 인증서로 서명하지 않은 앱이라 macOS가 막을 수 있습니다.
   - 앱을 Control-클릭(또는 오른쪽 클릭) → **열기** → **열기**
   - 그래도 안 열리면 **시스템 설정 → 개인정보 보호 및 보안**에서 아래쪽 **그래도 열기**
   - 한 번 열고 나면 다음부터는 그냥 열립니다.

- 지원: macOS 13 이상, Apple Silicon과 Intel 모두(유니버설)
- dmg에는 같은 변환을 터미널에서 실행하는 `svpvfp` 명령줄 도구도 들어 있습니다.

---

## 사용법

1. `.svp` 또는 `.vfp` 파일을 창에 끌어다 놓거나 **파일 열기…**(⌘O)로 엽니다.
   - Finder에서 파일을 앱 아이콘(Dock)으로 끌어다 놓아도 됩니다.
   - 변환 방향은 확장자로 자동으로 정해지고, 위쪽에서 바꿀 수도 있습니다.
2. 옵션을 고릅니다.
   - **SynthV → VOX Factory**: 변환할 트랙, 반주 음원(선택), 가사 언어(자동/한국어/일본어), 템포(자동/직접 입력)
   - **VOX Factory → SynthV**: 짧은 쉼 메우기 길이(기본 60틱 = 32분음표)
3. 저장 위치(입력 파일과 같은 폴더 / 다른 폴더)를 고르고 **변환**을 누릅니다. 같은 이름의 파일이 있으면 덮어쓸지 먼저 묻습니다.
4. 결과가 창 아래에 나옵니다.
   - 트랙별 노트 수, 끄는 노트 수, 구간 수, 경고
   - 최종 점검: 모든 노트가 구간 안에 있는지, 빈 발음이나 `-` 발음이 없는지, 목소리 ID가 비어 있는지
   - **보고서 복사**를 누르면 스크립트가 출력하는 것과 같은 텍스트를 복사합니다.

목소리(보이스)는 일부러 비워 둡니다. 변환한 파일을 VOX Factory나 SynthV에서 연 뒤 목소리만 고르면 됩니다.

### 반주

SynthV → VOX Factory에서 반주를 넣으면, 44.1kHz 스테레오 WAV로 바꿔 `Inst` 트랙으로 0초에 넣습니다.

- [ffmpeg](https://ffmpeg.org)가 설치되어 있으면(`brew install ffmpeg`) 원본 스크립트와 같은 방식으로 변환합니다.
- 없으면 macOS 기본 기능(AVFoundation)으로 변환합니다. 44.1kHz WAV는 결과가 같습니다. mp3 같은 압축 음원은 시작 위치가 수십 ms 다를 수 있습니다.

### 명령줄 도구 `svpvfp`

옵션과 출력이 원본 Python 스크립트(`svp2vfp.py`, `vfp2svp.py`)와 같습니다.

```bash
svpvfp svp2vfp 내곡.svp --inst 반주.mp3      # -o, --tracks, --tempo, --lang ko|ja, --force
svpvfp vfp2svp 내곡.vfp --gap 60             # -o, --force
```

변환 규칙과 각 옵션의 의미, 파일 형식, 문제 해결 기록은 [원본 저장소의 README](https://github.com/mint3100/svp-vfp-converter#readme)에 있습니다.

---

## 직접 빌드하기

필요한 것: macOS 13 이상, Xcode 또는 Command Line Tools(`xcode-select --install`). Xcode 프로젝트 없이 Swift Package로 빌드합니다.

```bash
git clone https://github.com/mint3100/svp-vfp-converter-macos.git
cd svp-vfp-converter-macos
scripts/build-app.sh          # build/SVP-VFP Converter.app, build/svpvfp (유니버설)
scripts/build-app.sh --dmg    # + build/SVP-VFP-Converter-<버전>.dmg
open "build/SVP-VFP Converter.app"
```

개발 중에는 `swift run SVPVFPConverter`(앱), `swift run svpvfp svp2vfp ...`(명령줄)로 바로 실행할 수 있습니다.

### 구성

| 경로 | 내용 |
|---|---|
| `Sources/ConverterCore` | 변환 규칙: `svp2vfp.py`, `vfp2svp.py`, `vf_syllable.js`, wanakana 로마자 변환의 Swift 이식 |
| `Sources/SVPVFPConverter` | 앱 화면 (SwiftUI) |
| `Sources/svpvfp` | 명령줄 도구 |
| `scripts/build-app.sh` | 앱·dmg 빌드 |
| `scripts/parity.py` | 원본 스크립트와 결과 비교 |
| `scripts/make-icon.swift` | 앱 아이콘(`Resources/AppIcon.icns`) 생성 |

---

## 원본 스크립트와 같은 결과인지 확인

`scripts/parity.py`는 같은 파일을 원본 Python 스크립트와 이 앱의 `svpvfp`로 각각 변환해서 비교합니다.
원본 저장소를 옆에 받아 두고 `npm install`을 한 뒤 실행합니다.

```bash
git clone https://github.com/mint3100/svp-vfp-converter.git ../svp-vfp-converter
(cd ../svp-vfp-converter && npm install)
python3 scripts/parity.py 곡1.svp 곡2.vfp ...     # 인자가 없으면 selftest 프로젝트만 비교
```

- 비교하는 것: 출력 텍스트, vfp의 `project.json`(바이트 단위), svp 파일, 꺼낸 음원. 무작위로 만드는 ID는 가리고 비교합니다.
- 일본어 표기와 끄는 노트 처리는 무작위 입력으로 `vf_syllable.js`와 대조합니다.
- 1.0.0의 확인 결과
  - selftest 프로젝트와 실제 곡 68개(svp 63개, vfp 5개, svp → vfp → svp 왕복 포함): 모두 바이트 단위로 같음
  - 반주 넣기(ffmpeg): 같음
  - 일본어 표기 22,042건, 끄는 노트 처리 30,000건: 같음
  - Apple Silicon과 Intel(Rosetta)에서 같은 결과

---

## ⚠️ 비공식 도구입니다

- Dreamtonics(Synthesizer V)나 AudAi(VOX Factory)와 관계없는 **비공식** 도구입니다.
- 공개 문서가 없는 파일 형식을 실제 파일과 앱 동작을 관찰해서 맞춘 것이라, **앱이 업데이트되면 동작하지 않을 수 있습니다.**
- 확인한 버전: Synthesizer V Studio 2 Pro(프로젝트 형식 `version 203`), VOX Factory 2026.11(프로젝트 형식 `0.18.0`)
- 변환 결과는 항상 앱에서 직접 확인하고, 원본 프로젝트는 따로 보관하세요.

## 🤖 Claude로 만들었습니다

원본 스크립트의 Swift 이식, 앱 화면, 결과 비교 스크립트, 이 README는 **Anthropic의 Claude**(Claude Code)와 함께 작성했습니다.

## 라이선스

MIT License.
일본어 변환에 쓰는 [wanakana](https://github.com/WaniKani/WanaKana)(MIT License)의 로마자 변환 부분을 Swift로 옮겨 넣었습니다.
원본 저작권 표시는 `Sources/ConverterCore/Wanakana.swift`에 있습니다.
Synthesizer V는 Dreamtonics, VOX Factory는 AudAi의 상표 또는 제품입니다.
