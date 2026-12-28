#include "window_tools_engine.h"

#include <dwmapi.h>
#include <windowsx.h>

#include <algorithm>
#include <cmath>
#include <set>

// NOMINMAX가 활성화되어 있으므로 gdiplus.h 포함 전 min/max를 std에서 가져온다.
namespace Gdiplus {
using std::max;
using std::min;
}  // namespace Gdiplus
#include <objidl.h>
#include <gdiplus.h>

#ifndef DWMWA_EXTENDED_FRAME_BOUNDS
#define DWMWA_EXTENDED_FRAME_BOUNDS 9
#endif
#ifndef DWMWA_CLOAKED
#define DWMWA_CLOAKED 14
#endif
#ifndef DWMWA_CAPTION_BUTTON_BOUNDS
#define DWMWA_CAPTION_BUTTON_BOUNDS 5
#endif
#ifndef MOD_NOREPEAT
#define MOD_NOREPEAT 0x4000
#endif

namespace {

constexpr UINT WM_APP_SYNC_CONFIG = WM_APP + 0x50;
constexpr UINT WM_APP_END_DRAG = WM_APP + 0x51;
constexpr UINT WM_APP_UPDATE_GUIDES = WM_APP + 0x52;
constexpr UINT WM_APP_QUIT = WM_APP + 0x53;

constexpr UINT_PTR kTimerHoverOpen = 1;
constexpr UINT_PTR kTimerFlyoutWatch = 2;
constexpr UINT_PTR kTimerDragSafety = 3;

constexpr int kHotkeyId = 0xDA51;
constexpr ULONG_PTR kSnapMagicTag = 0xDA52A901;

constexpr wchar_t kMsgClass[] = L"DisplayAlign_WT_Msg";
constexpr wchar_t kBtnClass[] = L"DisplayAlign_WT_Btn";
constexpr wchar_t kFlyoutClass[] = L"DisplayAlign_WT_Flyout";
constexpr wchar_t kGuideClass[] = L"DisplayAlign_WT_Guide";

bool GetVisibleBounds(HWND hwnd, RECT* out) {
  if (!hwnd || !out) return false;
  HRESULT hr =
      DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS, out, sizeof(RECT));
  if (SUCCEEDED(hr) && out->right > out->left && out->bottom > out->top) {
    return true;
  }
  return GetWindowRect(hwnd, out) != FALSE;
}

std::wstring ToLower(const std::wstring& s) {
  std::wstring out = s;
  std::transform(out.begin(), out.end(), out.begin(),
                 [](wchar_t c) { return static_cast<wchar_t>(towlower(c)); });
  return out;
}

std::wstring BasenameOf(const std::wstring& path) {
  size_t pos = path.find_last_of(L"\\/");
  return pos == std::wstring::npos ? path : path.substr(pos + 1);
}

std::wstring GetWindowTitleText(HWND hwnd) {
  int len = GetWindowTextLengthW(hwnd);
  if (len <= 0) return L"";
  std::wstring buf(static_cast<size_t>(len) + 1, L'\0');
  int copied = GetWindowTextW(hwnd, buf.data(), len + 1);
  buf.resize(copied > 0 ? static_cast<size_t>(copied) : 0);
  return buf;
}

bool IsCurrentProcessElevated() {
  static int cached = -1;
  if (cached >= 0) return cached != 0;
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
    cached = 0;
    return false;
  }
  TOKEN_ELEVATION elev{};
  DWORD size = 0;
  BOOL ok = GetTokenInformation(token, TokenElevation, &elev, sizeof(elev), &size);
  CloseHandle(token);
  cached = (ok && elev.TokenIsElevated != 0) ? 1 : 0;
  return cached != 0;
}

double DpiScaleOf(HWND hwnd) {
  UINT dpi = 96;
  using GetDpiForWindowFn = UINT(WINAPI*)(HWND);
  static auto fn = reinterpret_cast<GetDpiForWindowFn>(
      GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForWindow"));
  if (fn && hwnd) {
    UINT v = fn(hwnd);
    if (v >= 72 && v <= 480) dpi = v;
  }
  return static_cast<double>(dpi) / 96.0;
}

RECT ComputeClampedVisibleBoundsCpp(const RECT& cur_vis, int target_w,
                                    int target_h, const RECT& work) {
  int work_w = std::max(1L, work.right - work.left);
  int work_h = std::max(1L, work.bottom - work.top);
  int min_w = std::min(100, work_w);
  int min_h = std::min(100, work_h);
  int w = std::clamp(target_w, min_w, work_w);
  int h = std::clamp(target_h, min_h, work_h);

  int x = cur_vis.left;
  int y = cur_vis.top;
  int max_x = work.right - w;
  int max_y = work.bottom - h;
  if (x > max_x) x = max_x;
  if (y > max_y) y = max_y;
  if (x < work.left) x = work.left;
  if (y < work.top) y = work.top;

  RECT out{x, y, x + w, y + h};
  return out;
}

std::wstring FormatDims(int w, int h) {
  return std::to_wstring(w) + L" \u00D7 " + std::to_wstring(h);
}

Gdiplus::GraphicsPath* CreateRoundedRect(Gdiplus::REAL x, Gdiplus::REAL y,
                                         Gdiplus::REAL w, Gdiplus::REAL h,
                                         Gdiplus::REAL r) {
  auto* path = new Gdiplus::GraphicsPath();
  Gdiplus::REAL d = r * 2.0f;
  if (d > w) d = w;
  if (d > h) d = h;
  path->AddArc(x, y, d, d, 180.0f, 90.0f);
  path->AddArc(x + w - d, y, d, d, 270.0f, 90.0f);
  path->AddArc(x + w - d, y + h - d, d, d, 0.0f, 90.0f);
  path->AddArc(x, y + h - d, d, d, 90.0f, 90.0f);
  path->CloseFigure();
  return path;
}

void UpdateLayeredFromBitmap(HWND hwnd, int x, int y, int w, int h,
                             void* dib_bits, HDC mem_dc, HBITMAP old_bmp,
                             HBITMAP dib_bmp) {
  // GDI+ PixelFormat32bppARGB -> UpdateLayeredWindow용 premultiplied ARGB 변환.
  if (dib_bits) {
    BYTE* p = static_cast<BYTE*>(dib_bits);
    const size_t pixels = static_cast<size_t>(w) * static_cast<size_t>(h);
    for (size_t i = 0; i < pixels; ++i) {
      BYTE a = p[3];
      if (a == 0) {
        p[0] = p[1] = p[2] = 0;
      } else if (a < 255) {
        p[0] = static_cast<BYTE>((p[0] * a + 127) / 255);
        p[1] = static_cast<BYTE>((p[1] * a + 127) / 255);
        p[2] = static_cast<BYTE>((p[2] * a + 127) / 255);
      }
      p += 4;
    }
  }

  HDC screen_dc = GetDC(nullptr);
  POINT pt_src{0, 0};
  POINT pt_dst{x, y};
  SIZE sz{w, h};
  BLENDFUNCTION blend{};
  blend.BlendOp = AC_SRC_OVER;
  blend.SourceConstantAlpha = 255;
  blend.AlphaFormat = AC_SRC_ALPHA;

  UpdateLayeredWindow(hwnd, screen_dc, &pt_dst, &sz, mem_dc, &pt_src, 0, &blend,
                      ULW_ALPHA);
  ReleaseDC(nullptr, screen_dc);

  SelectObject(mem_dc, old_bmp);
  DeleteObject(dib_bmp);
  DeleteDC(mem_dc);
}

HBITMAP CreateTopDownDib(int w, int h, HDC* out_dc, HBITMAP* out_old,
                         void** out_bits) {
  HDC screen_dc = GetDC(nullptr);
  HDC mem_dc = CreateCompatibleDC(screen_dc);
  ReleaseDC(nullptr, screen_dc);

  BITMAPINFO bi{};
  bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bi.bmiHeader.biWidth = w;
  bi.bmiHeader.biHeight = -h;  // top-down
  bi.bmiHeader.biPlanes = 1;
  bi.bmiHeader.biBitCount = 32;
  bi.bmiHeader.biCompression = BI_RGB;

  void* bits = nullptr;
  HBITMAP bmp = CreateDIBSection(mem_dc, &bi, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (!bmp) {
    DeleteDC(mem_dc);
    return nullptr;
  }
  HBITMAP old = static_cast<HBITMAP>(SelectObject(mem_dc, bmp));
  *out_dc = mem_dc;
  *out_old = old;
  *out_bits = bits;
  return bmp;
}

BOOL CALLBACK EnumMonitorsProc(HMONITOR hmon, HDC, LPRECT, LPARAM data) {
  auto* pair = reinterpret_cast<
      std::pair<std::vector<RECT>*, std::vector<RECT>*>*>(data);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (GetMonitorInfoW(hmon, &mi)) {
    pair->first->push_back(mi.rcWork);
    pair->second->push_back(mi.rcMonitor);
  }
  return TRUE;
}

struct EnumWindowsSnapCtx {
  HWND exclude_hwnd = nullptr;
  DWORD own_pid = 0;
  std::vector<RECT>* out_vis = nullptr;
};

BOOL CALLBACK EnumNeighborsProc(HWND hwnd, LPARAM lp) {
  auto* ctx = reinterpret_cast<EnumWindowsSnapCtx*>(lp);
  if (ctx->out_vis->size() >= 32) return FALSE;
  if (hwnd == ctx->exclude_hwnd) return TRUE;
  if (!IsWindowVisible(hwnd) || IsIconic(hwnd)) return TRUE;
  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  if (pid == ctx->own_pid) return TRUE;
  LONG_PTR ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
  if (ex & (WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE)) return TRUE;
  LONG_PTR st = GetWindowLongPtrW(hwnd, GWL_STYLE);
  if (st & WS_CHILD) return TRUE;

  DWORD cloaked = 0;
  if (SUCCEEDED(DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, &cloaked,
                                      sizeof(cloaked))) &&
      cloaked != 0) {
    return TRUE;
  }
  wchar_t cls[64]{};
  GetClassNameW(hwnd, cls, 64);
  if (wcscmp(cls, L"Progman") == 0 || wcscmp(cls, L"WorkerW") == 0 ||
      wcscmp(cls, L"Shell_TrayWnd") == 0 ||
      wcscmp(cls, L"Shell_SecondaryTrayWnd") == 0 ||
      wcscmp(cls, L"Windows.UI.Core.CoreWindow") == 0 ||
      wcscmp(cls, L"XamlExplorerHostIslandWindow") == 0 ||
      wcscmp(cls, L"MultitaskingViewFrame") == 0) {
    return TRUE;
  }

  RECT vis{};
  if (GetVisibleBounds(hwnd, &vis) && (vis.right - vis.left) >= 60 &&
      (vis.bottom - vis.top) >= 40) {
    ctx->out_vis->push_back(vis);
  }
  return TRUE;
}

}  // namespace

