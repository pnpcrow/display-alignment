# 04. 아키텍처 및 구현 설계

- 작성일: 2026-08-25
- 제품명(작업명): **Display Align** (내부: display_alignment)

---

## 1. 전체 구조

```
┌────────────────────────────────────────────────────────┐
│ Flutter UI (Material 3, 100% 공통 코드)                  │
│  정렬 캔버스 │ 템플릿 관리 │ 설정 │ 트레이 연동           │
├────────────────────────────────────────────────────────┤
│ 앱 서비스 계층 (Dart, OS 중립)                           │
│  Watchdog(감시/복원) │ TemplateStore │ SnapEngine │ i18n │
├────────────────────────────────────────────────────────┤
│ DisplayBackend 추상 인터페이스 (Dart)                    │
│   ├ WindowsDisplayBackend  ← 이번 구현 (win32 FFI)      │
│   ├ (향후) MacOSDisplayBackend (CoreGraphics FFI)       │
│   └ (향후) LinuxDisplayBackend (XRandR FFI)             │
├────────────────────────────────────────────────────────┤
│ Windows 러너 (C++) — 최소 수정                          │
│   WM_DISPLAYCHANGE / WM_DEVICECHANGE → EventChannel 중계 │
│   RegisterDeviceNotification(GUID_DEVINTERFACE_MONITOR) │
└────────────────────────────────────────────────────────┘
```

## 2. 디렉터리/파드 레이아웃

```
lib/
  main.dart                     초기화, 싱글 인스턴스, 트레이, 윈도우 관리
  app.dart                      MaterialApp(M3 테마), NavigationRail 셸
  core/
    models.dart                 MonitorInfo, MonitorMode, LayoutSpec (OS 중립)
    display_backend.dart        추상 인터페이스 + capabilities
    backend_windows.dart        Win32 구현 (열거/EDID/적용)
    apply_layout.dart           레이아웃 적용 절차(검증→등록→적용→verify)
    template_store.dart         템플릿/설정 저장·로드 (원자적 쓰기)
    template_match.dart         매칭 알고리즘 (순수 함수 — 단위테스트 대상)
    watchdog.dart               이벤트 감시→디바운스→비교→자동복원 상태머신
    events.dart                 러너 EventChannel 브리지 + 폴링 폴백
    edid.dart                   EDID 파서 (순수 함수)
    snap.dart                   자석 스냅 계산 (순수 함수 — 단위테스트 대상)
  ui/
    pages/dashboard_page.dart   현재 배치 + 캔버스 + 적용/되돌리기
    pages/templates_page.dart   템플릿 목록/생성/적용/삭제/활성화
    pages/settings_page.dart    자동복원, 시작프로그램, 언어 등
    widgets/monitor_canvas.dart 정렬 캔버스(드래그/스냅/키보드)
    widgets/monitor_chip.dart   모니터 식별 배지(번호/모델/신원 경고)
    widgets/apply_fab.dart 등
  i18n/strings.dart             ko/en 문자열
windows/runner/flutter_window.cpp  이벤트 중계 추가 (유일한 C++ 수정)
test/
  template_match_test.dart / snap_test.dart / edid_test.dart / store_test.dart
tool/probe_displays.dart        개발용 Win32 프로브 (실증 도구)
```

## 3. 데이터 모델

```dart
/// OS 중립 모니터 스냅샷 (읽기 결과)
class MonitorInfo {
  final String identityKey;      // "edid:AYA-0109-539169026"
  final String? fallbackKey;     // "instance:DISPLAY\\AYA0109\\5&b3fed07&0&UID256"
  final String displayName;      // "AYANEOFHD" / "ZEUSLAP TYPEC" / 모델명 없으면 Generic
  final String deviceName;       // "\\.\DISPLAY1" (세션 내 조인 전용)
  final int x, y;                // 데스크톱 좌표(물리 픽셀, 회전 반영)
  final int width, height;       // 회전 반영된 크기
  final int orientation;         // 0=가로,1=90,2=180,3=270
  final int frequency;           // Hz
  final bool isPrimary;
  final bool identityIsReliable; // EDID 시리얼 확보 여부 (false=포트 기반)
}

/// 템플릿 1개
class MonitorTemplateEntry {
  final String identityKey, fallbackKey, displayName;
  final int offsetX, offsetY;    // 앵커(템플릿 주 모니터) 기준 상대 위치
  final int width, height, orientation, frequency;
  final bool isPrimary;
}
class LayoutTemplate {
  final String id, name; final DateTime createdAt;
  final int schemaVersion;
  final List<MonitorTemplateEntry> monitors; // 주 모니터 1개 포함, isPrimary=true
}
```

