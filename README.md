# Display Align — 모니터 정렬 관리 앱

Windows 11 이상에서 모니터 배치(위치·회전·해상도·주 모니터)를 편집·저장하고,
연결/분리·슬립 복귀·재부팅으로 배치가 깨졌을 때 자동으로 복원하는 데스크톱 앱.
**Flutter(Dart) + Material 3** 기반이며, Win32 API는 `dart:ffi`로 직접 호출한다.

<!-- 툰 이미지가 준비되면 주석을 풀고 사용한다 (프롬프트: docs/toon-prompts.md)
## 왜 필요한가요?

**[1편] 매번 다시 맞추는 정렬** — PC를 켜고 모니터를 연결했더니 배치가
어긋나 커서가 화면에 걸리고, 결국 제어판에서 정렬을 다시 맞추게 된다.

| 컷 1 | 컷 2 | 컷 3 | 컷 4 |
|---|---|---|---|
| ![PC 전원](docs/images/toon-ep1-1.png) | ![모니터 연결](docs/images/toon-ep1-2.png) | ![커서가 걸림](docs/images/toon-ep1-3.png) | ![수동 재정렬](docs/images/toon-ep1-4.png) |

**[2편] Display Align이 알아서** — 모니터를 연결하는 순간 저장된 배치로
자동 복원하고, 알림으로 알려준다. 이전처럼 바로 작업을 계속.

| 컷 1 | 컷 2 | 컷 3 | 컷 4 |
|---|---|---|---|
| ![PC 전원](docs/images/toon-ep2-1.png) | ![모니터 연결](docs/images/toon-ep2-2.png) | ![자동 복원 알림](docs/images/toon-ep2-3.png) | ![이어서 작업](docs/images/toon-ep2-4.png) |
-->

## 기능

- **현재 상태 조회** — 활성 모니터 열거(위치/크기/회전/주사율/주 모니터)와
  EDID 기반 안정 식별(제조사+제품코드+시리얼). GDI 표시 이름(`\\.\DISPLAY1`)은
  세션 내 조인용으로만 사용.
- **정렬 편집 캔버스** — 드래그 이동, 가장자리/중앙 **자석 스냅**(가이드라인 표시),
  겹침 자동 방지, **키보드 미세 조정**(화살표 1px · Shift 10px · Ctrl 스냅 점프 · Enter 적용),
  우클릭 메뉴(주 모니터 설정 / 90° 회전 / 식별 정보).
- **템플릿** — 현재 배치를 이름 붙여 저장(JSON, 주 모니터 기준 상대 오프셋),
  목록에서 적용 가능성 실시간 표시(구성 일치/부분 일치/불가), 원클릭 적용.
- **자동 복원(워치독)** — `WM_DISPLAYCHANGE`/`WM_DEVICECHANGE` 이벤트 수신 →
  디바운스(1.5s) → 활성 템플릿과 비교 → **불일치 시에만** 재적용(CDS_TEST 선행,
  적용 후 verify 루프, 쿨다운/자기 적용 가드/연속 실패 정지).
- **상주** — 트레이 아이콘(열기/즉시 복원/자동 복원 토글/종료), 창 닫기=트레이 숨김,
  싱글 인스턴스(네임드 뮤텍스), 시작 프로그램 등록(옵션).
- **되돌리기** — 적용 직전 상태 스냅샷으로 1단계 실행 취소.
- **창 크기 프리셋 오버레이(안 A)** — 활성 창 타이틀바 보조 버튼(`[◫]`, 최소화 버튼 왼쪽) 및 전역 단축키(`Win+Alt+S`), 미니 모니터 비율 미리보기 플라이아웃, 프리셋 정렬(사용자 지정 드래그·화살표 / 크기순 / 가로순 / 이름순), 화면 비율 기반 너비·높이 자동 계산, DWM 외곽선 기준 리사이즈 및 모니터 작업 영역 내 위치 유지.
- **실시간 자석 창 스냅(S2)** — 창 드래그 중 주변 창 외곽선 및 모니터 작업 영역 경계에 실시간 자석 흡착(시안 가이드라인 표시, `Alt` 홀드 시 일시 해제, 제외 앱 지정).

## 요구 사항

- Windows 11+ (PerMonitorV2 DPI — Flutter 기본 러너 매니페스트로 충족)
- Flutter 3.44 이상, Visual Studio Build Tools(C++ 워크로드)

## 빌드/실행

```
flutter pub get
flutter run -d windows          # 개발 실행
flutter build windows --release # build\windows\x64\runner\Release\display_alignment.exe
flutter test                    # 단위 테스트 (스냅/매칭/EDID/저장소)
dart run tool/probe_displays.dart   # 개발용 Win32 열거 프로브
```

### 인스톨러

