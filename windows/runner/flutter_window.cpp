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

namespace {

std::wstring Utf8ToWide(const std::string& s) {
  if (s.empty()) return L"";
  int len = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                                nullptr, 0);
  if (len <= 0) return L"";
  std::wstring out(static_cast<size_t>(len), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                      out.data(), len);
  return out;
}

std::string WideToUtf8(const std::wstring& s) {
  if (s.empty()) return "";
  int len = WideCharToMultiByte(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                                nullptr, 0, nullptr, nullptr);
  if (len <= 0) return "";
  std::string out(static_cast<size_t>(len), '\0');
  WideCharToMultiByte(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                      out.data(), len, nullptr, nullptr);
  return out;
}

bool GetMapBool(const flutter::EncodableMap& m, const char* key, bool def) {
  auto it = m.find(flutter::EncodableValue(key));
  if (it == m.end()) return def;
  if (const auto* v = std::get_if<bool>(&it->second)) return *v;
  return def;
}

int GetMapInt(const flutter::EncodableMap& m, const char* key, int def) {
  auto it = m.find(flutter::EncodableValue(key));
  if (it == m.end()) return def;
  if (const auto* v = std::get_if<int32_t>(&it->second)) return *v;
  if (const auto* v = std::get_if<int64_t>(&it->second)) return static_cast<int>(*v);
  if (const auto* v = std::get_if<double>(&it->second)) return static_cast<int>(*v);
  return def;
}

std::string GetMapString(const flutter::EncodableMap& m, const char* key,
                         const std::string& def) {
  auto it = m.find(flutter::EncodableValue(key));
  if (it == m.end()) return def;
  if (const auto* v = std::get_if<std::string>(&it->second)) return *v;
  return def;
}

}  // namespace

