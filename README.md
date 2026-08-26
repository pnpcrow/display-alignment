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

Inno Setup 6 기반(`installer/display-align.iss`). 사용자별 설치 —
`%LOCALAPPDATA%\Programs\Display Align`에 들어가 **관리자 권한(UAC)이 필요 없고**,
설치 마법사는 **한국어/영어**를 지원한다(시스템 로케일이 기본 선택). 앱이 실행 중이면
네임드 뮤텍스로 감지해 닫기를 안내하고, 설치 후 바로 실행/바탕 화면 바로 가기를
옵션으로 제공한다.

```
winget install JRSoftware.InnoSetup   # 최초 1회 (인스톨러 빌드 도구)
flutter build windows --release
powershell -File tool/make_installer.ps1   # build\installer\DisplayAlign-<버전>.exe
```

버전은 `pubspec.yaml`의 `version`을 따른다.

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