**RS Installer Studio 0.13.0+**(`installer/installer.json`, `installer/hooks.js`) 기반.
사용자별 설치 — `%LOCALAPPDATA%\Programs\Display Align`에 들어가 **관리자 권한(UAC)이 필요 없고**,
설치 마법사는 **한국어/영어**를 지원한다(Windows 표시 언어 자동 감지 + 첫 화면 드롭다운 전환).
한 번의 빌드로 서명된 **EXE와 MSI를 함께** 생성하며, 업데이트/재설치/복구/롤백 및
`--autoupdate` 시 실행 중인 앱에 `WM_CLOSE`로 정상 종료를 요청한 뒤 교체·재실행한다.
설치 완료 화면에서 **바탕화면 아이콘**과 **시스템 시작 시 자동 실행(`--hidden`)** 옵션을 제공한다.

```
flutter build windows --release
powershell -ExecutionPolicy Bypass -File tool/make_installer.ps1            # build\installer\DisplayAlign-Setup-<버전>.exe + .msi
powershell -ExecutionPolicy Bypass -File tool/make_installer.ps1 -ExeOnly   # EXE만 빌드
```

- 버전은 `pubspec.yaml`의 `version`(`x.y.z`, `+build` 제외)을 따른다.
- 로컬 개발 서명 키(`installer/.rs-installer/signing.pfx.dpapi`)는 **Git에 커밋하지 않되 로컬에 유지**해야
  이후 버전 업데이트 시 동일 게시자 서명으로 인식된다. 정식 배포 시에는 `RSI_SIGN_THUMBPRINT`,
  `RSI_TIMESTAMP_URL` 환경 변수를 설정한다.
- **기존 Inno Setup 자동 전환(`migrations`)**: RS Installer 0.13.0의 선언형 `migrations` 규칙으로
  기존 `{9F6C2A81-4B3E-4D57-9A2C-1E8B7D60C5F4}_is1` 설치(`Display Align 버전 0.1.3`)를 자동 탐지한다.
  새 `DisplayAlign-Setup-<버전>.exe` 또는 `.msi`를 실행하면 전환 동의 화면이 표시되며,
  등록된 `unins000.exe`를 `/SILENT /NORESTART`로 정리한 뒤 RS Installer 관리 체제로 인수한다
  (`%APPDATA%`의 템플릿·설정·로그는 유지됨). 구버전(2026-08 빌드)이 트레이에서 실행 중이면
  전환 진행 전에 트레이에서 먼저 종료해 두는 것이 깔끔하다.

## 문서

| 문서 | 내용 |
|---|---|
| [docs/01-research.md](docs/01-research.md) | 기술 조사 보고서 (Win32 API·EDID 식별·감시·실증 결과·크로스플랫폼 예비) |
| [docs/02-tech-stack.md](docs/02-tech-stack.md) | 기술 선정 (Flutter 채택 근거, 패키지 버전) |
| [docs/03-risk-analysis.md](docs/03-risk-analysis.md) | 리스크 분석 (R1~R11 + 완화책) |
| [docs/04-architecture.md](docs/04-architecture.md) | 아키텍처·모듈 구조·매칭 알고리즘·상태머신 |
| [docs/05-manual-tests.md](docs/05-manual-tests.md) | 수동 테스트 체크리스트 |

## 구조 (요약)

```
lib/
  core/
    models.dart            # OS 중립 모델 (MonitorInfo, LayoutTemplate, ...)
    edid.dart              # EDID 파서 (순수 함수)
    display_backend.dart   # 백엔드 추상 인터페이스 (+ capabilities)
    backend_windows.dart   # Win32 구현: 열거/EDID/적용(CDS NORESET 패턴+verify)
    template_match.dart    # 구성 매칭 (exact/subset/none/ambiguous)
    template_store.dart    # JSON 저장소 (원자적 쓰기)
    watchdog.dart          # 감시 상태머신 (디바운스/쿨다운/자기적용 가드)
    snap.dart              # 자석 스냅 엔진 (순수 함수)
    app_state.dart         # 전역 상태 오케스트레이터
    tray_controller.dart   # 트레이/창 수명
  ui/                      # Material 3 화면 (대시보드/템플릿/설정/캔버스)
windows/runner/flutter_window.cpp  # 이벤트 중계 (유일한 C++ 수정)
```

macOS/Linux는 `DisplayBackend` 인터페이스 뒤에 구현체만 추가하는 구조로
확장 가능하게 설계되어 있다 (docs/01 §4 참조).

## 알려진 제약 (의도적 범위)

- 모니터별 **DPI 배율 변경은 공개 API가 없어** 복원 항목에서 제외 (위치/회전/해상도/주사율/주 모니터만).
- EDID 시리얼이 없는 동일 모델 다중 연결은 포트 기반 fallback 매칭되며,
  매칭이 유일하지 않으면 자동 적용이 중단되고 사용자 확인을 요청한다.
- 복제(duplicate) 모드의 다중 모니터가 한 어댑터에 걸린 경우 첫 모니터만 다룬다.
