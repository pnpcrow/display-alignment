#ifndef RUNNER_APP_SHORTCUT_H_
#define RUNNER_APP_SHORTCUT_H_

// 토스트 알림이 원시 AUMID 대신 앱 이름("Display Align")을 표시하도록
// 시작 메뉴 바로가기에 AUMID 속성을 등록·갱신한다.
// 비패키지(win32) 앱의 Windows 알림 규칙 — 바로가기 이름/아이콘이
// 알림 상단의 앱 표기로 쓰인다.
//
// 참고: AUMID는 lib/core/restore_notifier.dart의 _aumid와 같은 값이어야
// 한다. 추후 MSIX 등 정식 패키지로 전환하면 이 바로가기 접근 방식은
// 제거하고 패키지 아이덴티티를 쓰도록 함께 바꿔야 한다 (docs/04 §13).
bool EnsureToastShortcut();

#endif  // RUNNER_APP_SHORTCUT_H_
