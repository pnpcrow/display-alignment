#ifndef RUNNER_WINDOW_TOOLS_ENGINE_H_
#define RUNNER_WINDOW_TOOLS_ENGINE_H_

#include <windows.h>

#include <atomic>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

struct WindowPresetItem {
  std::wstring id;
  std::wstring label;
  int width = 1280;
  int height = 720;
};

struct WindowToolsConfig {
  bool size_overlay_enabled = true;
  bool magnetic_snap_enabled = true;
  bool snap_to_windows = true;
  bool snap_to_monitors = true;
  int snap_threshold_px = 16;
  int window_gap_px = 0;
  bool alt_bypass = true;
  bool is_dark = false;
  std::wstring lang = L"ko";
  std::vector<WindowPresetItem> presets;
  std::vector<std::wstring> excluded_executables;
};

struct CapturedWindowInfo {
  bool valid = false;
  int width = 0;
  int height = 0;
  std::wstring title;
  std::wstring exe_name;
};

// FlutterWindow가 네이티브 엔진에서 '현재 창 저장' 요청을 수신하는 메시지.
constexpr UINT WM_APP_SAVE_WINDOW_PRESET = WM_APP + 0x41;

// 전용 워커 스레드에서 동작하는 Windows 창 도구 엔진:
//  - 안 A: 타이틀바 보조 버튼([◫]) 오버레이 + 미니 모니터 비율 미리보기 플라이아웃
//  - 외곽선 기준(DWMWA_EXTENDED_FRAME_BOUNDS 보정) 리사이즈 + 현재 위치 유지/모니터 내 클램핑
//  - 방식 S2: 드래그 구간 한정(WH_MOUSE_LL) 실시간 자석 창/모니터 스냅 + 가이드라인 오버레이
class WindowToolsEngine {
 public:
  WindowToolsEngine();
  ~WindowToolsEngine();

  WindowToolsEngine(const WindowToolsEngine&) = delete;
  WindowToolsEngine& operator=(const WindowToolsEngine&) = delete;

  void Start(HWND notify_hwnd);
  void Stop();

  void UpdateConfig(const WindowToolsConfig& config);
  CapturedWindowInfo CaptureLastActiveWindow() const;
  std::vector<std::wstring> ListRunningExecutables() const;

 private:
  void WorkerThreadMain();
  void InitGdiPlus();
  void ShutdownGdiPlus();
  bool RegisterOverlayClasses();
  void CreateOverlayWindows();
  void DestroyOverlayWindows();

  // WinEvent / Mouse Hook 콜백
  static void CALLBACK WinEventProc(HWINEVENTHOOK hook, DWORD event, HWND hwnd,
                                    LONG id_object, LONG id_child,
                                    DWORD event_thread, DWORD event_time);
  static LRESULT CALLBACK LowLevelMouseProc(int code, WPARAM wparam,
                                            LPARAM lparam);
  static LRESULT CALLBACK MessageWndProc(HWND hwnd, UINT msg, WPARAM wp,
                                         LPARAM lp);
  static LRESULT CALLBACK ButtonWndProc(HWND hwnd, UINT msg, WPARAM wp,
                                        LPARAM lp);
  static LRESULT CALLBACK FlyoutWndProc(HWND hwnd, UINT msg, WPARAM wp,
                                        LPARAM lp);
  static LRESULT CALLBACK GuideWndProc(HWND hwnd, UINT msg, WPARAM wp,
                                       LPARAM lp);

  // 설정 / 대상 필터링
  WindowToolsConfig GetConfigSnapshot() const;
  bool IsEligibleWindow(HWND hwnd, const WindowToolsConfig& cfg) const;
  bool IsWindowElevated(HWND hwnd) const;
  bool IsFullscreenWindow(HWND hwnd) const;
  std::wstring GetWindowExeName(HWND hwnd) const;
  bool IsExcludedExe(const std::wstring& exe,
                     const WindowToolsConfig& cfg) const;

