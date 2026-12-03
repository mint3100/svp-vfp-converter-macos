SVP-VFP Converter — SynthV(.svp) ↔ VOX Factory(.vfp) 변환기

설치
  "SVP-VFP Converter.app"을 옆의 Applications(응용 프로그램) 폴더로 끌어다 놓으세요.

처음 열 때
  Apple 개발자 인증서로 서명하지 않은 앱이라, 처음 열면 macOS가 막을 수 있습니다.
  - 앱을 Control-클릭(또는 오른쪽 클릭) → "열기" → "열기"
  - 그래도 안 열리면: 시스템 설정 → 개인정보 보호 및 보안 → 아래쪽 "그래도 열기"
  한 번 열고 나면 다음부터는 그냥 열립니다.

사용법
  .svp 또는 .vfp 파일을 창에 끌어다 놓고, 옵션을 고른 뒤 "변환"을 누르세요.
  변환 결과(트랙별 노트 수, 경고, 최종 점검)가 창 아래에 나옵니다.

명령줄 도구
  svpvfp는 같은 변환을 터미널에서 실행하는 도구입니다(선택).
    svpvfp svp2vfp 내곡.svp --inst 반주.mp3
    svpvfp vfp2svp 내곡.vfp

반주를 넣을 때 ffmpeg가 설치되어 있으면 원본 스크립트와 같은 방식으로 변환합니다.
없으면 macOS 기본 기능으로 변환합니다(mp3는 시작 위치가 수십 ms 다를 수 있음).

비공식 도구입니다. Dreamtonics(Synthesizer V), AudAi(VOX Factory)와 관계없습니다.
변환 결과는 항상 앱에서 직접 확인하고, 원본 프로젝트는 따로 보관하세요.
https://github.com/mint3100/svp-vfp-converter
