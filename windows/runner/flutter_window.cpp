#include "flutter_window.h"

#include <dbt.h>
#include <initguid.h>
#include <optional>
#include <windows.h>

#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

// GUID_DEVINTERFACE_MONITOR — 모니터 장치 인터페이스(핫플러그 정밀 감지용).
DEFINE_GUID(kGuidDevinterfaceMonitor, 0xe6f07b5f, 0xee97, 0x4a90, 0xb0, 0x76,
            0x33, 0xf5, 0x7b, 0xf4, 0xea, 0xa7);

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  event_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "display_alignment/events",
          &flutter::StandardMethodCodec::GetInstance());

  // 모니터 인터페이스 삽입/분리 정밀 알림 등록.
  DEV_BROADCAST_DEVICEINTERFACE filter = {};
  filter.dbcc_size = sizeof(filter);
  filter.dbcc_devicetype = DBT_DEVTYP_DEVICEINTERFACE;
  filter.dbcc_classguid = kGuidDevinterfaceMonitor;
  device_notify_ = RegisterDeviceNotificationW(
      GetHandle(), &filter, DEVICE_NOTIFY_WINDOW_HANDLE);

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    // 숨김 시작(--hidden)이면 첫 프레임 후에도 창을 띄우지 않는다.
    if (show_on_create_) {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (device_notify_ != nullptr) {
    UnregisterDeviceNotification(
        static_cast<HDEVNOTIFY>(device_notify_));
    device_notify_ = nullptr;
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::ForwardDisplayEvent(const std::string& kind) {
  if (event_channel_) {
    event_channel_->InvokeMethod(
        "onDisplayEvent",
        std::make_unique<flutter::EncodableValue>(kind));
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_DISPLAYCHANGE:
      // 해상도/배치 변경. Dart 측 Watchdog이 디바운스 후 재열거한다.
      ForwardDisplayEvent("display-change");
      break;
    case WM_DEVICECHANGE:
      if (wparam == DBT_DEVNODES_CHANGED ||
          wparam == DBT_DEVICEARRIVAL ||
          wparam == DBT_DEVICEREMOVECOMPLETE) {
        ForwardDisplayEvent("device-change");
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
