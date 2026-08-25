# 02. 기술 선정

- 작성일: 2026-08-25
- 결정: **Flutter(Dart) + Win32 FFI(win32 패키지) + Material 3**

---

## 1. 프레임워크 선정

| 기준 | Flutter 3.44 (Windows) | Electron/Tauri(웹) | WinUI 3/.NET | Qt |
|---|---|---|---|---|
| Material Design 최신(M3) | **공식 1급 지원** (Flutter의 Flutter 자체가 M3 기본) | 웹 기술로 재현(@material/web) | WinUI는 Fluent — M3 아님 | 비공식 |
| Windows 네이티브 API 접근 | dart:ffi + win32 패키지 | NAPI/Rust FFI 필요 | 1급 (C#) | C++ 1급 |
| macOS/Linux 동일 코드 | **동일 Dart 코드 + 플랫폼 채널만 교체** | 동일 | 사실상 불가(WinUI) | 가능하나 라이선스/비용 |
| 배포 크기/메모리 | 중간(~30MB, 엔진 포함) | 큼(Electron ~150MB+) / 작음(Tauri) | 작음 | 중간 |
| 단일 언어 통일 | Dart 하나 | JS+Rust(C++) 이중 | C# | C++/Python |

### 결정 근거

1. **Material 3 요구사항의 유일한 1급 구현체.** 사용자 요구 "구글 머테리얼 디자인 최신 버전"은 곧
   Material 3를 의미하며, Flutter는 M3(색상 역할, NavigationBar, FilledButton 등)가 프레임워크
   자체에 통합되어 있다. 웹 스택 대비 테마 일관성을 직접 구현할 필요가 없다.
2. **크로스플랫폼 확장성.** macOS/Linux 지원 예정이므로 UI 코드 100% 재사용이 가능한 구조가 유리.
   플랫폼별 코드는 `DisplayBackend` 인터페이스 뒤의 구현체(+필요 시 러너 수정)로 국한된다.
3. **Win32 접근성 실증 완료.** `package:win32`에 핵심 API(`EnumDisplayDevicesW`,
   `EnumDisplaySettingsExW`, `ChangeDisplaySettingsExW`, `EnumDisplayMonitors`, `GetMonitorInfoW`,
   `RegisterDeviceNotificationW`, 레지스트리 함수) 바인딩이 모두 존재함을 확인했다.
   부족한 함수(CCD 등)는 `dart:ffi` 직접 선언으로 보완 가능하다.
4. 사용자 지정: "Dart/Flutter 사용" (2026-08-25, Node.js 계열 배제 명시)

### 기각한 대안

- **Electron/Tauri**: Material 3를 웹 컴포넌트로 조립해야 하고, 네이티브 계층이 별도 언어가 되어
  유지보수가 이중화됨. 사용자가 Node 생태계 배제를 명시.
- **WinUI 3**: Windows 한정, Material 아님.
- **Qt**: QML로 M3 흉내는 가능하나 공식 지원이 아니고 라이선스 부담.

## 2. 패키지 선정 (실제 확인 버전)

| 패키지 | 버전 | 용도 | 비고 |
|---|---|---|---|
| `win32` | 5.15.0 | Win32 API FFI 바인딩 | 6.4.0이 최신이나 `win32_registry`가 5.x 요구. 핵심 API 모두 존재 확인 |
| `win32_registry` | 2.1.0 | EDID 레지스트리 읽기 | 편의 API, 실증 완료 |
| `window_manager` | 0.5.2 | 트레이 최소화/숨김, 종료 방지 | leanflutter 계열 |
| `tray_manager` | 0.5.3 | 시스템 트레이 아이콘/메뉴 | window_manager와 같은 계열로 일관성 (system_tray는 3년 방치 — 기각) |
| `launch_at_startup` | 0.5.1 | 시작 프로그램 등록 (HKCU Run 키) | Windows 구현 확인 |
| `flutter_alone` | 4.1.0 | 싱글 인스턴스 (Global 네임드 뮤텍스 + 기존 창 활성화) | CreateMutexW 미바인딩 대신 검증된 패키지 사용 |
| `path_provider` | — | 설정/템플릿 저장 경로 (%APPDATA%) | |
| `ffi` | 2.2.0 | dart:ffi 보조 (calloc, Utf16) | |

필요 시 직접 `dart:ffi` 선언으로 보완할 함수:
- `CreateMutexW`(kernel32) — 싱글 인스턴스 감지. 또는 파일 락으로 대체 가능
- CCD API(`QueryDisplayConfig` 등) — 현재 설계에서 불필요, 예비용

## 3. UI/디자인 선정

- **Material 3 (`useMaterial3` 기본 활성화된 Flutter 3.44)** 기반
- 색: `ColorScheme.fromSeed(seedColor: ...)` + 밝은/어두운 테마 모두 제공
- 타이포그래피/컴포넌트: NavigationRail(좌측 내비게이션), FilledButton/OutlinedButton,
  SegmentedButton, Cards, Dialogs, Snackbar — 데스크톱 밀도에 맞게 `VisualDensity.compact`
- 언어: 한국어 기본 + 영문 폴백 (자체 경량 i18n, `flutter_localizations` ko 지원)
- 정렬 캔버스: `CustomPainter` + `InteractiveViewer` + `GestureDetector`(드래그) +
  `KeyboardListener`(화살표 미세조정) — OS 무관 순수 Dart 구현

## 4. 데이터 저장 설계

- 위치: `%APPDATA%\dev.displayalign\display_alignment\` (path_provider `getApplicationSupportDirectory`)
- 템플릿: `templates/<id>.json` — 사람이 읽을 수 있는 JSON, 버전 필드 포함
- 설정: `settings.json` (자동복원 on/off, 시작프로그램, 활성 템플릿 ID)
- 템플릿 스키마(요약, 상세는 04-architecture):

```jsonc
{
  "schemaVersion": 1,
  "id": "uuid", "name": "작업실 3모니터", "createdAt": "...",
  "monitors": [{
      "identityKey": "edid:RTK-1600-L56051794302",  // EDID 키
      "fallbackKey": "instance:DISPLAY\\RTK1600\\5&b3fed07&0&UID258",
      "offset": {"x": 2560, "y": 1599},   // 앵커(주 모니터) 기준 상대 위치
      "width": 2560, "height": 1600,       // 회전 반영 후 크기
      "orientation": 0, "frequency": 120,
      "isPrimary": false
  }]
}
```

- **상대 오프셋 저장 이유**: 절대 좌표는 주 모니터가 어느 쪽이냐에 따라 전체가 평행이동한다.
  주 모니터(또는 지정 앵커) 기준 상대 배치를 저장하면 재적용 시 현재 주 모니터 위치에 맞춰
  전체를 재기준(rebase)할 수 있다.

## 5. 프로세스 아키텍처 선정

- **단일 유저 프로세스 + 트레이 상주.** 서비스/데몬 분리 없음(3.4절 근거: 유저 세션이면 충분)
- 창 닫기 = 트레이로 숨김(window_manager `setPreventClose`), 트레이 메뉴에서 완전 종료
- 싱글 인스턴스: 네임드 뮤텍스(또는 잠금 파일)
- 부팅 자동 시작: 시작 프로그램(옵션, 기본 off)
- 감시: 러너 C++에서 OS 이벤트 수신 → EventChannel → Dart 워치독(디바운스→비교→재적용)
