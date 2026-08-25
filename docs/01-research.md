# 01. 기술 조사 보고서 — 모니터 정렬 관리 앱

- 작성일: 2026-08-25
- 대상: Windows 11 이상 (macOS/Linux는 향후 지원, 인터페이스 설계에만 반영)
- 상태: 실증 검증 완료 (개발 머신: Windows 11 Home 25H2, AYANEO + 휴대용 모니터 + 가상 디스플레이 환경)

---

## 1. 문제 정의와 요구사항

### 1.1 해결하려는 문제

Windows는 외장 모니터 연결/분리, 도크 연결, 슬립 해제, 재부팅 시점에 디스플레이 토폴로지를 재구성하면서
**모니터의 상대 배치(정렬), 회전, 해상도가 의도치 않게 초기화되거나 뒤섞이는** 알려진 문제가 있다.
원인은 EDID 재감지 지연, MST 도크 펌웨어, GPU 드라이버의 CCD(Connectivity and Configuration Data) 지속성
누락 등 다양하며, OS 차원의 근본 해결은 없다. 따라서 "배치를 감시 → 저장된 템플릿과 비교 → 불일치 시
신속 복원"하는 사용자 영역 앱이 업계 표준적 해법이다 (DisplayFusion Monitor Profiles, Monitor Profile
Switcher 등이 동일 구조).

### 1.2 기능 요구사항 → 기술 요구사항 매핑

| # | 기능 요구사항 | 파생되는 기술 요구사항 |
|---|---|---|
| F1 | 모니터 장치와 현재 정렬 상태 조회 | 활성 모니터 열거 + 지오메트리(위치/크기/회전/주사율/주모니터) + 안정적 신원 식별 |
| F2 | 모니터 위치 정렬 편집 | 배치 변경 API 호출 (위치/회전/해상도/주모니터 지정) |
| F3 | 정렬 상태 기억, 템플릿 저장 | 신원 기반 지오메트리 직렬화 + 로컬 파일 저장 |
| F4 | 템플릿 적용 (장치 구성 다르면 불가) | 현재 모니터 집합과 템플릿 모니터 집합의 **일치 판정 알고리즘** |
| F5 | 이동식 모니터 반복 연결/분리 인식 | 재연결 시에도 동일 모니터로 식별(EDID 키) + 핫플러그 이벤트 감시 |
| F6 | 정렬 보조 기능 (자석 스냅, 키보드 미세조정) | UI 캔버스의 스냅 계산, 포커스 기반 키 입력 처리 (OS 무관, 앱 내 구현) |
| F7 | 변경 감시 및 자동 복원 (백그라운드) | 디스플레이 변경 이벤트 수신 + 디바운스 + 자동 재적용 + 트레이 상주 |

---

## 2. Windows 디스플레이 아키텍처 개요

Windows에는 세 체계의 디스플레이 API가 공존하며, 용도가 다르다.

| 체계 | 대표 API | 용도 | 이 앱에서의 용도 |
|---|---|---|---|
| GDI(레거시) | `EnumDisplayDevices`, `EnumDisplaySettingsEx`, `ChangeDisplaySettingsEx`, `EnumDisplayMonitors`, `GetMonitorInfo` | 지오메트리 읽기/쓰기, 신원(DeviceID) | **핵심 — 열거·적용 모두 여기서 해결** |
| CCD | `QueryDisplayConfig`, `SetDisplayConfig`, `DisplayConfigGetDeviceInfo` | 토폴로지(경로) 단위 구성, 클론/연장 전체 제어 | 사용 안 함(복잡성 대비 이득 없음. 대안 기록만) |
| SetupAPI/레지스트리 | `HKLM\SYSTEM\CurrentControlSet\Enum\DISPLAY\...` | 장치 인스턴스, EDID 원문 | **핵심 — EDID 기반 신원 추출** |

세 체계는 조인 키로 연결된다:

```
HMONITOR ──(GetMonitorInfo.szDevice)── "\\.\DISPLAY1"
   = EnumDisplayDevices(adapter, 0).DeviceName           ← GDI 표시 이름(세션 내에서만 안정)
EnumDisplayDevices(adapter, 0, EDD_GET_DEVICE_INTERFACE_NAME).DeviceID
   = "\\?\DISPLAY#AYA0109#5&b3fed07&0&UID256#{GUID}"     ← 장치 인스턴스 경로 포함
   → 레지스트리 DISPLAY\AYA0109\5&b3fed07&0&UID256 → EDID 바이너리
```

## 3. API 상세 조사 결과

### 3.1 열거와 지오메트리 (F1)

