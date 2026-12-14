#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>
#include <windowsx.h>

#include "resource.h"

/// 796：自绘无边框的边缘命中测试（**前置声明**——定义在文件后段，
/// `WM_NCHITTEST` 分支先用）。
LRESULT FramelessHitTest(HWND hwnd, LPARAM lparam);

namespace {

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

// 766：Win11 22H2+ 标题栏配色属性（旧 SDK 无定义时兜底）。
#ifndef DWMWA_BORDER_COLOR
#define DWMWA_BORDER_COLOR 34
#endif
#ifndef DWMWA_CAPTION_COLOR
#define DWMWA_CAPTION_COLOR 35
#endif
#ifndef DWMWA_TEXT_COLOR
#define DWMWA_TEXT_COLOR 36
#endif

// 766：HIMI 标题栏配色（COLORREF = 0x00BBGGRR）——近黑底 #121216 /
// 白字 / 深灰边框 #2A2A32，与 app「近黑渐变」玻璃面板同族，系统栏与
// 玻璃 UI 融为一体（用户反馈「现状太违和」）。
constexpr DWORD kHimiCaptionColor = 0x00161212;
constexpr DWORD kHimiCaptionTextColor = 0x00FFFFFF;
constexpr DWORD kHimiCaptionBorderColor = 0x00322A2A;

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

void EnableTransparentWindowBackground(HWND hwnd) {
  if (hwnd == nullptr) return;
  // Flutter EGL is configured with an 8-bit alpha channel. Extending the
  // DWM frame into the client area lets the rasterizer's transparent pixels
  // reveal the native video HWND placed underneath.
  MARGINS margins = {-1};
  DwmExtendFrameIntoClientArea(hwnd, &margins);
}

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  const POINT target_point = {static_cast<LONG>(origin.x),
                              static_cast<LONG>(origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  HWND window = CreateWindow(
      window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
      Scale(origin.x, scale_factor), Scale(origin.y, scale_factor),
      Scale(size.width, scale_factor), Scale(size.height, scale_factor),
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTheme(window);

  return OnCreate();
}

bool Win32Window::Show() {
  return ShowWindow(window_handle_, SW_SHOWNORMAL);
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_DESTROY:
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_SIZE: {
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case WM_NCCALCSIZE:
      // 796：**自绘无边框**（仅非房间，frameless_=true 才介入）——客户区
      // 吃掉整个窗口（含标题栏）。房间模式 frameless_=false → 走系统标准
      // 几何（**房间标题栏零改动**，用户红线）。
      // wParam=TRUE：rgrc[0] 入参即新窗口矩形，不改直接返回 = 整窗客户区；
      // 最大化按工作区钳制（防盖任务栏）。wParam=FALSE 走默认（系统会按
      // 样式位算标准非客户区——房间安全）。
      if (!frameless_) {
        return DefWindowProc(window_handle_, message, wparam, lparam);
      }
      if (wparam == TRUE) {
        auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
        if (IsZoomed(hwnd)) {
          HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
          MONITORINFO mi{sizeof(mi)};
          if (GetMonitorInfo(monitor, &mi)) {
            params->rgrc[0] = mi.rcWork;
          }
        }
      }
      return 0;

    case WM_NCHITTEST:
      // 796：自绘无边框的边缘缩放带（仅非房间）。房间走系统非客户区缩放
      // （frameless_=false → DefWindowProc 标准处理）。
      if (!frameless_) {
        return DefWindowProc(window_handle_, message, wparam, lparam);
      }
      return FramelessHitTest(hwnd, lparam);

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

/// 796：FlutterView 子窗**边缘穿透**——缩放带内返回 HTTRANSPARENT，让
/// 命中链下行到父窗的 [FramelessHitTest]（给出 HTLEFT/HTTOP… → 原生缩放）。
///
/// 【为什么需要】无边框后客户区=整窗，FlutterView 子窗铺满窗口——鼠标命中
/// 全被子窗以 HTCLIENT 拿走，父窗 WM_NCHITTEST 永不触发，边缘缩放失效。
/// 其余区域照常 HTCLIENT（Flutter 输入零影响）。
/// **只在自绘无边框态启用**（`frameless_` 门控）；房间态走系统非客户区缩放。
WNDPROC g_orig_child_proc = nullptr;

bool InResizeEdgeBand(HWND parent, LPARAM lparam) {
  if (parent == nullptr) return false;
  if (IsZoomed(parent)) return false;
  POINT pt = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
  RECT rc;
  if (!GetWindowRect(parent, &rc)) return false;
  HMONITOR monitor = MonitorFromWindow(parent, MONITOR_DEFAULTTONEAREST);
  const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  const int frame = MulDiv(7, static_cast<int>(dpi), 96);
  return pt.x < rc.left + frame || pt.x >= rc.right - frame ||
         pt.y < rc.top + frame || pt.y >= rc.bottom - frame;
}

LRESULT CALLBACK ChildEdgeResizeWndProc(HWND hwnd, UINT message,
                                        WPARAM wparam, LPARAM lparam) {
  if (message == WM_NCHITTEST && g_orig_child_proc != nullptr &&
      InResizeEdgeBand(GetParent(hwnd), lparam)) {
    return HTTRANSPARENT;
  }
  return ::CallWindowProc(g_orig_child_proc, hwnd, message, wparam, lparam);
}

/// 796：自绘无边框的边缘命中测试——八向缩放带（约 7px，DPI 换算）。
///
/// 【只在非房间生效】调用前已由 `frameless_` 门控；房间模式走系统标准
/// 非客户区（**房间标题栏零改动**）。标题带区域返回 HTCLIENT（按钮/手势
/// 在 Flutter 侧，拖拽经通道 `startDrag` 进原生移动循环），**绝不**返回
/// HTCAPTION（会吞掉 Flutter 按钮点击）。
LRESULT FramelessHitTest(HWND hwnd, LPARAM lparam) {
  if (IsZoomed(hwnd)) {
    return HTCLIENT;
  }
  POINT pt = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
  RECT rc;
  if (!GetWindowRect(hwnd, &rc)) {
    return HTCLIENT;
  }
  // DPI 换算（694 教训：Win32 物理像素 = 逻辑 × dpr）。
  HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  const int frame = MulDiv(7, static_cast<int>(dpi), 96);
  const bool left = pt.x < rc.left + frame;
  const bool right = pt.x >= rc.right - frame;
  const bool top = pt.y < rc.top + frame;
  const bool bottom = pt.y >= rc.bottom - frame;
  if (top && left) return HTTOPLEFT;
  if (top && right) return HTTOPRIGHT;
  if (bottom && left) return HTBOTTOMLEFT;
  if (bottom && right) return HTBOTTOMRIGHT;
  if (top) return HTTOP;
  if (bottom) return HTBOTTOM;
  if (left) return HTLEFT;
  if (right) return HTRIGHT;
  return HTCLIENT;
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  EnableTransparentWindowBackground(window_handle_);
  EnableTransparentWindowBackground(content);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  // 796：子窗边缘穿透挂接（缩放带交还父窗 → 自绘无边框态下八向缩放）。
  // 只在 frameless_ 态有意义（房间态由系统非客户区缩放，穿透无副作用）。
  if (g_orig_child_proc == nullptr) {
    g_orig_child_proc = reinterpret_cast<WNDPROC>(::SetWindowLongPtr(
        content, GWLP_WNDPROC,
        reinterpret_cast<LONG_PTR>(ChildEdgeResizeWndProc)));
  }

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  // 766：标题栏 HIMI 化——**恒深色**（698 N48 只留暗版），不再跟随系统
  // 浅色；Win11（22H2+）另设标题栏/文字/边框配色与玻璃 UI 融合。Win10
  // 只认 DWMWA_USE_IMMERSIVE_DARK_MODE（按钮同步深色样式）；再旧的系统
  // DwmSetWindowAttribute 返回 E_INVALIDARG，静默忽略（观感仅降级）。
  BOOL enable_dark_mode = TRUE;
  DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                        &enable_dark_mode, sizeof(enable_dark_mode));
  DWORD caption = kHimiCaptionColor;
  DWORD text = kHimiCaptionTextColor;
  DWORD border = kHimiCaptionBorderColor;
  DwmSetWindowAttribute(window, DWMWA_CAPTION_COLOR, &caption, sizeof(caption));
  DwmSetWindowAttribute(window, DWMWA_TEXT_COLOR, &text, sizeof(text));
  DwmSetWindowAttribute(window, DWMWA_BORDER_COLOR, &border, sizeof(border));
}