**상대 오프셋 저장 규칙**: 템플릿 저장 시 주 모니터의 현재 (x,y)를 원점으로 각 모니터 상대좌표
계산해 저장. 적용 시 현재 주 모니터의 실제 위치를 원점으로 재기준(rebase)하여 절대 좌표 복원.

## 4. 매칭 알고리즘 (template_match.dart — 순수 함수)

적용 가능 판정은 3단계:

```
1단계 신원 매칭: 템플릿 각 entry.identityKey ↔ 현재 모니터 identityKey 집합
   - EDID 키 우선, 없으면 fallbackKey
   - 결과: 완전일치(모든 entry 매칭+남는 모니터 없음=exact) / 부분(템플릿 ⊂ 현재) /
     불일치(템플릿에 없는 모니터가 요구됨)
2단계 유일성 검사: 매칭이 1:1로 유일한가 (동일 키 다중 → R3 방어)
3단계 결과 통보:
   - exact  → "구성 일치 — 적용 가능" (자동복원 대상)
   - subset → "부분 일치 — 수동 적용만" (자동복원은 하지 않는다)
   - none   → "장치 구성이 다름 — 적용 불가" (요구사항 F4)
```

적용 시 재기준: `abs = template.anchor + entry.offset` (anchor = 현재 주 모니터 좌표).
검증: 겹침 없음, 모든 모니터가 하나의 연결 성분(인접 그래프) → 위반 시 미세 조정(1px 겹침 해소) 후 적용.

## 5. 적용 절차 (apply_layout.dart)

```
validateLayout(target)            // 겹침/주모니터(0,0)/연결성
for m in monitors (주 모니터 마지막):
    devmode = EnumDisplaySettingsEx(current) 복제
    set dmFields = DM_POSITION|DM_PELSWIDTH|DM_PELSHEIGHT|DM_DISPLAYORIENTATION|
                   DM_DISPLAYFREQUENCY|DM_BITSPERPEL
    if orientation ∈ {90,270}: w,h 스왑
    ChangeDisplaySettingsEx(m.device, &dm, NULL, CDS_TEST, NULL)  → 실패 시 중단 보고
    ChangeDisplaySettingsEx(m.device, &dm, NULL, CDS_UPDATEREGISTRY|CDS_NORESET, NULL)
    if isPrimary: flags |= CDS_SET_PRIMARY
ChangeDisplaySettingsEx(NULL, NULL, NULL, 0, NULL)               // 일괄 적용
verifyLoop(최대 3회): 재열거 → 목표와 비교 → 불일치 시 재적용
```

주 모니터를 마지막에 CDS_SET_PRIMARY로 처리하면 나머지 상대좌표가 자연스럽게 재기준된다.

verify와 일치 판정의 위치 비교는 2px 허용 오차(`kPositionTolerance`,
models.dart)를 둔다 — 일부 드라이버(AYANEO 가상 데스크톱 등)가 요청 좌표를
인접 픽셀로 반올림하기 때문. 정확 일치만 인정하면 물리적으로 복원이
완료돼도 영구 실패하고, 감시가 이를 끝없이 재시도하게 된다.

자기 적용 가드는 적용 **시작 전에** 걸고(`notifyAppliedExternally` 선행
호출) 성공 후 재차 건다 — 적용이 유발한 디스플레이 이벤트가 디바운스
끝에 아직 진행 중인 적용과 이중 적용으로 충돌하는 것을 막는다.

## 6. 감시 상태머신 (watchdog.dart)

```
시작(활성 템플릿 + 설정 on) ──2초 안정 대기──▶ 즉시 비교·복원   ← 시작 즉시 복원
Idle ──이벤트 수신──▶ Debouncing(1.5s, 재이벤트마다 리셋)
      Debouncing ──▶ Comparing: 열거 vs 활성 템플릿(매칭 exact인 것)
          ├─ 일치 → Idle (기록만)
          └─ 불일치 ──▶ Applying(쿨다운 체크) ──▶ 성공: Idle + 트레이 알림 "복원됨"
                                            └── 실패 3회 → AutoRestoreDisabled + 알림
자기 적용 방지: apply 성공 시각 기록, 5초 내 이벤트는 무시
폴링 폴백: 30초 주기 Comparing 1회 (러너 이벤트 누락 대비, R6)
```