- `EnumDisplayDevices(NULL, i, ...)` — 어댑터(`\\.\DISPLAY1`...) 열거. 모니터가 없는 가상 어댑터도 나온다.
- `EnumDisplayDevices("\\.\DISPLAY1", j, ...)` — 해당 어댑터의 모니터. `StateFlags`의
  `DISPLAY_DEVICE_ACTIVE(0x1)` / `DISPLAY_DEVICE_ATTACHED_TO_DESKTOP(0x2)`로 활성 여부 판별.
  - `DeviceID` = `MONITOR\AYA0109\{4d36e96e-...}\0000` (모델 식별자 포함)
  - `dwFlags=EDD_GET_DEVICE_INTERFACE_NAME(0x1)` 재호출 시 `DeviceID`가
    `\\?\DISPLAY#AYA0109#5&b3fed07&0&UID256#{...}` 형태의 **인스턴스 경로**로 바뀐다 ← 신원 추출의 핵심.
- `EnumDisplaySettingsEx("\\.\DISPLAY1", ENUM_CURRENT_SETTINGS, &dm, 0)` — 현재 DEVMODE.
  `dmPosition`, `dmPelsWidth/Height`, `dmDisplayOrientation(0/1/2/3)`, `dmDisplayFrequency`,
  `dmBitsPerPel`, `dmFields` 제공.
- `EnumDisplayMonitors` + `GetMonitorInfo(MONITORINFOEX)` — HMONITOR 사각형, `MONITORINFOF_PRIMARY`,
  `szDevice`. **PerMonitorV2 DPI 인식 프로세스에서는 물리 픽셀 좌표**가 반환된다.

**실증 검증 (2026-08-25, 개발 머신)**

```
[adapter 0] \\.\DISPLAY1 (AMD Radeon 780M) monitor: AYA0109
  mode: pos=(320,1600) size=1920x1080 orient=1(90°) freq=120
  rect=(320,1600)-(1600,2320)   ← 1280x720 = 1920x1080×(2/3): 프로세스가 DPI 인식이 아니면 가상화됨!
[adapter 2] \\.\DISPLAY3 monitor: RTK1600
  mode: pos=(0,0) size=2560x1600 orient=0 freq=120  rect=(0,0)-(2048,1280) ← 125% 가상화
```

→ **결론:**
1. DEVMODE의 `dmPosition`/`dmPelsWidth/Height`는 **회전이 적용된 데스크톱 좌표계**이며
   PerMonitorV2 프로세스의 `rcMonitor`와 정확히 일치한다. (회전 모니터에서도 불일치 없음을 확인)
2. 앱은 반드시 PerMonitorV2 DPI 인식이어야 한다. Flutter Windows 기본 러너 매니페스트
   (`runner.exe.manifest`)가 이미 `<dpiAwareness>PerMonitorV2</dpiAwareness>`를 선언한다. ✓
3. 활성 모니터만 남기려면 모니터 단위 열거에서 `ACTIVE` 플래그로 필터링한다.

### 3.2 배치 변경 적용 (F2)

MS 공식 문서에 명시된 패턴을 따른다 ([ChangeDisplaySettingsEx](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-changedisplaysettingsexa)):

1. 각 모니터의 DEVMODE에 목표값 기입 (`dmFields`에 변경 필드만 OR)
2. `ChangeDisplaySettingsEx(deviceName, &dm, NULL, CDS_UPDATEREGISTRY | CDS_NORESET, NULL)` 로
   레지스트리에만 반복 등록
3. 마지막에 `ChangeDisplaySettingsEx(NULL, NULL, NULL, 0, NULL)` 호출로 전체를 일괄 적용
   → 다른 모니터가 깜빡이지 않고 원자적으로 전환된다

주의 규칙:
- **주 모니터는 (0,0)을 포함**해야 한다. 주 모니터 변경 시 나머지 좌표를 새 주 모니터 기준으로
  전부 재작성(재기준, rebase)해야 한다. `CDS_SET_PRIMARY` 플래그로 지정.
- 모니터 간 **겹침 금지**, 새 모니터 추가 위치는 기존 데스크톱과 최소 인접.
- **회전(DMDO_90/270) 적용 시 `dmPelsWidth`↔`dmPelsHeight`를 스왑**해야 적용된다
  (읽을 때는 데스크톱 좌표 기준으로 돌아오는 것과 별개 규칙). DMDO_DEFAULT/180은 스왑 불필요.
- 반환값 `DISP_CHANGE_*`로 실패 사유 구분 (`BADMODE`, `BADPARAM`, `FAILED` 등). 적용 전 `CDS_TEST`
  선검증 가능.
- 적용은 비동기로 확정되므로 적용 후 재열거하여 목표와 일치하는지 확인하는 **verify-retry 루프**가 필요하다.

### 3.3 모니터 신원 식별 (F3, F5 — 가장 중요)

**안정성 서열 (재부팅/재연결/포트 변경 기준):**