WindowToolsEngine* WindowToolsEngine::instance_ = nullptr;

WindowToolsEngine::WindowToolsEngine() {
  hinstance_ = GetModuleHandleW(nullptr);
}

WindowToolsEngine::~WindowToolsEngine() {
  Stop();
}

void WindowToolsEngine::Start(HWND notify_hwnd) {
  if (running_.load()) return;
  notify_hwnd_ = notify_hwnd;
  instance_ = this;
  running_.store(true);
  worker_ = std::thread(&WindowToolsEngine::WorkerThreadMain, this);
}

void WindowToolsEngine::Stop() {
  if (!running_.load()) return;
  running_.store(false);
  if (msg_hwnd_) {
    PostMessageW(msg_hwnd_, WM_APP_QUIT, 0, 0);
  } else if (worker_thread_id_.load() != 0) {
    PostThreadMessageW(worker_thread_id_.load(), WM_QUIT, 0, 0);
  }
  if (worker_.joinable()) {
    worker_.join();
  }
  if (instance_ == this) {
    instance_ = nullptr;
  }
}

void WindowToolsEngine::UpdateConfig(const WindowToolsConfig& config) {
  {
    std::lock_guard<std::mutex> lock(config_mutex_);
    config_ = config;
  }
  if (msg_hwnd_) {
    PostMessageW(msg_hwnd_, WM_APP_SYNC_CONFIG, 0, 0);
  }
}

WindowToolsConfig WindowToolsEngine::GetConfigSnapshot() const {
  std::lock_guard<std::mutex> lock(config_mutex_);
  return config_;
}

CapturedWindowInfo WindowToolsEngine::CaptureLastActiveWindow() const {
  CapturedWindowInfo info;
  HWND hwnd = last_external_hwnd_.load();
  if (!hwnd || !IsWindow(hwnd) || IsIconic(hwnd)) return info;
  RECT vis{};
  if (!GetVisibleBounds(hwnd, &vis)) return info;
  info.valid = true;
  info.width = vis.right - vis.left;
  info.height = vis.bottom - vis.top;
  info.title = GetWindowTitleText(hwnd);
  info.exe_name = GetWindowExeName(hwnd);
  return info;
}

std::vector<std::wstring> WindowToolsEngine::ListRunningExecutables() const {
  std::set<std::wstring> names;
  DWORD own_pid = GetCurrentProcessId();
  struct Ctx {
    DWORD own_pid;
    std::set<std::wstring>* names;
    const WindowToolsEngine* self;
  } ctx{own_pid, &names, this};

  EnumWindows(
      [](HWND hwnd, LPARAM lp) -> BOOL {
        auto* c = reinterpret_cast<Ctx*>(lp);
        if (!IsWindowVisible(hwnd)) return TRUE;
        DWORD pid = 0;
        GetWindowThreadProcessId(hwnd, &pid);
        if (pid == c->own_pid) return TRUE;
        LONG_PTR ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
        if (ex & WS_EX_TOOLWINDOW) return TRUE;
        DWORD cloaked = 0;
        if (SUCCEEDED(DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, &cloaked,
                                            sizeof(cloaked))) &&
            cloaked != 0) {
          return TRUE;
        }
        std::wstring exe = c->self->GetWindowExeName(hwnd);
        if (!exe.empty()) c->names->insert(exe);
        return TRUE;
      },
      reinterpret_cast<LPARAM>(&ctx));

  return std::vector<std::wstring>(names.begin(), names.end());
}

void WindowToolsEngine::InitGdiPlus() {
  Gdiplus::GdiplusStartupInput input;
  Gdiplus::GdiplusStartup(&gdiplus_token_, &input, nullptr);
}

void WindowToolsEngine::ShutdownGdiPlus() {
  if (gdiplus_token_ != 0) {
    Gdiplus::GdiplusShutdown(gdiplus_token_);
    gdiplus_token_ = 0;
  }
}

bool WindowToolsEngine::RegisterOverlayClasses() {
  if (classes_registered_) return true;
  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.hInstance = hinstance_;
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);

  wc.lpfnWndProc = MessageWndProc;
  wc.lpszClassName = kMsgClass;
  RegisterClassExW(&wc);

  wc.lpfnWndProc = ButtonWndProc;
  wc.lpszClassName = kBtnClass;
  wc.hCursor = LoadCursorW(nullptr, IDC_HAND);
  RegisterClassExW(&wc);

  wc.lpfnWndProc = FlyoutWndProc;
  wc.lpszClassName = kFlyoutClass;
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  RegisterClassExW(&wc);

  wc.lpfnWndProc = GuideWndProc;
  wc.lpszClassName = kGuideClass;
  wc.hCursor = nullptr;
  RegisterClassExW(&wc);

  classes_registered_ = true;
  return true;
}

void WindowToolsEngine::CreateOverlayWindows() {
  msg_hwnd_ = CreateWindowExW(0, kMsgClass, L"", 0, 0, 0, 0, 0, HWND_MESSAGE,
                              nullptr, hinstance_, this);

  DWORD ex_popup = WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE |
                   WS_EX_TOPMOST;
  button_hwnd_ = CreateWindowExW(ex_popup, kBtnClass, L"", WS_POPUP, 0, 0, 32,
                                 26, nullptr, nullptr, hinstance_, this);
  flyout_hwnd_ = CreateWindowExW(ex_popup, kFlyoutClass, L"", WS_POPUP, 0, 0,
                                 388, 360, nullptr, nullptr, hinstance_, this);

  DWORD ex_guide = ex_popup | WS_EX_TRANSPARENT;
  guide_v_hwnd_ = CreateWindowExW(ex_guide, kGuideClass, L"", WS_POPUP, 0, 0,
                                  10, 100, nullptr, nullptr, hinstance_, this);
  guide_h_hwnd_ = CreateWindowExW(ex_guide, kGuideClass, L"", WS_POPUP, 0, 0,
                                  100, 10, nullptr, nullptr, hinstance_, this);
}

void WindowToolsEngine::DestroyOverlayWindows() {
  if (button_hwnd_) {
    DestroyWindow(button_hwnd_);
    button_hwnd_ = nullptr;
  }
  if (flyout_hwnd_) {
    DestroyWindow(flyout_hwnd_);
    flyout_hwnd_ = nullptr;
  }
  if (guide_v_hwnd_) {
    DestroyWindow(guide_v_hwnd_);
    guide_v_hwnd_ = nullptr;
  }
  if (guide_h_hwnd_) {
    DestroyWindow(guide_h_hwnd_);
    guide_h_hwnd_ = nullptr;
  }
  if (msg_hwnd_) {
    DestroyWindow(msg_hwnd_);
    msg_hwnd_ = nullptr;
  }
}

void WindowToolsEngine::WorkerThreadMain() {
  worker_thread_id_.store(GetCurrentThreadId());
  InitGdiPlus();
  RegisterOverlayClasses();
  CreateOverlayWindows();

  if (msg_hwnd_) {
    hotkey_registered_ =
        RegisterHotKey(msg_hwnd_, kHotkeyId, MOD_WIN | MOD_ALT | MOD_NOREPEAT,
                       'S') != FALSE;
  }

  DWORD flags = WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS;
  hook_fg_ = SetWinEventHook(EVENT_SYSTEM_FOREGROUND, EVENT_SYSTEM_FOREGROUND,
                             nullptr, WinEventProc, 0, 0, flags);
  hook_ms_ = SetWinEventHook(EVENT_SYSTEM_MOVESIZESTART, EVENT_SYSTEM_MOVESIZEEND,
                             nullptr, WinEventProc, 0, 0, flags);
  hook_loc_ = SetWinEventHook(EVENT_OBJECT_LOCATIONCHANGE,
                              EVENT_OBJECT_LOCATIONCHANGE, nullptr, WinEventProc,
                              0, 0, flags);

  RefreshOverlayButton();

  MSG msg;
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }

  EndDrag();
  if (hook_fg_) {
    UnhookWinEvent(hook_fg_);
    hook_fg_ = nullptr;
  }
  if (hook_ms_) {
    UnhookWinEvent(hook_ms_);
    hook_ms_ = nullptr;
  }
  if (hook_loc_) {
    UnhookWinEvent(hook_loc_);
    hook_loc_ = nullptr;
  }
  if (hotkey_registered_ && msg_hwnd_) {
    UnregisterHotKey(msg_hwnd_, kHotkeyId);
    hotkey_registered_ = false;
  }
  DestroyOverlayWindows();
  ShutdownGdiPlus();
}

// ---- 대상 창 필터링 ----

std::wstring WindowToolsEngine::GetWindowExeName(HWND hwnd) const {
  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  if (pid == 0) return L"";
  HANDLE proc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!proc) return L"";
  wchar_t path[MAX_PATH * 2]{};
  DWORD size = static_cast<DWORD>(std::size(path));
  BOOL ok = QueryFullProcessImageNameW(proc, 0, path, &size);
  CloseHandle(proc);
  if (!ok) return L"";
  return BasenameOf(path);
}

bool WindowToolsEngine::IsExcludedExe(const std::wstring& exe,
                                      const WindowToolsConfig& cfg) const {
  if (exe.empty() || cfg.excluded_executables.empty()) return false;
  std::wstring lower = ToLower(exe);
  for (const auto& e : cfg.excluded_executables) {
    if (ToLower(e) == lower) return true;
  }
  return false;
}

