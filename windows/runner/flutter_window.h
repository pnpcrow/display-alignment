#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"
#include "window_tools_engine.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

  // 자동 시작 등 숨김 시작(--hidden) — 첫 프레임 후에도 창을 표시하지 않는다.
  void set_show_on_create(bool show) { show_on_create_ = show; }

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  bool show_on_create_ = true;

  // 디스플레이/장치 이벤트를 Dart로 중계하는 채널 (docs/04 §8).
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      event_channel_;
  // 창 크기 프리셋 오버레이(안 A) + 실시간 자석 창 스냅(S2) 채널/엔진.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_tools_channel_;
  std::unique_ptr<WindowToolsEngine> window_tools_engine_;
  void* device_notify_ = nullptr;  // HDEVNOTIFY
  void ForwardDisplayEvent(const std::string& kind);
  void SetupWindowToolsChannel();

  // 외부 WM_CLOSE(업데이트·작업 관리자 등)와 사용자 창 닫기 버튼(SC_CLOSE)을
  // 구분해 트레이 숨김 상태에서도 정상 종료 요청에 응답한다.
  bool in_user_sc_close_ = false;
  static constexpr UINT_PTR kExternalCloseTimerId = 0xDA01;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