  // 안 A 오버레이 & 플라이아웃
  void RefreshOverlayButton();
  void HideOverlayButton();
  void ShowFlyout(bool from_hotkey);
  void HideFlyout();
  void PaintButtonWindow();
  void PaintFlyoutWindow();
  void ApplyPresetToTarget(int preset_index);
  void HandleFlyoutMouseMove(int x, int y);
  void HandleFlyoutClick(int x, int y);

  // S2 실시간 자석 드래그 스냅
  void BeginDrag(HWND hwnd);
  void EndDrag();
  void CaptureDragSnapshot(HWND hwnd);
  void HandleDragLocationChange(HWND hwnd);
  void UpdateGuideWindows();
  void HideGuideWindows();
  void PaintGuideWindow(HWND hwnd, bool vertical, int length, int thickness);

  // 전역 인스턴스 포인터 (WinEventHook/WH_MOUSE_LL 콜백용)
  static WindowToolsEngine* instance_;

  HWND notify_hwnd_ = nullptr;
  std::thread worker_;
  std::atomic<bool> running_{false};
  std::atomic<DWORD> worker_thread_id_{0};

  mutable std::mutex config_mutex_;
  WindowToolsConfig config_;

  std::atomic<HWND> last_external_hwnd_{nullptr};

  // 워커 스레드 전용 상태
  ULONG_PTR gdiplus_token_ = 0;
  HINSTANCE hinstance_ = nullptr;
  bool classes_registered_ = false;
  HWND msg_hwnd_ = nullptr;
  HWND button_hwnd_ = nullptr;
  HWND flyout_hwnd_ = nullptr;
  HWND guide_v_hwnd_ = nullptr;
  HWND guide_h_hwnd_ = nullptr;
  HWINEVENTHOOK hook_fg_ = nullptr;
  HWINEVENTHOOK hook_loc_ = nullptr;
  HWINEVENTHOOK hook_ms_ = nullptr;
  HHOOK mouse_hook_ = nullptr;
  bool hotkey_registered_ = false;

  // 오버레이 상태
  HWND target_hwnd_ = nullptr;
  RECT button_rect_{};
  bool button_visible_ = false;
  bool button_hovered_ = false;
  bool flyout_visible_ = false;
  bool flyout_from_hotkey_ = false;
  int flyout_width_ = 388;
  int flyout_height_ = 360;
  double flyout_scale_ = 1.0;
  int hovered_preset_ = -1;
  bool hovered_save_btn_ = false;
  int outside_ticks_ = 0;
  std::vector<RECT> preset_hit_rects_;
  RECT save_btn_hit_rect_{};
  RECT flyout_monitor_work_{};
  RECT flyout_monitor_full_{};
  RECT flyout_current_vis_{};

  // S2 드래그 상태 (워커 스레드 및 LowLevelMouseProc 전용 — 동일 스레드)
  bool in_drag_ = false;
  bool waiting_for_unmaximize_ = false;
  HWND drag_hwnd_ = nullptr;
  POINT drag_anchor_cursor_{};
  POINT drag_virtual_cursor_{};
  POINT drag_expected_cursor_{};
  RECT drag_anchor_outer_{};
  RECT drag_anchor_vis_{};
  int drag_pad_left_ = 0;
  int drag_pad_top_ = 0;
  int drag_pad_right_ = 0;
  int drag_pad_bottom_ = 0;
  bool last_snapped_x_ = false;
  bool last_snapped_y_ = false;
  int last_snap_left_ = 0;
  int last_snap_top_ = 0;
  bool last_aero_yield_ = false;
  bool guide_v_visible_ = false;
  bool guide_h_visible_ = false;
  bool guide_update_pending_ = false;
  int guide_x_ = 0;
  int guide_y_ = 0;
  RECT guide_v_rect_{};
  RECT guide_h_rect_{};
  std::vector<RECT> drag_monitors_work_;
  std::vector<RECT> drag_monitors_full_;
  std::vector<RECT> drag_neighbors_vis_;
  WindowToolsConfig drag_cfg_;
};

#endif  // RUNNER_WINDOW_TOOLS_ENGINE_H_