bool WindowToolsEngine::IsWindowElevated(HWND hwnd) const {
  if (IsCurrentProcessElevated()) return false;
  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  if (pid == 0) return false;
  HANDLE proc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!proc) return true;  // 접근 불가(시스템/보호 프로세스) → 스킵
  HANDLE token = nullptr;
  bool elevated = false;
  if (OpenProcessToken(proc, TOKEN_QUERY, &token)) {
    TOKEN_ELEVATION elev{};
    DWORD size = 0;
    if (GetTokenInformation(token, TokenElevation, &elev, sizeof(elev),
                            &size)) {
      elevated = elev.TokenIsElevated != 0;
    }
    CloseHandle(token);
  }
  CloseHandle(proc);
  return elevated;
}

bool WindowToolsEngine::IsFullscreenWindow(HWND hwnd) const {
  LONG_PTR style = GetWindowLongPtrW(hwnd, GWL_STYLE);
  if ((style & WS_CAPTION) != 0) return false;
  HMONITOR hmon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (!GetMonitorInfoW(hmon, &mi)) return false;
  RECT wr{};
  if (!GetWindowRect(hwnd, &wr)) return false;
  return wr.left <= mi.rcMonitor.left && wr.top <= mi.rcMonitor.top &&
         wr.right >= mi.rcMonitor.right && wr.bottom >= mi.rcMonitor.bottom;
}

bool WindowToolsEngine::IsEligibleWindow(HWND hwnd,
                                         const WindowToolsConfig& cfg) const {
  if (!hwnd || !IsWindow(hwnd) || !IsWindowVisible(hwnd) || IsIconic(hwnd)) {
    return false;
  }
  if (GetAncestor(hwnd, GA_ROOT) != hwnd) return false;
  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  if (pid == GetCurrentProcessId()) return false;

  DWORD cloaked = 0;
  if (SUCCEEDED(DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, &cloaked,
                                      sizeof(cloaked))) &&
      cloaked != 0) {
    return false;
  }
  LONG_PTR style = GetWindowLongPtrW(hwnd, GWL_STYLE);
  if ((style & WS_CHILD) != 0 || (style & WS_THICKFRAME) == 0) return false;
  LONG_PTR ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
  if ((ex & (WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE)) != 0) return false;

  wchar_t cls[64]{};
  GetClassNameW(hwnd, cls, 64);
  if (wcscmp(cls, L"Progman") == 0 || wcscmp(cls, L"WorkerW") == 0 ||
      wcscmp(cls, L"Shell_TrayWnd") == 0 ||
      wcscmp(cls, L"Shell_SecondaryTrayWnd") == 0 ||
      wcscmp(cls, L"Windows.UI.Core.CoreWindow") == 0 ||
      wcscmp(cls, L"XamlExplorerHostIslandWindow") == 0 ||
      wcscmp(cls, L"MultitaskingViewFrame") == 0 ||
      wcscmp(cls, L"#32768") == 0) {
    return false;
  }

  if (IsFullscreenWindow(hwnd)) return false;
  if (IsWindowElevated(hwnd)) return false;
  std::wstring exe = GetWindowExeName(hwnd);
  if (IsExcludedExe(exe, cfg)) return false;
  return true;
}

// ---- WinEvent 콜백 ----

void CALLBACK WindowToolsEngine::WinEventProc(HWINEVENTHOOK, DWORD event,
                                              HWND hwnd, LONG id_object,
                                              LONG id_child, DWORD, DWORD) {
  auto* self = instance_;
  if (!self || !self->running_.load()) return;
  if (id_object != OBJID_WINDOW || id_child != CHILDID_SELF) return;

  switch (event) {
    case EVENT_SYSTEM_FOREGROUND: {
      auto cfg = self->GetConfigSnapshot();
      if (self->IsEligibleWindow(hwnd, cfg)) {
        self->last_external_hwnd_.store(hwnd);
      }
      if (self->flyout_visible_ && hwnd != self->target_hwnd_ &&
          hwnd != self->flyout_hwnd_ && hwnd != self->button_hwnd_) {
        self->HideFlyout();
      }
      self->RefreshOverlayButton();
      break;
    }
    case EVENT_SYSTEM_MOVESIZESTART: {
      self->BeginDrag(hwnd);
      break;
    }
    case EVENT_SYSTEM_MOVESIZEEND: {
      self->EndDrag();
      self->RefreshOverlayButton();
      break;
    }
    case EVENT_OBJECT_LOCATIONCHANGE: {
      if (self->in_drag_ && hwnd == self->drag_hwnd_) {
        self->HandleDragLocationChange(hwnd);
      } else if (!self->in_drag_ && hwnd == self->target_hwnd_ &&
                 self->button_visible_) {
        self->RefreshOverlayButton();
      }
      break;
    }
  }
}

// ---- 안 A: 타이틀바 보조 버튼 & 미리보기 플라이아웃 ----

void WindowToolsEngine::HideOverlayButton() {
  if (button_visible_ && button_hwnd_) {
    ShowWindow(button_hwnd_, SW_HIDE);
    button_visible_ = false;
  }
  button_hovered_ = false;
  if (button_hwnd_) KillTimer(button_hwnd_, kTimerHoverOpen);
}

void WindowToolsEngine::RefreshOverlayButton() {
  if (!button_hwnd_) return;
  auto cfg = GetConfigSnapshot();
  if (!cfg.size_overlay_enabled || in_drag_) {
    HideOverlayButton();
    if (!cfg.size_overlay_enabled) HideFlyout();
    return;
  }

  HWND fg = GetForegroundWindow();
  if (fg == button_hwnd_ || fg == flyout_hwnd_) return;
  if (!IsEligibleWindow(fg, cfg)) {
    target_hwnd_ = nullptr;
    HideOverlayButton();
    HideFlyout();
    return;
  }

  last_external_hwnd_.store(fg);
  target_hwnd_ = fg;

  RECT win_rect{};
  RECT vis_rect{};
  if (!GetWindowRect(fg, &win_rect) || !GetVisibleBounds(fg, &vis_rect)) {
    HideOverlayButton();
    return;
  }

  double scale = DpiScaleOf(fg);
  int btn_w = static_cast<int>(std::round(34.0 * scale));
  int btn_h = static_cast<int>(std::round(24.0 * scale));

  // DWMWA_CAPTION_BUTTON_BOUNDS (1순위: Win11/Electron/Edge/VS Code 호환)
  RECT cap_btns{};
  int bx = 0;
  int by = 0;
  bool placed = false;
  if (SUCCEEDED(DwmGetWindowAttribute(fg, DWMWA_CAPTION_BUTTON_BOUNDS,
                                      &cap_btns, sizeof(cap_btns))) &&
      cap_btns.right > cap_btns.left && cap_btns.bottom > cap_btns.top) {
    int cap_h = cap_btns.bottom - cap_btns.top;
    if (cap_h >= 16) {
      btn_h = std::min(cap_h, static_cast<int>(std::round(28.0 * scale)));
    }
    bx = win_rect.left + cap_btns.left - btn_w -
         static_cast<int>(std::round(4.0 * scale));
    by = win_rect.top + cap_btns.top + (cap_h - btn_h) / 2;
    placed = true;
  }

  if (!placed) {
    TITLEBARINFO tbi{};
    tbi.cbSize = sizeof(tbi);
    if (GetTitleBarInfo(fg, &tbi) && tbi.rcTitleBar.bottom > tbi.rcTitleBar.top) {
      int tb_h = tbi.rcTitleBar.bottom - tbi.rcTitleBar.top;
      btn_h = std::min(tb_h - 4, static_cast<int>(std::round(26.0 * scale)));
      bx = vis_rect.right - static_cast<int>(std::round(142.0 * scale)) - btn_w;
      by = tbi.rcTitleBar.top + (tb_h - btn_h) / 2;
      placed = true;
    }
  }

  if (!placed) {
    bx = vis_rect.right - static_cast<int>(std::round(142.0 * scale)) - btn_w;
    by = vis_rect.top + static_cast<int>(std::round(6.0 * scale));
  }

  // 창 영역 안으로 안전 클램핑
  if (bx < vis_rect.left + 8 || bx + btn_w > vis_rect.right) {
    HideOverlayButton();
    return;
  }

  button_rect_ = RECT{bx, by, bx + btn_w, by + btn_h};
  PaintButtonWindow();
  if (!button_visible_) {
    ShowWindow(button_hwnd_, SW_SHOWNOACTIVATE);
    button_visible_ = true;
  }
}

void WindowToolsEngine::PaintButtonWindow() {
  if (!button_hwnd_) return;
  auto cfg = GetConfigSnapshot();
  int w = button_rect_.right - button_rect_.left;
  int h = button_rect_.bottom - button_rect_.top;
  if (w <= 4 || h <= 4) return;

  HDC mem_dc = nullptr;
  HBITMAP old_bmp = nullptr;
  void* bits = nullptr;
  HBITMAP dib = CreateTopDownDib(w, h, &mem_dc, &old_bmp, &bits);
  if (!dib) return;

  {
    Gdiplus::Graphics g(mem_dc);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.Clear(Gdiplus::Color(0, 0, 0, 0));

    bool active = button_hovered_ || flyout_visible_;
    Gdiplus::Color bg = active
                            ? (cfg.is_dark ? Gdiplus::Color(235, 0, 97, 164)
                                           : Gdiplus::Color(240, 0, 97, 164))
                            : (cfg.is_dark ? Gdiplus::Color(195, 30, 41, 59)
                                           : Gdiplus::Color(215, 241, 245, 249));
    Gdiplus::Color border =
        active ? Gdiplus::Color(255, 56, 189, 248)
               : (cfg.is_dark ? Gdiplus::Color(170, 148, 163, 184)
                              : Gdiplus::Color(160, 148, 163, 184));
    Gdiplus::Color fg =
        active ? Gdiplus::Color(255, 255, 255, 255)
               : (cfg.is_dark ? Gdiplus::Color(255, 226, 232, 240)
                              : Gdiplus::Color(255, 0, 97, 164));

    std::unique_ptr<Gdiplus::GraphicsPath> pill(
        CreateRoundedRect(0.75f, 0.75f, w - 1.5f, h - 1.5f, 6.0f));
    Gdiplus::SolidBrush fill(bg);
    Gdiplus::Pen pen(border, 1.1f);
    g.FillPath(&fill, pill.get());
    g.DrawPath(&pen, pill.get());

    // [◫] 미니 창 아이콘
    Gdiplus::REAL iw = std::min(15.0f, w * 0.50f);
    Gdiplus::REAL ih = std::min(11.0f, h * 0.52f);
    Gdiplus::REAL ix = (w - iw) * 0.5f;
    Gdiplus::REAL iy = (h - ih) * 0.5f;
    Gdiplus::Pen icon_pen(fg, 1.35f);
    g.DrawRectangle(&icon_pen, ix, iy, iw, ih);
    Gdiplus::SolidBrush inner_fill(fg);
    g.FillRectangle(&inner_fill, ix + 2.0f, iy + 2.0f, iw * 0.45f, ih * 0.48f);
  }

  UpdateLayeredFromBitmap(button_hwnd_, button_rect_.left, button_rect_.top, w,
                          h, bits, mem_dc, old_bmp, dib);
}