시작 즉시 복원: 부팅/자동시작 직후 디스플레이 열거가 안정되기를 2초 기다린 뒤
활성 템플릿과 비교하여 불일치면 바로 재적용한다(설정 `startupRestore`, 기본 on).

연속 실패 정지(AutoRestoreDisabled)는 대시보드에 경고 칩으로 노출되고,
탭하면 `Watchdog.resume()`(실패 카운트 초기화 + 즉시 재검사)로 재가동한다.
복원 실패 이벤트에서도 대시보드 배치는 갱신한다(부분 적용 반영).

## 7. 정렬 캔버스 (UI, F6)

- `InteractiveViewer`는 **변환 렌더러로만** 사용(pan/scale 비활성) — 제스처 경합 방지.
  입력은 `Listener`가 원시 포인터 이벤트로 직접 판정한다:
  - 프라이머리 프레스 + 모니터 히트 → 모니터 드래그(프레스 즉시 선택)
  - 프라이머리 프레스 + 빈 공간 / 미들 버튼 → 캔버스 팬
  - 휠 → 커서 고정 줌
  - 이동 없는 업 → 클릭(빈 공간이면 선택 해제)
  - 세컨더리 클릭 → 컨텍스트 메뉴(주 모니터/회전/식별 정보)
- 화면↔월드(데스크톱 물리 픽셀) 좌표 변환은 캔버스가 전담하며, 페인터 내부
  패딩 오프셋까지 포함해 히트 테스트와 일치시킨다 (`test/monitor_canvas_test.dart`로 회귀 검증)
- **자석 스냅(snap.dart, 순수 함수)**: 이동 중인 사각형과 나머지 사각형 + 캔버스 원점에 대해
  - 후보선: 각 모니터의 left/centerX/right, top/centerY/bottom
  - 축별 최소 거리 후보가 임계값(기본 24px 월드) 이내면 흡착 + 가이드라인 렌더
  - 겹침 방지: 스냅 후 다른 모니터와 겹치면 가장 가까운 비겹침 위치로 밀어냄
- 키보드: 선택 모니터에 화살표 1px, Shift+화살표 10px, Ctrl+화살표 100px 스냅 점프,
  Enter 적용, Esc 선택 해제 — 캔버스 `Focus`(autofocus + 프레스 시 requestFocus)
- 마우스 우클릭 컨텍스트: 주 모니터로 설정 / 회전 90°씩 회전 / 식별 정보
- "적용" 버튼: 현재 캔버스 상태 → `apply_layout` 실행 / "되돌리기": 진입 시 스냅샷

## 8. 러너 이벤트 중계 (windows/runner/flutter_window.cpp)

```cpp
// FlutterWindow::MessageHandler 내 — 기존 구조에 case만 추가
case WM_DISPLAYCHANGE:
case WM_DEVICECHANGE: {
  // DBT_DEVNODES_CHANGED(0x0007)만 통과(광역 폭주 방지)
  // setup_channel_(method channel "display_alignment/events")로
  // MethodChannel.InvokeMethod("onDisplayEvent", args) 전달
}
// + 생성 시 RegisterDeviceNotification(hwnd, GUID_DEVINTERFACE_MONITOR, DEVICE_NOTIFY_WINDOW_HANDLE)
```

Dart `events.dart`가 MethodChannel 리스너로 수신해 Watchdog에 공급. 러너 수정은 이 파일 하나로 국한(R6).

## 9. 트레이/윈도우 수명 (main.dart)

```
실행 → 싱글 인스턴스 검사(네임드 뮤텍스) → 중복이면 기존 인스턴스 활성화 요청 후 종료
창 닫기 요청 → 트레이로 숨김(window_manager preventClose)
트레이 메뉴: 열기 / 템플릿 즉시 복원 / 자동복원 토글 / 종료
종료 시: 트레이 제거, 프로세스 완전 종료
```

## 10. 테스트 전략