void FlutterWindow::SetupWindowToolsChannel() {
  window_tools_engine_ = std::make_unique<WindowToolsEngine>();
  window_tools_engine_->Start(GetHandle());

  window_tools_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "display_alignment/window_tools",
          &flutter::StandardMethodCodec::GetInstance());

  window_tools_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto& method = call.method_name();
        if (method == "syncConfig") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!args || !window_tools_engine_) {
            result->Success();
            return;
          }
          WindowToolsConfig cfg;
          cfg.size_overlay_enabled =
              GetMapBool(*args, "sizeOverlayEnabled", true);
          cfg.magnetic_snap_enabled =
              GetMapBool(*args, "magneticSnapEnabled", true);
          cfg.snap_to_windows = GetMapBool(*args, "snapToWindows", true);
          cfg.snap_to_monitors = GetMapBool(*args, "snapToMonitors", true);
          cfg.snap_threshold_px = GetMapInt(*args, "snapThresholdPx", 16);
          cfg.window_gap_px = GetMapInt(*args, "windowGapPx", 0);
          cfg.alt_bypass = GetMapBool(*args, "altBypass", true);
          cfg.is_dark = GetMapBool(*args, "isDark", false);
          cfg.lang = Utf8ToWide(GetMapString(*args, "lang", "ko"));

          auto pit = args->find(flutter::EncodableValue("presets"));
          if (pit != args->end()) {
            if (const auto* list =
                    std::get_if<flutter::EncodableList>(&pit->second)) {
              for (const auto& item : *list) {
                if (const auto* pm =
                        std::get_if<flutter::EncodableMap>(&item)) {
                  WindowPresetItem p;
                  p.id = Utf8ToWide(GetMapString(*pm, "id", ""));
                  p.label = Utf8ToWide(GetMapString(*pm, "label", ""));
                  p.width = GetMapInt(*pm, "width", 1280);
                  p.height = GetMapInt(*pm, "height", 720);
                  cfg.presets.push_back(std::move(p));
                }
              }
            }
          }

          auto eit = args->find(flutter::EncodableValue("excludedExecutables"));
          if (eit != args->end()) {
            if (const auto* list =
                    std::get_if<flutter::EncodableList>(&eit->second)) {
              for (const auto& item : *list) {
                if (const auto* s = std::get_if<std::string>(&item)) {
                  cfg.excluded_executables.push_back(Utf8ToWide(*s));
                }
              }
            }
          }

          window_tools_engine_->UpdateConfig(cfg);
          result->Success();
          return;
        }

        if (method == "captureLastActiveWindow") {
          if (!window_tools_engine_) {
            result->Success();
            return;
          }
          auto info = window_tools_engine_->CaptureLastActiveWindow();
          if (!info.valid) {
            result->Success();
            return;
          }
          flutter::EncodableMap map;
          map[flutter::EncodableValue("width")] =
              flutter::EncodableValue(info.width);
          map[flutter::EncodableValue("height")] =
              flutter::EncodableValue(info.height);
          map[flutter::EncodableValue("title")] =
              flutter::EncodableValue(WideToUtf8(info.title));
          map[flutter::EncodableValue("exeName")] =
              flutter::EncodableValue(WideToUtf8(info.exe_name));
          result->Success(flutter::EncodableValue(map));
          return;
        }

        if (method == "listRunningExecutables") {
          flutter::EncodableList list;
          if (window_tools_engine_) {
            for (const auto& exe :
                 window_tools_engine_->ListRunningExecutables()) {
              list.push_back(flutter::EncodableValue(WideToUtf8(exe)));
            }
          }
          result->Success(flutter::EncodableValue(list));
          return;
        }

        result->NotImplemented();
      });
}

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

  SetupWindowToolsChannel();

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
  if (window_tools_engine_) {
    window_tools_engine_->Stop();
    window_tools_engine_ = nullptr;
  }
  window_tools_channel_ = nullptr;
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
  // 사용자 [X] 버튼(SC_CLOSE)과 외부 정상 종료 요청(WM_CLOSE)을 구분한다.
  // window_manager의 preventClose가 모든 WM_CLOSE를 가로채므로, 외부에서
  // 직접 보낸 WM_CLOSE(RS Installer 업데이트 등)와 숨김 상태 WM_CLOSE는
  // Dart 종료를 알리고 안전 타이머로 확실히 종료시킨다.
  if (message == WM_SYSCOMMAND && (wparam & 0xFFF0) == SC_CLOSE) {
    in_user_sc_close_ = true;
    LRESULT res = Win32Window::MessageHandler(hwnd, message, wparam, lparam);
    in_user_sc_close_ = false;
    return res;
  }
  if (message == WM_CLOSE && (!in_user_sc_close_ || !::IsWindowVisible(hwnd))) {
    ForwardDisplayEvent("external-close");
    ::SetTimer(hwnd, kExternalCloseTimerId, 250, nullptr);
    return 0;
  }
  if (message == WM_TIMER && wparam == kExternalCloseTimerId) {
    ::KillTimer(hwnd, kExternalCloseTimerId);
    ::DestroyWindow(hwnd);
    return 0;
  }
  if (message == WM_ENDSESSION && wparam == TRUE) {
    ::DestroyWindow(hwnd);
    return 0;
  }
  if (message == WM_APP_SAVE_WINDOW_PRESET) {
    if (window_tools_channel_) {
      int w = static_cast<int>(wparam);
      int h = static_cast<int>(lparam);
      std::string title;
      if (window_tools_engine_) {
        auto info = window_tools_engine_->CaptureLastActiveWindow();
        if (info.valid) {
          title = info.exe_name.empty() ? WideToUtf8(info.title)
                                        : WideToUtf8(info.exe_name);
        }
      }
      flutter::EncodableMap map;
      map[flutter::EncodableValue("width")] = flutter::EncodableValue(w);
      map[flutter::EncodableValue("height")] = flutter::EncodableValue(h);
      map[flutter::EncodableValue("title")] = flutter::EncodableValue(title);
      window_tools_channel_->InvokeMethod(
          "onSaveCurrentWindowPreset",
          std::make_unique<flutter::EncodableValue>(map));
    }
    return 0;
  }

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