void WindowToolsEngine::ShowFlyout(bool from_hotkey) {
  if (!flyout_hwnd_) return;
  auto cfg = GetConfigSnapshot();
  if (!cfg.size_overlay_enabled && !from_hotkey) return;

  HWND target = from_hotkey ? GetForegroundWindow() : target_hwnd_;
  if (!target || target == flyout_hwnd_ || target == button_hwnd_) {
    target = last_external_hwnd_.load();
  }
  if (!IsEligibleWindow(target, cfg)) return;

  target_hwnd_ = target;
  last_external_hwnd_.store(target);
  flyout_from_hotkey_ = from_hotkey;
  hovered_preset_ = -1;
  hovered_save_btn_ = false;
  outside_ticks_ = 0;

  if (!GetVisibleBounds(target, &flyout_current_vis_)) return;
  HMONITOR hmon = MonitorFromWindow(target, MONITOR_DEFAULTTONEAREST);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (!GetMonitorInfoW(hmon, &mi)) return;
  flyout_monitor_work_ = mi.rcWork;
  flyout_monitor_full_ = mi.rcMonitor;

  flyout_scale_ = DpiScaleOf(target);
  int count = static_cast<int>(cfg.presets.size());
  int rows = std::max(1, (count + 1) / 2);

  flyout_width_ = static_cast<int>(std::round(396.0 * flyout_scale_));
  int header_h = static_cast<int>(std::round(42.0 * flyout_scale_));
  int preview_h = static_cast<int>(std::round(132.0 * flyout_scale_));
  int row_h = static_cast<int>(std::round(50.0 * flyout_scale_));
  int gap_y = static_cast<int>(std::round(7.0 * flyout_scale_));
  int foot_h = static_cast<int>(std::round(42.0 * flyout_scale_));
  int pad = static_cast<int>(std::round(14.0 * flyout_scale_));
  flyout_height_ = pad + header_h + preview_h + rows * row_h +
                   std::max(0, rows - 1) * gap_y +
                   static_cast<int>(std::round(14.0 * flyout_scale_)) + foot_h +
                   pad;

  int fx = button_visible_ ? (button_rect_.right - flyout_width_)
                           : (flyout_current_vis_.right - flyout_width_ - 12);
  int fy = button_visible_
               ? (button_rect_.bottom + static_cast<int>(std::round(6.0 * flyout_scale_)))
               : (flyout_current_vis_.top + static_cast<int>(std::round(38.0 * flyout_scale_)));

  // 모니터 작업 영역 안으로 클램핑
  fx = std::clamp(fx, static_cast<int>(mi.rcWork.left + 8),
                  static_cast<int>(mi.rcWork.right - flyout_width_ - 8));
  fy = std::clamp(fy, static_cast<int>(mi.rcWork.top + 8),
                  static_cast<int>(mi.rcWork.bottom - flyout_height_ - 8));

  SetWindowPos(flyout_hwnd_, HWND_TOPMOST, fx, fy, flyout_width_,
               flyout_height_, SWP_NOACTIVATE);
  PaintFlyoutWindow();
  ShowWindow(flyout_hwnd_, SW_SHOWNOACTIVATE);
  flyout_visible_ = true;
  if (button_visible_) PaintButtonWindow();
  SetTimer(flyout_hwnd_, kTimerFlyoutWatch, 100, nullptr);
}

void WindowToolsEngine::HideFlyout() {
  if (!flyout_hwnd_) return;
  KillTimer(flyout_hwnd_, kTimerFlyoutWatch);
  if (flyout_visible_) {
    ShowWindow(flyout_hwnd_, SW_HIDE);
    flyout_visible_ = false;
  }
  flyout_from_hotkey_ = false;
  hovered_preset_ = -1;
  hovered_save_btn_ = false;
  outside_ticks_ = 0;
  if (button_visible_) PaintButtonWindow();
}