| 후보 키 | 재부팅 | 재연결 | 포트 변경 | 비고 |
|---|---|---|---|---|
| `\\.\DISPLAY1` (GDI 번호) | ✗ 불안정 | ✗ 불안정 | ✗ | 신원 키로 부적합(세션 내 조인 전용) |
| 인스턴스 경로 전체 (`DISPLAY\RTK1600\5&b3fed07&0&UID258`) | △ 대체로 | △ | ✗ 접미사 변경 | fallback으로만 |
| EDID 파생 (제조사+제품코드+시리얼) | ✓ | ✓ | ✓ | **1순위 키** |

EDID(128바이트 기본 블록) 파싱:

| 오프셋 | 의미 |
|---|---|
| [8..9] | 제조사 PNP ID (2바이트 big-endian, 3글자 5비트 인코딩) |
| [10..11] | 제품 코드 (little-endian uint16) |
| [12..15] | 시리얼 번호 (little-endian uint32, 없으면 0) |
| [54+d*18 + 3] | descriptor 타입: `0xFF`=시리얼 문자열, `0xFC`=모델명 |

레지스트리 경로: `HKLM\SYSTEM\CurrentControlSet\Enum\DISPLAY\<모델ID>\<인스턴스>\Device Parameters\EDID`
(REG_BINARY, 256~384바이트 — 확장 블록 포함)

**실증 검증 (개발 머신 3모니터 전부 고유 키 확보):**

| 모니터 | 제조사 | 제품코드 | 시리얼 | 모델명 |
|---|---|---|---|---|
| 내장 1 | AYA | 0x0109 | 539169026 | AYANEOFHD |
| 내장 2 | AYA | 0x010A | 539168806 | AYANEOQHD |
| 휴대용 | RTK | 0x1600 | "L56051794302"(문자열) | ZEUSLAP TYPEC |

→ 신원 키 정의: `edid:{제조사}-{제품코드}-{시리얼값|시리얼문자열}`. 시리얼이 0이고 문자열도 없는
동일 모델 N대는 EDID만으로 구분 불가 → 이 경우 인스턴스 경로의 포트 접미사(`UID258` 등)까지
포함한 fallback 키를 쓰고, UI에 "동일 모델 다중 연결 시 포트 기반 매칭"임을 고지한다.

### 3.4 변경 감시 (F5, F7)

이벤트 소스 3종을 조합한다:

| 이벤트 | 수신 방법 | 특성 |
|---|---|---|
| `WM_DISPLAYCHANGE` | 윈도우 메시지 | 해상도 변경 시. 토폴로지 변경을 항상 알리지는 않음 |
| `WM_DEVICECHANGE` + `DBT_DEVNODES_CHANGED` | 최상위 윈도우 브로드캐스트 | 장치 트리 변경(광역). 등록 불필요 |
| `RegisterDeviceNotification(GUID_DEVINTERFACE_MONITOR)` | 윈도우 핸들 등록 | 모니터 삽입/분리 정밀 감지 |

- 이벤트 수신 후 모드 확정까지 수백 ms~수 초 지연이 있어 **1~3초 디바운스 후 재열거**가 필수다.
- 유저 세션 트레이 상주 앱으로 충분하다. 서비스는 세션 0 격리로 `QueryDisplayConfig`가
  `ERROR_ACCESS_DENIED`될 수 있어 오히려 부적합하다.
- Flutter Windows 러너의 `FlutterWindow::MessageHandler`에서 `WM_DISPLAYCHANGE`/`WM_DEVICECHANGE`를
  받아 EventChannel로 Dart에 전달하는 구조 (러너 C++ 수정 최소화).

### 3.5 DPI 배율(스케일) 설정 — 조사 결론: v1 제외

- 모니터별 배율 **읽기**는 공개 API(`GetDpiForMonitor`)로 가능.
- **쓰기는 공개 API가 없다**. 레지스트리(`HKCU\Control Panel\Desktop\...`) 조작은 비문서화이고
  로그오프/브로드캐스트 강제 등 부작용이 있다. → 위치/회전/해상도/주사율/주모니터만 복원하고
  배율은 향후 버전 과제로 명시한다. (리스크 문서 참조)

### 3.6 알려진 OS 문제 (우리 앱의 존재 이유)

- 슬립 해제/도크/재부팅 시 배치 초기화: MS Q&A, Plugable 등에 다수 보고. EDID 재감지 지연,
  MST 도크, 드라이버의 CCD persistence 누락이 원인. OS 수정 계획 없음.
- `DISPLAYCONFIG_SET_TARGET_PERSISTENCE`는 **부팅 시** 타겟 설정 지속용이라 핫플러그 기본 모드
  유지에는 효과가 없다 → 앱의 감시-재적용이 본질적 해법.

### 3.7 참고 구현체

