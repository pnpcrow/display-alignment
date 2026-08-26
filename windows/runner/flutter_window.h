#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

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
  void* device_notify_ = nullptr;  // HDEVNOTIFY
  void ForwardDisplayEvent(const std::string& kind);
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