void WindowToolsEngine::PaintFlyoutWindow() {
  if (!flyout_hwnd_) return;
  auto cfg = GetConfigSnapshot();
  bool dark = cfg.is_dark;
  bool ko = (cfg.lang != L"en");
  double s = flyout_scale_;
  int w = flyout_width_;
  int h = flyout_height_;

  RECT fly_win{};
  GetWindowRect(flyout_hwnd_, &fly_win);

  HDC mem_dc = nullptr;
  HBITMAP old_bmp = nullptr;
  void* bits = nullptr;
  HBITMAP dib = CreateTopDownDib(w, h, &mem_dc, &old_bmp, &bits);
  if (!dib) return;

  preset_hit_rects_.clear();

  {
    Gdiplus::Graphics g(mem_dc);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
    g.Clear(Gdiplus::Color(0, 0, 0, 0));

    // 테마 팔레트
    Gdiplus::Color card_bg = dark ? Gdiplus::Color(246, 20, 29, 43)
                                  : Gdiplus::Color(248, 255, 255, 255);
    Gdiplus::Color card_bd = dark ? Gdiplus::Color(220, 71, 85, 105)
                                  : Gdiplus::Color(210, 203, 213, 225);
    Gdiplus::Color txt_main = dark ? Gdiplus::Color(255, 241, 245, 249)
                                   : Gdiplus::Color(255, 15, 23, 42);
    Gdiplus::Color txt_sub = dark ? Gdiplus::Color(255, 148, 163, 184)
                                  : Gdiplus::Color(255, 100, 116, 139);
    Gdiplus::Color accent = dark ? Gdiplus::Color(255, 56, 189, 248)
                                 : Gdiplus::Color(255, 0, 97, 164);
    Gdiplus::Color chip_bg = dark ? Gdiplus::Color(255, 12, 74, 110)
                                  : Gdiplus::Color(255, 224, 242, 254);
    Gdiplus::Color chip_txt = dark ? Gdiplus::Color(255, 186, 230, 253)
                                   : Gdiplus::Color(255, 0, 97, 164);

    // 외곽 카드
    std::unique_ptr<Gdiplus::GraphicsPath> outer(
        CreateRoundedRect(1.0f, 1.0f, w - 2.0f, h - 2.0f, static_cast<Gdiplus::REAL>(13.0 * s)));
    Gdiplus::SolidBrush bg_br(card_bg);
    Gdiplus::Pen bd_pen(card_bd, 1.2f);
    g.FillPath(&bg_br, outer.get());
    g.DrawPath(&bd_pen, outer.get());

    const wchar_t* font_name = ko ? L"Malgun Gothic" : L"Segoe UI";
    Gdiplus::Font font_title(font_name, static_cast<Gdiplus::REAL>(10.2 * s),
                             Gdiplus::FontStyleBold, Gdiplus::UnitPoint);
    Gdiplus::Font font_bold(font_name, static_cast<Gdiplus::REAL>(9.6 * s),
                            Gdiplus::FontStyleBold, Gdiplus::UnitPoint);
    Gdiplus::Font font_sub(font_name, static_cast<Gdiplus::REAL>(8.0 * s),
                           Gdiplus::FontStyleRegular, Gdiplus::UnitPoint);
    Gdiplus::Font font_chip(font_name, static_cast<Gdiplus::REAL>(7.8 * s),
                            Gdiplus::FontStyleBold, Gdiplus::UnitPoint);

    Gdiplus::SolidBrush br_main(txt_main);
    Gdiplus::SolidBrush br_sub(txt_sub);
    Gdiplus::SolidBrush br_accent(accent);

    int pad = static_cast<int>(std::round(14.0 * s));
    int inner_w = w - pad * 2;
    int y = pad;

    // 1) 헤더
    std::wstring title = ko ? L"\uCC3D \uD06C\uAE30 \uD504\uB9AC\uC14B"
                            : L"Window Size Presets";
    g.DrawString(title.c_str(), -1, &font_title,
                 Gdiplus::PointF(static_cast<Gdiplus::REAL>(pad),
                                 static_cast<Gdiplus::REAL>(y + 3 * s)),
                 &br_main);

    int mon_w = flyout_monitor_full_.right - flyout_monitor_full_.left;
    int mon_h = flyout_monitor_full_.bottom - flyout_monitor_full_.top;
    std::wstring mon_txt = FormatDims(mon_w, mon_h);
    Gdiplus::RectF chip_rect(static_cast<Gdiplus::REAL>(w - pad - 104 * s),
                             static_cast<Gdiplus::REAL>(y + 1 * s),
                             static_cast<Gdiplus::REAL>(104 * s),
                             static_cast<Gdiplus::REAL>(23 * s));
    std::unique_ptr<Gdiplus::GraphicsPath> chip_path(CreateRoundedRect(
        chip_rect.X, chip_rect.Y, chip_rect.Width, chip_rect.Height,
        static_cast<Gdiplus::REAL>(11.0 * s)));
    Gdiplus::SolidBrush chip_br(chip_bg);
    g.FillPath(&chip_br, chip_path.get());
    Gdiplus::StringFormat sf_center;
    sf_center.SetAlignment(Gdiplus::StringAlignmentCenter);
    sf_center.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    Gdiplus::SolidBrush chip_txt_br(chip_txt);
    g.DrawString(mon_txt.c_str(), -1, &font_chip, chip_rect, &sf_center,
                 &chip_txt_br);

    y += static_cast<int>(std::round(34.0 * s));

    // 구분선
    Gdiplus::Pen sep_pen(dark ? Gdiplus::Color(90, 148, 163, 184)
                              : Gdiplus::Color(160, 226, 232, 240),
                         1.0f);
    g.DrawLine(&sep_pen, static_cast<Gdiplus::REAL>(pad),
               static_cast<Gdiplus::REAL>(y),
               static_cast<Gdiplus::REAL>(w - pad),
               static_cast<Gdiplus::REAL>(y));
    y += static_cast<int>(std::round(10.0 * s));

    // 2) 미니 모니터 비율 미리보기
    int prev_box_h = static_cast<int>(std::round(118.0 * s));
    Gdiplus::RectF mon_box(static_cast<Gdiplus::REAL>(pad),
                           static_cast<Gdiplus::REAL>(y),
                           static_cast<Gdiplus::REAL>(inner_w),
                           static_cast<Gdiplus::REAL>(prev_box_h));
    std::unique_ptr<Gdiplus::GraphicsPath> mon_path(
        CreateRoundedRect(mon_box.X, mon_box.Y, mon_box.Width, mon_box.Height,
                          static_cast<Gdiplus::REAL>(9.0 * s)));
    Gdiplus::SolidBrush mon_bg(Gdiplus::Color(255, 15, 23, 42));
    Gdiplus::Pen mon_bd(Gdiplus::Color(255, 51, 65, 85), 1.6f);
    g.FillPath(&mon_bg, mon_path.get());
    g.DrawPath(&mon_bd, mon_path.get());

    // 작업 영역 축소 사각형
    int work_w = std::max(1L, flyout_monitor_work_.right - flyout_monitor_work_.left);
    int work_h = std::max(1L, flyout_monitor_work_.bottom - flyout_monitor_work_.top);
    Gdiplus::REAL scr_pad = static_cast<Gdiplus::REAL>(9.0 * s);
    Gdiplus::REAL avail_w = mon_box.Width - scr_pad * 2;
    Gdiplus::REAL avail_h = mon_box.Height - scr_pad * 2 - static_cast<Gdiplus::REAL>(6.0 * s);
    Gdiplus::REAL ratio = std::min(avail_w / work_w, avail_h / work_h);
    Gdiplus::REAL sw = work_w * ratio;
    Gdiplus::REAL sh = work_h * ratio;
    Gdiplus::REAL sx = mon_box.X + (mon_box.Width - sw) * 0.5f;
    Gdiplus::REAL sy = mon_box.Y + (mon_box.Height - static_cast<Gdiplus::REAL>(6.0 * s) - sh) * 0.5f;

    Gdiplus::SolidBrush scr_bg(Gdiplus::Color(255, 30, 41, 59));
    Gdiplus::Pen scr_bd(Gdiplus::Color(110, 148, 163, 184), 1.0f);
    g.FillRectangle(&scr_bg, sx, sy, sw, sh);
    g.DrawRectangle(&scr_bd, sx, sy, sw, sh);
    // 미니 작업 표시줄
    Gdiplus::SolidBrush tb_br(Gdiplus::Color(220, 51, 65, 85));
    g.FillRectangle(&tb_br, sx, sy + sh, sw, static_cast<Gdiplus::REAL>(4.5 * s));

    // 현재 창 점선 윤곽
    Gdiplus::REAL cx = sx + (flyout_current_vis_.left - flyout_monitor_work_.left) * ratio;
    Gdiplus::REAL cy = sy + (flyout_current_vis_.top - flyout_monitor_work_.top) * ratio;
    Gdiplus::REAL cw = (flyout_current_vis_.right - flyout_current_vis_.left) * ratio;
    Gdiplus::REAL ch = (flyout_current_vis_.bottom - flyout_current_vis_.top) * ratio;
    Gdiplus::Pen cur_pen(Gdiplus::Color(140, 203, 213, 225), 1.1f);
    cur_pen.SetDashStyle(Gdiplus::DashStyleDash);
    g.DrawRectangle(&cur_pen, std::max(sx, cx), std::max(sy, cy),
                    std::min(sw, cw), std::min(sh, ch));

    // 미리보기 대상 (호버된 프리셋 or 현재 창)
    RECT target_rect = flyout_current_vis_;
    bool clamped_size = false;
    bool showing_preview = false;
    if (hovered_preset_ >= 0 &&
        hovered_preset_ < static_cast<int>(cfg.presets.size())) {
      const auto& p = cfg.presets[hovered_preset_];
      target_rect = ComputeClampedVisibleBoundsCpp(flyout_current_vis_, p.width,
                                                   p.height, flyout_monitor_work_);
      clamped_size = (target_rect.right - target_rect.left) < p.width ||
                     (target_rect.bottom - target_rect.top) < p.height;
      showing_preview = true;
    }

    int tw_px = target_rect.right - target_rect.left;
    int th_px = target_rect.bottom - target_rect.top;
    Gdiplus::REAL px = sx + (target_rect.left - flyout_monitor_work_.left) * ratio;
    Gdiplus::REAL py = sy + (target_rect.top - flyout_monitor_work_.top) * ratio;
    Gdiplus::REAL pw = tw_px * ratio;
    Gdiplus::REAL ph = th_px * ratio;

    Gdiplus::SolidBrush pv_fill(showing_preview
                                    ? Gdiplus::Color(92, 56, 189, 248)
                                    : Gdiplus::Color(55, 148, 163, 184));
    Gdiplus::Pen pv_pen(showing_preview ? Gdiplus::Color(255, 56, 189, 248)
                                        : Gdiplus::Color(200, 148, 163, 184),
                        1.8f);
    g.FillRectangle(&pv_fill, px, py, pw, ph);
    g.DrawRectangle(&pv_pen, px, py, pw, ph);

    int pct_w = static_cast<int>(std::round(tw_px * 100.0 / work_w));
    int pct_h = static_cast<int>(std::round(th_px * 100.0 / work_h));
    std::wstring line1 = FormatDims(tw_px, th_px);
    std::wstring line2 =
        clamped_size
            ? (ko ? L"\uBAA8\uB2C8\uD130 \uD06C\uAE30\uC5D0 \uB9DE\uCDB0 \uC870\uC815"
                  : L"Clamped to work area")
            : (std::to_wstring(pct_w) + L"% \u00D7 " + std::to_wstring(pct_h) +
               L"%");

    Gdiplus::SolidBrush pv_txt(Gdiplus::Color(255, 240, 249, 255));
    Gdiplus::SolidBrush pv_sub(clamped_size ? Gdiplus::Color(255, 253, 224, 71)
                                            : Gdiplus::Color(255, 186, 230, 253));
    Gdiplus::RectF r_line1(mon_box.X, mon_box.Y + mon_box.Height * 0.30f,
                           mon_box.Width, static_cast<Gdiplus::REAL>(20 * s));
    Gdiplus::RectF r_line2(mon_box.X, mon_box.Y + mon_box.Height * 0.50f,
                           mon_box.Width, static_cast<Gdiplus::REAL>(18 * s));
    g.DrawString(line1.c_str(), -1, &font_bold, r_line1, &sf_center, &pv_txt);
    g.DrawString(line2.c_str(), -1, &font_sub, r_line2, &sf_center, &pv_sub);

    y += prev_box_h + static_cast<int>(std::round(12.0 * s));

    // 3) 2열 프리셋 카드 그리드
    int gap_x = static_cast<int>(std::round(8.0 * s));
    int gap_y = static_cast<int>(std::round(7.0 * s));
    int card_w = (inner_w - gap_x) / 2;
    int card_h = static_cast<int>(std::round(50.0 * s));

    int cur_w = flyout_current_vis_.right - flyout_current_vis_.left;
    int cur_h = flyout_current_vis_.bottom - flyout_current_vis_.top;

    for (size_t i = 0; i < cfg.presets.size(); ++i) {
      int col = static_cast<int>(i % 2);
      int row = static_cast<int>(i / 2);
      int cx0 = pad + col * (card_w + gap_x);
      int cy0 = y + row * (card_h + gap_y);
      RECT hr{cx0, cy0, cx0 + card_w, cy0 + card_h};
      preset_hit_rects_.push_back(hr);

      const auto& p = cfg.presets[i];
      bool hovered = (static_cast<int>(i) == hovered_preset_);
      bool matched = (std::abs(cur_w - p.width) <= 2 &&
                      std::abs(cur_h - p.height) <= 2);

      Gdiplus::Color pbg =
          hovered ? (dark ? Gdiplus::Color(255, 12, 74, 110)
                          : Gdiplus::Color(255, 224, 242, 254))
                  : (dark ? Gdiplus::Color(255, 30, 41, 59)
                          : Gdiplus::Color(255, 248, 250, 252));
      Gdiplus::Color pbd =
          (hovered || matched) ? accent
                               : (dark ? Gdiplus::Color(255, 51, 65, 85)
                                       : Gdiplus::Color(255, 226, 232, 240));

      std::unique_ptr<Gdiplus::GraphicsPath> pp(CreateRoundedRect(
          static_cast<Gdiplus::REAL>(cx0), static_cast<Gdiplus::REAL>(cy0),
          static_cast<Gdiplus::REAL>(card_w), static_cast<Gdiplus::REAL>(card_h),
          static_cast<Gdiplus::REAL>(9.0 * s)));
      Gdiplus::SolidBrush pbg_br(pbg);
      Gdiplus::Pen pbd_pen(pbd, (hovered || matched) ? 1.6f : 1.0f);
      g.FillPath(&pbg_br, pp.get());
      g.DrawPath(&pbd_pen, pp.get());

      // 미니 비율 아이콘
      bool tall = p.height > p.width;
      Gdiplus::REAL rw = static_cast<Gdiplus::REAL>((tall ? 15.0 : 24.0) * s);
      Gdiplus::REAL rh = static_cast<Gdiplus::REAL>((tall ? 21.0 : 16.0) * s);
      Gdiplus::REAL rx = cx0 + static_cast<Gdiplus::REAL>(10.0 * s) +
                         (static_cast<Gdiplus::REAL>(24.0 * s) - rw) * 0.5f;
      Gdiplus::REAL ry = cy0 + (card_h - rh) * 0.5f;
      Gdiplus::Pen rpen((hovered || matched) ? accent : txt_sub, 1.4f);
      g.DrawRectangle(&rpen, rx, ry, rw, rh);

      // 해상도 + 라벨
      std::wstring dims = FormatDims(p.width, p.height);
      Gdiplus::REAL tx = cx0 + static_cast<Gdiplus::REAL>(42.0 * s);
      g.DrawString(dims.c_str(), -1, &font_bold,
                   Gdiplus::PointF(tx, static_cast<Gdiplus::REAL>(cy0 + 8.0 * s)),
                   &br_main);
      std::wstring sub = p.label.empty() ? L"" : p.label;
      if (matched) {
        sub += (sub.empty() ? L"" : L" \u00B7 ") +
               std::wstring(ko ? L"\uD604\uC7AC" : L"Current");
      }
      g.DrawString(sub.c_str(), -1, &font_sub,
                   Gdiplus::PointF(tx, static_cast<Gdiplus::REAL>(cy0 + 27.0 * s)),
                   matched ? &br_accent : &br_sub);
    }

    int rows = std::max(1, (static_cast<int>(cfg.presets.size()) + 1) / 2);
    y += rows * card_h + std::max(0, rows - 1) * gap_y +
         static_cast<int>(std::round(12.0 * s));

    // 4) 푸터
    g.DrawLine(&sep_pen, static_cast<Gdiplus::REAL>(pad),
               static_cast<Gdiplus::REAL>(y),
               static_cast<Gdiplus::REAL>(w - pad),
               static_cast<Gdiplus::REAL>(y));
    y += static_cast<int>(std::round(8.0 * s));

    std::wstring foot_note =
        ko ? L"\uC678\uACFD\uC120 \uAE30\uC900 \u00B7 \uBAA8\uB2C8\uD130 \uB0B4 \uC720\uC9C0"
           : L"Outer bounds \u00B7 Stay on screen";
    g.DrawString(foot_note.c_str(), -1, &font_sub,
                 Gdiplus::PointF(static_cast<Gdiplus::REAL>(pad),
                                 static_cast<Gdiplus::REAL>(y + 8.0 * s)),
                 &br_sub);

    int sb_w = static_cast<int>(std::round(108.0 * s));
    int sb_h = static_cast<int>(std::round(28.0 * s));
    save_btn_hit_rect_ = RECT{w - pad - sb_w, y + 2, w - pad, y + 2 + sb_h};
    std::unique_ptr<Gdiplus::GraphicsPath> sbp(CreateRoundedRect(
        static_cast<Gdiplus::REAL>(save_btn_hit_rect_.left),
        static_cast<Gdiplus::REAL>(save_btn_hit_rect_.top),
        static_cast<Gdiplus::REAL>(sb_w), static_cast<Gdiplus::REAL>(sb_h),
        static_cast<Gdiplus::REAL>(7.0 * s)));
    Gdiplus::SolidBrush sb_bg(hovered_save_btn_ ? accent : chip_bg);
    g.FillPath(&sb_bg, sbp.get());
    std::wstring save_txt = ko ? L"+ \uD604\uC7AC \uCC3D \uC800\uC7A5" : L"+ Save size";
    Gdiplus::SolidBrush sb_fg(hovered_save_btn_
                                  ? Gdiplus::Color(255, 255, 255, 255)
                                  : chip_txt);
    Gdiplus::RectF sbr(static_cast<Gdiplus::REAL>(save_btn_hit_rect_.left),
                       static_cast<Gdiplus::REAL>(save_btn_hit_rect_.top),
                       static_cast<Gdiplus::REAL>(sb_w),
                       static_cast<Gdiplus::REAL>(sb_h));
    g.DrawString(save_txt.c_str(), -1, &font_chip, sbr, &sf_center, &sb_fg);
  }

  UpdateLayeredFromBitmap(flyout_hwnd_, fly_win.left, fly_win.top, w, h, bits,
                          mem_dc, old_bmp, dib);
}