| 구현체 | 접근 | 참고할 점 |
|---|---|---|
| [display-switch](https://github.com/haimgel/display-switch)(Rust, OSS) | USB 장치 이벤트 → DDC/CI 입력 전환 | 장치 이벤트 감시 패턴 |
| [Monitor Profile Switcher](https://sourceforge.net/p/monitorswitcher)(.NET, OSS) | XML 프로파일 저장 + CLI 복원 | 템플릿 직렬화 형식 |
| DisplayFusion Monitor Profiles(상용) | 프로파일 + 트리거 자동 적용 | 자동 복원 UX |
| NirSoft ControlMyMonitor | DDC/CI 중심 | EDID/레지스트리 접근 |

---

## 4. 크로스플랫폼 예비 조사 (macOS/Linux — 향후 지원)

동일 Dart 인터페이스(`DisplayBackend`) 뒤에 OS별 구현을 두는 구조로, 이번 버전은 Windows 구현만
포함한다. 향후 구현 시 아래 API가 대응점이다 (인터페이스 설계에 반영함).

### 4.1 macOS

- 열거/지오메트리: `CGGetActiveDisplayList`, `CGDisplayBounds`, `CGDisplayRotation`, `CGDisplayIsMain`
- 배치 변경: `CGBeginDisplayConfiguration` → `CGConfigureDisplayOrigin`(위치) /
  `CGConfigureDisplayMode`(해상도) → `CGCompleteDisplayConfiguration` — 유저 권한으로 동작,
  추가 TCC 승인 불필요
- 감시: `CGDisplayRegisterReconfigurationCallback`
- 주의: 회전(orientation) 설정은 공개 API가 제공되지 않음(비공개 CGS API 필요) — macOS 버전에서는
  위치 복원 우선, 회전은 제외 가능성 명시

### 4.2 Linux

- X11: XRandR (`XRRSetCrtcConfig`, `XRRRotations`) — 사실상 전 기능 가능
- Wayland: 표준 프로토콜 부재. wlroots계(sway/Hyprland)는 `wlr-output-management-unstable-v1`
  프로토콜, KDE는 자체 프로토콜, GNOME은 `org.gnome.Mutter.DisplayConfig` D-Bus
  (GetCurrentState/ApplyMonitorsConfig — x,y/scale/transform/primary 지원, MonitorsChanged
  시그널) — **X11 우선 지원 + Wayland는 컴포지터별 3경로 대응**이 현실적
- 신원: EDID(`xrandr --props`의 EDID 속성)로 Windows와 동일한 키 체계 재사용 가능

### 4.3 공통 인터페이스 시사점

- 백엔드 인터페이스는 OS 중립 모델(`MonitorInfo`, `LayoutSpec`)만 주고받는다
- EDID 기반 신원 키 포맷은 OS 공통으로 정의한다 (macOS: `CGDisplaySerialNumber` 등에서 동일 조합 구성 가능)

---

## 5. 조사에서 확정된 설계 결정

1. **열거/적용은 GDI API** (`EnumDisplayDevices`/`EnumDisplaySettingsEx`/`ChangeDisplaySettingsEx`).
   CCD(`SetDisplayConfig`)는 전체 토폴로지 재구성이 필요해 복잡성이 크고, 위치/회전/모드 변경에는
   GDI NORESET 패턴이면 충분하고 MS 문서에도 패턴이 명시되어 있다.
2. **신원은 EDID 키(제조사+제품+시리얼) 1순위, 인스턴스 경로 fallback.** GDI 표시 이름(`\\.\DISPLAY1`)은
   절대 신원으로 쓰지 않는다.
3. **감시는 이벤트 3종 조합 + 디바운스 + 재열거 검증.** 폴링은 보조(세이프티 타이머)로만.
4. **DPI 배율 복원은 v1 제외.** 공개 API 부재.
5. **PerMonitorV2 DPI 인식 필수** — Flutter 기본 매니페스트로 이미 충족.
6. **자동 복원은 "이벤트 → 디바운스 → 현재 상태 vs 활성 템플릿 비교 → 불일치 시에만 재적용 → 검증"**
   루프. 무조건 재적용하지 않는다(불필요한 깜빡임 방지).

---

## 부록: 출처

- EnumDisplayDevices / ChangeDisplaySettingsEx / EnumDisplaySettingsEx / DEVMODE — Microsoft Learn
  (https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-changedisplaysettingsexa 등)
- QueryDisplayConfig / DISPLAYCONFIG_*_DEVICE_NAME — Microsoft Learn
- GUID_DEVINTERFACE_MONITOR — https://learn.microsoft.com/en-us/windows-hardware/drivers/install/guid-devinterface-monitor
- Registering for Device Notification — https://learn.microsoft.com/en-us/windows/win32/devio/registering-for-device-notification
- DPI 관련 — https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/dpi-related-apis-and-registry-settings
- 실증: `tool/probe_displays.dart` (본 저장소, 개발 머신에서 2026-08-25 실행)