| 계층 | 도구 | 내용 |
|---|---|---|
| 순수 로직 | `flutter test` | snap(스냅 후보/임계값/밀어내기), template_match(exact/subset/유일성), edid(공식 EDID 샘플), store(직렬화/마이그레이션/원자적 쓰기) |
| 캔버스 상호작용 | `flutter test`(widget) | 드래그 이동/빈 공간 팬 구분/클릭 선택/화살표·Shift 키/자석 스냅/회전 스왑/주 모니터 재기준 — 제스처 경합·좌표 오프셋 회귀 방지 |
| Win32 계층 | 개발 머신 수동 프로브 | `tool/probe_displays.dart`로 열거·EDID 실증(완료) |
| 실기 상호작용 | 네이티브 이벤트 주입 | `tool/inject_drag.ps1`(SetCursorPos+mouse_event) — 마우스 드래그·키보드 이동·선택 강조 실증(완료) |
| 적용 계층 | 수동 시나리오 | ① no-op 재적용 ② 1px 이동→적용→복원 ③ 템플릿 저장→모니터 분리→재연결→자동복원 |
| 비자동화 항목 | — | 실제 물리 분리/연결, 슬립/재개 (R2: 자동화 금지, 체크리스트 문서화) |

## 11. 구현 순서 (마일스톤)

1. **M1 코어 열거**: backend_windows + edid + models — 프로브 결과 그대로 앱에서 재현 ✓(프로브로 검증)
2. **M2 캔버스 편집**: 대시보드 UI + 드래그 + 스냅 + 키보드 (적용 없이 편집만)
3. **M3 적용**: apply_layout + CDS_TEST + verify 루프 + undo 스냅샷
4. **M4 템플릿**: 저장/목록/적용가능성 판정/재기준 적용
5. **M5 감시**: 러너 중계 + watchdog + 자동복원 + 쿨다운
6. **M6 상주/마감**: 트레이, 자동시작, i18n, 설정, 아이콘, 빌드 검증

## 12. 정렬 로그 (alignment_log.dart)

언제 정렬이 "작동"했는지 사용자에게 보여주는 감사 로그. 개인정보 미포함(모니터
표시명·좌표뿐)이라 암호화 불필요 — 사용자 요구사항.

- **형식**: `%APPDATA% 앱 디렉터리\alignment_log.jsonl` — 한 줄에 JSON 항목 하나.
  이벤트 빈도가 시간당 수 건이라 파일 DB 없이 라인 추가만으로 충분.
- **항목**: 시각, 종류(수동 적용/템플릿 적용/자동 복원/되돌리기), 성공 여부,
  트리거(사용자/디스플레이 변경 감지/시작 시 검사/주기 검사), 템플릿명,
  모니터 수, 오류 메시지, 변경 요약(`이름 (x1,y1) → (x2,y2)` / `+ 연결` / `- 제거`).
- **기록 조건**: 실제로 배치가 변한 적용만 남긴다 — 이미 정렬된 상태에서의
  no-op 적용(변경 요약이 빈 적용)은 기록하지 않는다. 실패는 사용자가 직접
  요청한 적용(수동/템플릿/되돌리기)만 진단용으로 남기고, 자동 복원 실패는
  기록하지 않는다(알림·상태 표시로 충분). 기록 위치는 AppState의
  applyCanvas / applyTemplate / undoApply와 워치독 이벤트 리스너.
  트리거는 WatchdogEvent에 추가.
- **내구성**: append는 동기 I/O(짧은 한 줄) — fake-async 위젯 테스트에서도
  교착하지 않는다. 손상 라인은 로드 시 건너뛴다. 2000항목 초과 시 오래된
  항목을 잘라 원자적 재작성. UI(기록 탭)는 최신순 표시 + 전체 삭제 지원.

## 13. 알림(토스트) — AUMID와 시작 메뉴 바로가기

창이 숨겨진(트레이 상주) 상태에서 자동 복원이 일어나면 Windows 토스트로
알림다(windows_notification 패키지, 템플릿 + 미리보기 이미지 첨부).

- **AUMID**: `dev.displayalign.DisplayAlign` (lib/core/restore_notifier.dart).
  비패키지(win32) 앱은 알림 상단의 앱 이름을 표시하려면 이 AUMID 속성이
  설정된 **시작 메뉴 바로가기**가 필요하다 — 러너가 매 실행 시 갱신한다
  (windows/runner/app_shortcut.cpp → `%APPDATA%\Microsoft\Windows\Start
  Menu\Programs\Display Align.lnk`). 바로가기가 없으면 원시 AUMID 문자열이
  그대로 앱 이름으로 표시된다.
- **⚠ 추후 정식 패키지(MSIX 등) 전환 시**: AUMID는 패키지 아이덴티티로
  대체되므로 ① restore_notifier.dart의 `_aumid`/`applicationId`(패키지
  모드에서는 null) ② app_shortcut.cpp의 바로가기 등록 제거 — 두 곳을 함께
  정리해야 한다. 전환 예정이므로 여기에 기록해 둔다.