void WindowToolsEngine::HandleFlyoutMouseMove(int x, int y) {
  int new_hover = -1;
  for (size_t i = 0; i < preset_hit_rects_.size(); ++i) {
    POINT pt{x, y};
    if (PtInRect(&preset_hit_rects_[i], pt)) {
      new_hover = static_cast<int>(i);
      break;
    }
  }
  POINT pt{x, y};
  bool new_save = PtInRect(&save_btn_hit_rect_, pt) != FALSE;
  if (new_hover != hovered_preset_ || new_save != hovered_save_btn_) {
    hovered_preset_ = new_hover;
    hovered_save_btn_ = new_save;
    PaintFlyoutWindow();
  }
}

void WindowToolsEngine::HandleFlyoutClick(int x, int y) {
  POINT pt{x, y};
  if (PtInRect(&save_btn_hit_rect_, pt)) {
    HWND t = target_hwnd_;
    if (t && IsWindow(t) && notify_hwnd_) {
      RECT vis{};
      if (GetVisibleBounds(t, &vis)) {
        int w = vis.right - vis.left;
        int h = vis.bottom - vis.top;
        PostMessageW(notify_hwnd_, WM_APP_SAVE_WINDOW_PRESET,
                     static_cast<WPARAM>(w), static_cast<LPARAM>(h));
      }
    }
    HideFlyout();
    return;
  }

  for (size_t i = 0; i < preset_hit_rects_.size(); ++i) {
    if (PtInRect(&preset_hit_rects_[i], pt)) {
      ApplyPresetToTarget(static_cast<int>(i));
      HideFlyout();
      return;
    }
  }
}

void WindowToolsEngine::ApplyPresetToTarget(int preset_index) {
  auto cfg = GetConfigSnapshot();
  if (preset_index < 0 ||
      preset_index >= static_cast<int>(cfg.presets.size())) {
    return;
  }
  HWND hwnd = target_hwnd_;
  if (!hwnd || !IsWindow(hwnd) || IsHungAppWindow(hwnd)) return;

  const auto& p = cfg.presets[preset_index];

  // 최대화 상태면 먼저 복원한다.
  if (IsZoomed(hwnd)) {
    ShowWindow(hwnd, SW_RESTORE);
  }

  RECT outer{};
  RECT vis{};
  if (!GetWindowRect(hwnd, &outer) || !GetVisibleBounds(hwnd, &vis)) return;

  HMONITOR hmon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (!GetMonitorInfoW(hmon, &mi)) return;

  RECT desired_vis =
      ComputeClampedVisibleBoundsCpp(vis, p.width, p.height, mi.rcWork);
  int pad_l = vis.left - outer.left;
  int pad_t = vis.top - outer.top;
  int pad_r = outer.right - vis.right;
  int pad_b = outer.bottom - vis.bottom;

  int out_x = desired_vis.left - pad_l;
  int out_y = desired_vis.top - pad_t;
  int out_w = (desired_vis.right - desired_vis.left) + pad_l + pad_r;
  int out_h = (desired_vis.bottom - desired_vis.top) + pad_t + pad_b;

  SetWindowPos(hwnd, nullptr, out_x, out_y, out_w, out_h,
               SWP_NOZORDER | SWP_NOACTIVATE);

  // SW_RESTORE 또는 DPI 전환 직후 DWM 테두리가 미세하게 달라졌다면 1회 보정.
  RECT outer2{};
  RECT vis2{};
  if (GetWindowRect(hwnd, &outer2) && GetVisibleBounds(hwnd, &vis2)) {
    int pad_l2 = vis2.left - outer2.left;
    int pad_t2 = vis2.top - outer2.top;
    int pad_r2 = outer2.right - vis2.right;
    int pad_b2 = outer2.bottom - vis2.bottom;
    if (pad_l2 != pad_l || pad_t2 != pad_t || pad_r2 != pad_r || pad_b2 != pad_b) {
      int nx = desired_vis.left - pad_l2;
      int ny = desired_vis.top - pad_t2;
      int nw = (desired_vis.right - desired_vis.left) + pad_l2 + pad_r2;
      int nh = (desired_vis.bottom - desired_vis.top) + pad_t2 + pad_b2;
      SetWindowPos(hwnd, nullptr, nx, ny, nw, nh, SWP_NOZORDER | SWP_NOACTIVATE);
    }
  }

  RefreshOverlayButton();
}

// ---- 방식 S2: 드래그 구간 한정(WH_MOUSE_LL) 실시간 자석 창/모니터 스냅 ----

void WindowToolsEngine::CaptureDragSnapshot(HWND hwnd) {
  if (!GetCursorPos(&drag_anchor_cursor_)) return;
  if (!GetWindowRect(hwnd, &drag_anchor_outer_)) return;
  if (!GetVisibleBounds(hwnd, &drag_anchor_vis_)) return;
  drag_virtual_cursor_ = drag_anchor_cursor_;
  drag_expected_cursor_ = drag_anchor_cursor_;
  drag_pad_left_ = drag_anchor_vis_.left - drag_anchor_outer_.left;
  drag_pad_top_ = drag_anchor_vis_.top - drag_anchor_outer_.top;
  drag_pad_right_ = drag_anchor_outer_.right - drag_anchor_vis_.right;
  drag_pad_bottom_ = drag_anchor_outer_.bottom - drag_anchor_vis_.bottom;
  waiting_for_unmaximize_ = false;
}

void WindowToolsEngine::BeginDrag(HWND hwnd) {
  EndDrag();
  drag_cfg_ = GetConfigSnapshot();
  HideOverlayButton();
  HideFlyout();
  if (!drag_cfg_.magnetic_snap_enabled) return;
  if (!IsEligibleWindow(hwnd, drag_cfg_)) return;

  // 테두리 리사이즈가 아닌 제목 표시줄 이동인지 판정.
  POINT pt_start{};
  if (GetCursorPos(&pt_start)) {
    DWORD_PTR hit = 0;
    if (SendMessageTimeoutW(hwnd, WM_NCHITTEST, 0,
                            MAKELPARAM(pt_start.x, pt_start.y),
                            SMTO_NORMAL | SMTO_ABORTIFHUNG, 25, &hit)) {
      if (hit >= HTLEFT && hit <= HTBOTTOMRIGHT) return;
    }
  }

  drag_monitors_work_.clear();
  drag_monitors_full_.clear();
  std::pair<std::vector<RECT>*, std::vector<RECT>*> mon_pair{
      &drag_monitors_work_, &drag_monitors_full_};
  EnumDisplayMonitors(nullptr, nullptr, EnumMonitorsProc,
                      reinterpret_cast<LPARAM>(&mon_pair));

  drag_neighbors_vis_.clear();
  EnumWindowsSnapCtx wctx{hwnd, GetCurrentProcessId(), &drag_neighbors_vis_};
  EnumWindows(EnumNeighborsProc, reinterpret_cast<LPARAM>(&wctx));

  drag_hwnd_ = hwnd;
  in_drag_ = true;
  last_snapped_x_ = false;
  last_snapped_y_ = false;
  last_aero_yield_ = false;
  guide_v_visible_ = false;
  guide_h_visible_ = false;
  guide_update_pending_ = false;

  if (IsZoomed(hwnd)) {
    waiting_for_unmaximize_ = true;
  } else {
    CaptureDragSnapshot(hwnd);
  }

  mouse_hook_ = SetWindowsHookExW(WH_MOUSE_LL, LowLevelMouseProc, hinstance_, 0);
  if (msg_hwnd_) {
    SetTimer(msg_hwnd_, kTimerDragSafety, 100, nullptr);
  }
}

void WindowToolsEngine::HandleDragLocationChange(HWND hwnd) {
  if (!in_drag_ || hwnd != drag_hwnd_) return;
  if (waiting_for_unmaximize_) {
    if (!IsZoomed(hwnd)) {
      CaptureDragSnapshot(hwnd);
    }
    return;
  }
  // 멀티 모니터 DPI 혼합 환경에서 드래그 중 창 크기가 바뀌면 기준점을 갱신.
  RECT vis{};
  if (GetVisibleBounds(hwnd, &vis)) {
    int cur_w = vis.right - vis.left;
    int cur_h = vis.bottom - vis.top;
    int anc_w = drag_anchor_vis_.right - drag_anchor_vis_.left;
    int anc_h = drag_anchor_vis_.bottom - drag_anchor_vis_.top;
    if (std::abs(cur_w - anc_w) > 4 || std::abs(cur_h - anc_h) > 4) {
      CaptureDragSnapshot(hwnd);
    }
  }
}

void WindowToolsEngine::EndDrag() {
  if (mouse_hook_) {
    UnhookWindowsHookEx(mouse_hook_);
    mouse_hook_ = nullptr;
  }
  if (msg_hwnd_) {
    KillTimer(msg_hwnd_, kTimerDragSafety);
  }
  HideGuideWindows();

  if (in_drag_ && drag_hwnd_ && IsWindow(drag_hwnd_) && !IsZoomed(drag_hwnd_) &&
      !last_aero_yield_ && (last_snapped_x_ || last_snapped_y_)) {
    // 자체 드래그 루프를 쓰는 앱도 마우스 해제 시 0px 오차로 최종 정렬.
    RECT cur_outer{};
    RECT cur_vis{};
    if (GetWindowRect(drag_hwnd_, &cur_outer) &&
        GetVisibleBounds(drag_hwnd_, &cur_vis)) {
      int pad_l = cur_vis.left - cur_outer.left;
      int pad_t = cur_vis.top - cur_outer.top;
      int target_l = last_snapped_x_ ? last_snap_left_ : cur_vis.left;
      int target_t = last_snapped_y_ ? last_snap_top_ : cur_vis.top;
      if (std::abs(cur_vis.left - target_l) <= 4 &&
          std::abs(cur_vis.top - target_t) <= 4 &&
          (cur_vis.left != target_l || cur_vis.top != target_t)) {
        SetWindowPos(drag_hwnd_, nullptr, target_l - pad_l, target_t - pad_t, 0,
                     0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
      }
    }
  }

  in_drag_ = false;
  waiting_for_unmaximize_ = false;
  drag_hwnd_ = nullptr;
  last_snapped_x_ = false;
  last_snapped_y_ = false;
  guide_update_pending_ = false;
}

LRESULT CALLBACK WindowToolsEngine::LowLevelMouseProc(int code, WPARAM wparam,
                                                      LPARAM lparam) {
  auto* self = instance_;
  if (code != HC_ACTION || !self || !self->in_drag_) {
    return CallNextHookEx(nullptr, code, wparam, lparam);
  }

  if (wparam == WM_LBUTTONUP) {
    if (self->msg_hwnd_) {
      PostMessageW(self->msg_hwnd_, WM_APP_END_DRAG, 0, 0);
    }
    return CallNextHookEx(nullptr, code, wparam, lparam);
  }

  if (wparam != WM_MOUSEMOVE || self->waiting_for_unmaximize_) {
    return CallNextHookEx(nullptr, code, wparam, lparam);
  }

  auto* ms = reinterpret_cast<MSLLHOOKSTRUCT*>(lparam);
  if ((ms->flags & LLMHF_INJECTED) != 0 &&
      ms->dwExtraInfo == kSnapMagicTag) {
    return CallNextHookEx(nullptr, code, wparam, lparam);
  }

  POINT actual{};
  if (!GetCursorPos(&actual)) {
    return CallNextHookEx(nullptr, code, wparam, lparam);
  }

  // 가상(비흡착) 커서에 실제 하드웨어 이동 델타를 누적.
  int dx = ms->pt.x - actual.x;
  int dy = ms->pt.y - actual.y;
  self->drag_virtual_cursor_.x += dx;
  self->drag_virtual_cursor_.y += dy;

  int vis_w = self->drag_anchor_vis_.right - self->drag_anchor_vis_.left;
  int vis_h = self->drag_anchor_vis_.bottom - self->drag_anchor_vis_.top;
  int raw_l = self->drag_anchor_vis_.left +
              (self->drag_virtual_cursor_.x - self->drag_anchor_cursor_.x);
  int raw_t = self->drag_anchor_vis_.top +
              (self->drag_virtual_cursor_.y - self->drag_anchor_cursor_.y);
  int raw_r = raw_l + vis_w;
  int raw_b = raw_t + vis_h;

  // Windows 순정 Aero Snap(최대화/절반 분할) 베젤 영역에서는 자석을 양보.
  bool aero_yield = false;
  for (const auto& fm : self->drag_monitors_full_) {
    if (self->drag_virtual_cursor_.x >= fm.left &&
        self->drag_virtual_cursor_.x <= fm.right &&
        self->drag_virtual_cursor_.y >= fm.top &&
        self->drag_virtual_cursor_.y <= fm.bottom) {
      if (self->drag_virtual_cursor_.y <= fm.top + 2 ||
          self->drag_virtual_cursor_.x <= fm.left + 2 ||
          self->drag_virtual_cursor_.x >= fm.right - 2) {
        aero_yield = true;
      }
      break;
    }
  }
  self->last_aero_yield_ = aero_yield;

  bool alt_bypass =
      self->drag_cfg_.alt_bypass && ((GetAsyncKeyState(VK_MENU) & 0x8000) != 0);

  const int thresh = self->drag_cfg_.snap_threshold_px;
  const int gap = self->drag_cfg_.window_gap_px;

  bool snap_x = false;
  bool snap_y = false;
  int best_dx = thresh + 1;
  int best_dy = thresh + 1;
  int best_l = raw_l;
  int best_t = raw_t;
  int gx = 0;
  int gy = 0;
  RECT gvr{};
  RECT ghr{};

  if (!alt_bypass && !aero_yield) {
    auto try_x = [&](int cand_l, int line_x, LONG span_t, LONG span_b) {
      int d = std::abs(raw_l - cand_l);
      if (d <= thresh && d < best_dx) {
        best_dx = d;
        best_l = cand_l;
        gx = line_x;
        snap_x = true;
        gvr = RECT{line_x - 4, span_t, line_x + 4, span_b};
      }
    };
    auto try_y = [&](int cand_t, int line_y, LONG span_l, LONG span_r) {
      int d = std::abs(raw_t - cand_t);
      if (d <= thresh && d < best_dy) {
        best_dy = d;
        best_t = cand_t;
        gy = line_y;
        snap_y = true;
        ghr = RECT{span_l, line_y - 4, span_r, line_y + 4};
      }
    };

    if (self->drag_cfg_.snap_to_monitors) {
      for (const auto& m : self->drag_monitors_work_) {
        if (raw_r <= m.left - thresh || raw_l >= m.right + thresh ||
            raw_b <= m.top - thresh || raw_t >= m.bottom + thresh) {
          continue;
        }
        try_x(m.left, m.left, m.top, m.bottom);
        try_x(m.right - vis_w, m.right, m.top, m.bottom);
        try_y(m.top, m.top, m.left, m.right);
        try_y(m.bottom - vis_h, m.bottom, m.left, m.right);
      }
    }

    if (self->drag_cfg_.snap_to_windows) {
      constexpr int kOrtho = 240;
      for (const auto& nb : self->drag_neighbors_vis_) {
        bool overlap_y = raw_b >= nb.top - kOrtho && raw_t <= nb.bottom + kOrtho;
        bool overlap_x = raw_r >= nb.left - kOrtho && raw_l <= nb.right + kOrtho;
        if (overlap_y) {
          LONG st = std::min<LONG>(raw_t, nb.top);
          LONG sb = std::max<LONG>(raw_b, nb.bottom);
          try_x(nb.right + gap, nb.right, st, sb);
          try_x(nb.left - gap - vis_w, nb.left, st, sb);
          try_x(nb.left, nb.left, st, sb);
          try_x(nb.right - vis_w, nb.right, st, sb);
        }
        if (overlap_x) {
          LONG sl = std::min<LONG>(raw_l, nb.left);
          LONG sr = std::max<LONG>(raw_r, nb.right);
          try_y(nb.bottom + gap, nb.bottom, sl, sr);
          try_y(nb.top - gap - vis_h, nb.top, sl, sr);
          try_y(nb.top, nb.top, sl, sr);
          try_y(nb.bottom - vis_h, nb.bottom, sl, sr);
        }
      }
    }
  }

  bool guide_changed =
      (snap_x != self->guide_v_visible_) ||
      (snap_y != self->guide_h_visible_) ||
      (snap_x && (gx != self->guide_x_ || !EqualRect(&gvr, &self->guide_v_rect_))) ||
      (snap_y && (gy != self->guide_y_ || !EqualRect(&ghr, &self->guide_h_rect_)));

  self->last_snapped_x_ = snap_x;
  self->last_snapped_y_ = snap_y;
  self->last_snap_left_ = best_l;
  self->last_snap_top_ = best_t;
  self->guide_v_visible_ = snap_x;
  self->guide_h_visible_ = snap_y;
  self->guide_x_ = gx;
  self->guide_y_ = gy;
  self->guide_v_rect_ = gvr;
  self->guide_h_rect_ = ghr;

  if (guide_changed && self->msg_hwnd_ && !self->guide_update_pending_) {
    self->guide_update_pending_ = true;
    PostMessageW(self->msg_hwnd_, WM_APP_UPDATE_GUIDES, 0, 0);
  }

  int desired_cx =
      self->drag_anchor_cursor_.x + (best_l - self->drag_anchor_vis_.left);
  int desired_cy =
      self->drag_anchor_cursor_.y + (best_t - self->drag_anchor_vis_.top);

  if (!snap_x && !snap_y && desired_cx == ms->pt.x && desired_cy == ms->pt.y) {
    self->drag_expected_cursor_ = ms->pt;
    return CallNextHookEx(nullptr, code, wparam, lparam);
  }

  if (desired_cx != actual.x || desired_cy != actual.y ||
      desired_cx != self->drag_expected_cursor_.x ||
      desired_cy != self->drag_expected_cursor_.y) {
    self->drag_expected_cursor_ = POINT{desired_cx, desired_cy};
    int vx = GetSystemMetrics(SM_XVIRTUALSCREEN);
    int vy = GetSystemMetrics(SM_YVIRTUALSCREEN);
    int vw = std::max(1, GetSystemMetrics(SM_CXVIRTUALSCREEN));
    int vh = std::max(1, GetSystemMetrics(SM_CYVIRTUALSCREEN));
    INPUT inp{};
    inp.type = INPUT_MOUSE;
    inp.mi.dx = static_cast<LONG>(
        ((static_cast<double>(desired_cx - vx) + 0.5) * 65536.0) / vw);
    inp.mi.dy = static_cast<LONG>(
        ((static_cast<double>(desired_cy - vy) + 0.5) * 65536.0) / vh);
    inp.mi.dwFlags =
        MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK;
    inp.mi.dwExtraInfo = kSnapMagicTag;
    SendInput(1, &inp, sizeof(INPUT));
  }
  return 1;
}

void WindowToolsEngine::PaintGuideWindow(HWND hwnd, bool vertical, int length,
                                         int thickness) {
  int w = vertical ? thickness : length;
  int h = vertical ? length : thickness;
  if (w <= 0 || h <= 0) return;

  RECT wr{};
  GetWindowRect(hwnd, &wr);

  HDC mem_dc = nullptr;
  HBITMAP old_bmp = nullptr;
  void* bits = nullptr;
  HBITMAP dib = CreateTopDownDib(w, h, &mem_dc, &old_bmp, &bits);
  if (!dib) return;

  {
    Gdiplus::Graphics g(mem_dc);
    g.Clear(Gdiplus::Color(0, 0, 0, 0));
    Gdiplus::SolidBrush glow(Gdiplus::Color(90, 34, 211, 238));
    Gdiplus::SolidBrush core(Gdiplus::Color(245, 56, 189, 248));
    if (vertical) {
      g.FillRectangle(&glow, 1, 0, w - 2, h);
      g.FillRectangle(&core, w / 2 - 1, 0, 3, h);
    } else {
      g.FillRectangle(&glow, 0, 1, w, h - 2);
      g.FillRectangle(&core, 0, h / 2 - 1, w, 3);
    }
  }

  UpdateLayeredFromBitmap(hwnd, wr.left, wr.top, w, h, bits, mem_dc, old_bmp,
                          dib);
}

void WindowToolsEngine::UpdateGuideWindows() {
  if (guide_v_hwnd_) {
    if (in_drag_ && guide_v_visible_ && guide_v_rect_.bottom > guide_v_rect_.top) {
      int w = 9;
      int h = guide_v_rect_.bottom - guide_v_rect_.top;
      SetWindowPos(guide_v_hwnd_, HWND_TOPMOST, guide_x_ - 4,
                   guide_v_rect_.top, w, h, SWP_NOACTIVATE);
      PaintGuideWindow(guide_v_hwnd_, true, h, w);
      ShowWindow(guide_v_hwnd_, SW_SHOWNOACTIVATE);
    } else {
      ShowWindow(guide_v_hwnd_, SW_HIDE);
    }
  }
  if (guide_h_hwnd_) {
    if (in_drag_ && guide_h_visible_ && guide_h_rect_.right > guide_h_rect_.left) {
      int w = guide_h_rect_.right - guide_h_rect_.left;
      int h = 9;
      SetWindowPos(guide_h_hwnd_, HWND_TOPMOST, guide_h_rect_.left,
                   guide_y_ - 4, w, h, SWP_NOACTIVATE);
      PaintGuideWindow(guide_h_hwnd_, false, w, h);
      ShowWindow(guide_h_hwnd_, SW_SHOWNOACTIVATE);
    } else {
      ShowWindow(guide_h_hwnd_, SW_HIDE);
    }
  }
}

void WindowToolsEngine::HideGuideWindows() {
  guide_v_visible_ = false;
  guide_h_visible_ = false;
  if (guide_v_hwnd_) ShowWindow(guide_v_hwnd_, SW_HIDE);
  if (guide_h_hwnd_) ShowWindow(guide_h_hwnd_, SW_HIDE);
}

// ---- 윈도우 프로시저 ----

LRESULT CALLBACK WindowToolsEngine::MessageWndProc(HWND hwnd, UINT msg,
                                                   WPARAM wp, LPARAM lp) {
  auto* self = instance_;
  switch (msg) {
    case WM_APP_SYNC_CONFIG:
      if (self) {
        self->RefreshOverlayButton();
        if (self->flyout_visible_) self->PaintFlyoutWindow();
      }
      return 0;
    case WM_APP_UPDATE_GUIDES:
      if (self) {
        self->guide_update_pending_ = false;
        self->UpdateGuideWindows();
      }
      return 0;
    case WM_APP_END_DRAG:
      if (self) {
        self->EndDrag();
        self->RefreshOverlayButton();
      }
      return 0;
    case WM_HOTKEY:
      if (self && wp == kHotkeyId) {
        if (self->flyout_visible_) {
          self->HideFlyout();
        } else {
          self->ShowFlyout(true);
        }
      }
      return 0;
    case WM_TIMER:
      if (self && wp == kTimerDragSafety && self->in_drag_) {
        if ((GetAsyncKeyState(VK_LBUTTON) & 0x8000) == 0 ||
            !IsWindow(self->drag_hwnd_)) {
          self->EndDrag();
          self->RefreshOverlayButton();
        }
      }
      return 0;
    case WM_APP_QUIT:
      PostQuitMessage(0);
      return 0;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

LRESULT CALLBACK WindowToolsEngine::ButtonWndProc(HWND hwnd, UINT msg,
                                                  WPARAM wp, LPARAM lp) {
  auto* self = instance_;
  switch (msg) {
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;
    case WM_MOUSEMOVE:
      if (self && !self->button_hovered_) {
        self->button_hovered_ = true;
        self->PaintButtonWindow();
        TRACKMOUSEEVENT tme{sizeof(tme), TME_LEAVE, hwnd, 0};
        TrackMouseEvent(&tme);
        SetTimer(hwnd, kTimerHoverOpen, 220, nullptr);
      }
      return 0;
    case WM_MOUSELEAVE:
      if (self) {
        self->button_hovered_ = false;
        KillTimer(hwnd, kTimerHoverOpen);
        self->PaintButtonWindow();
      }
      return 0;
    case WM_TIMER:
      if (self && wp == kTimerHoverOpen) {
        KillTimer(hwnd, kTimerHoverOpen);
        if (self->button_hovered_ && !self->flyout_visible_) {
          self->ShowFlyout(false);
        }
      }
      return 0;
    case WM_LBUTTONUP:
      if (self) {
        KillTimer(hwnd, kTimerHoverOpen);
        if (self->flyout_visible_) {
          self->HideFlyout();
        } else {
          self->ShowFlyout(false);
        }
      }
      return 0;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

LRESULT CALLBACK WindowToolsEngine::FlyoutWndProc(HWND hwnd, UINT msg,
                                                  WPARAM wp, LPARAM lp) {
  auto* self = instance_;
  switch (msg) {
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;
    case WM_MOUSEMOVE:
      if (self) {
        self->outside_ticks_ = 0;
        self->HandleFlyoutMouseMove(GET_X_LPARAM(lp), GET_Y_LPARAM(lp));
      }
      return 0;
    case WM_LBUTTONUP:
      if (self) {
        self->HandleFlyoutClick(GET_X_LPARAM(lp), GET_Y_LPARAM(lp));
      }
      return 0;
    case WM_TIMER:
      if (self && wp == kTimerFlyoutWatch && self->flyout_visible_) {
        if ((GetAsyncKeyState(VK_ESCAPE) & 0x8000) != 0) {
          self->HideFlyout();
          return 0;
        }
        HWND fg = GetForegroundWindow();
        if (fg != self->target_hwnd_ && fg != self->flyout_hwnd_ &&
            fg != self->button_hwnd_) {
          self->HideFlyout();
          return 0;
        }
        if (!self->flyout_from_hotkey_) {
          POINT cur{};
          if (GetCursorPos(&cur)) {
            RECT fr{};
            GetWindowRect(hwnd, &fr);
            InflateRect(&fr, 16, 16);
            RECT br = self->button_rect_;
            InflateRect(&br, 16, 16);
            if (!PtInRect(&fr, cur) && !PtInRect(&br, cur)) {
              self->outside_ticks_++;
              if (self->outside_ticks_ >= 4) {
                self->HideFlyout();
              }
            } else {
              self->outside_ticks_ = 0;
            }
          }
        }
      }
      return 0;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

LRESULT CALLBACK WindowToolsEngine::GuideWndProc(HWND hwnd, UINT msg, WPARAM wp,
                                                 LPARAM lp) {
  if (msg == WM_MOUSEACTIVATE) return MA_NOACTIVATE;
  if (msg == WM_NCHITTEST) return HTTRANSPARENT;
  return DefWindowProcW(hwnd, msg, wp, lp);
}
