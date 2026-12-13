#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>
#include <windowsx.h>

#include "resource.h"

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

// 767：无边框自绘标题条——Win11 窗口圆角（原生标题栏裁掉后圆角要自己要；
// Win10 不认此属性，E_INVALIDARG 静默忽略 = 直角，视觉仅降级）。
#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif
#ifndef DWMWCP_ROUND
#define DWMWCP_ROUND 2
#endif

// 777：关 DWM 非客户区绘制（悬停窗口按钮时标题带白条的真因兜底）。
#ifndef DWMWA_NCRENDERING_POLICY
#define DWMWA_NCRENDERING_POLICY 2
#endif
#ifndef DWMNCRP_DISABLED
#define DWMNCRP_DISABLED 1
#endif
#ifndef DWMWA_COLOR_NONE
#define DWMWA_COLOR_NONE 0xFFFFFFFE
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

/// 778：**按需启用透明合成**——只有存在「下层原生视频 HWND」时才需要
/// DWM 帧扩展（单人 Qt 播放）。其余场景关闭（`MARGINS{0}`）：
/// 真机回归「悬停窗口按钮仍出现白条」——`{-1}` 下 FlutterView 子窗的局部
/// 重绘会先清成全透明，DWM 合成时露出系统底色一帧（白/浅灰条）。
/// 777 停的是「DWM 自己画框」，没解决这条。
void SetTransparentCompositing(HWND hwnd, bool enabled) {
  if (hwnd == nullptr) return;
  MARGINS margins = enabled ? MARGINS{-1} : MARGINS{0, 0, 0, 0};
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

// 775：FlutterView 子窗**边缘穿透**——缩放带（约 7px，DPI 换算）内返回
// HTTRANSPARENT，让命中链下行到父窗的 [FramelessHitTest]（给出
// HTLEFT/HTTOP… → 原生缩放循环作用于父窗）。
//
// 【为什么需要】767 无边框（客户区=整窗）后 FlutterView 子窗铺满整个
// 窗口——鼠标命中全被子窗拿走（HTCLIENT），父窗 WM_NCHITTEST 永不触发，
// 边缘缩放整个失效（window_manager issue #483 同类坑；它的解法是右/
// 下/左各留 8px 非客户边——玻璃要通到窗口边缘，不能学）。
// 其余区域照常 HTCLIENT（Flutter 输入零影响）；最大化/全屏（无
// WS_THICKFRAME）不做穿透（该态本就无缩放）。
WNDPROC g_orig_child_proc = nullptr;

bool InResizeEdgeBand(HWND parent, LPARAM lparam) {
  if (parent == nullptr) return false;
  if (IsZoomed(parent)) return false;
  if ((::GetWindowLongPtr(parent, GWL_STYLE) & WS_THICKFRAME) == 0) {
    return false;
  }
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

// 767：无边框窗口的命中测试——只认边缘缩放带（约 7px，按 DPI 换算；
// 694 教训：Win32 物理像素与逻辑像素交界必须乘 dpr）。标题条区域返回
// HTCLIENT 交给 Flutter（按钮/手势在 Flutter 侧，拖拽经 channel 发
// startDrag 进原生移动循环），**绝不**在此返回 HTCAPTION——会吞掉
// Flutter 按钮点击。最大化时禁用边缘缩放。
LRESULT FramelessHitTest(HWND hwnd, LPARAM lparam) {
  if (IsZoomed(hwnd)) {
    return HTCLIENT;
  }
  // window_manager 全屏（setFullScreen）会摘掉 WS_THICKFRAME——无边框
  // 缩放带在该态必须让位（全屏窗口不该出现缩放光标/缩放行为）。
  if ((::GetWindowLongPtr(hwnd, GWL_STYLE) & WS_THICKFRAME) == 0) {
    return HTCLIENT;
  }
  POINT pt = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
  RECT rc;
  if (!GetWindowRect(hwnd, &rc)) {
    return HTCLIENT;
  }
  // DPI 换算用 FlutterDesktopGetDpiForMonitor（GetDpiForWindow 声明受
  // WINVER 门控，runner 未设 _WIN32_WINNT，宁用同文件已验证可用的 API）。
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

  // 777：窗口显示后 DWM 会重置部分属性——OnCreate 末尾再补一次
  // 非客户区停用（与 Create 时的 UpdateTheme 双点，防被重置回默认）。
  UpdateTheme(GetHandle());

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
    case WM_NCCALCSIZE:
      // 767/776：无边框自绘标题条——客户区吃掉整个窗口（含原标题栏），
      // Flutter 内容画到窗口顶边。保留 WS_THICKFRAME|WS_CAPTION 样式位
      // （DWM 阴影/贴边/Aero 依赖），只是不再按标准框计算客户区。
      //
      // 【776 真机回归：原生标题栏复活】wParam 可能是 TRUE(1) 也可能是
      // FALSE(0)（超时/延迟初始化/部分 SetWindowPos 场景发 0）。767 只在
      // TRUE 时保持整窗、wParam=0 落到 `return 0` 但仍**没改 rgrc[0]**——
      // 本该也成品整窗；真正让标题栏复活的是：走动路径上若客户区被重算出
      // 缩进，DWM 的 DwmExtendFrameIntoClientArea{-1} 会把标准标题（含
      // "HIMI" 文字与边框）画进窗口边缘（stealth 截图取证：y0..43 平灰
      // 183 + 左 46px 深条）。两端统一处理：两种 wParam 都强制整窗。
      if (wparam == TRUE) {
        // 无边框最大化经典坑：窗口矩形带隐藏边框溢出显示器，会盖住
        // 任务栏——按显示器工作区钳制。
        auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
        // 客户区 = 整窗：rgrc[0] 入参即**新**窗口矩形，不改直接返回即
        // 客户区铺满（注意 rgrc[1] 是动**前**旧矩形，别拿它赋值——拖拽
        // 缩放时新旧不同，客户区会钉在旧几何上跳动）。
        if (IsZoomed(hwnd)) {
          HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
          MONITORINFO mi{sizeof(mi)};
          if (GetMonitorInfo(monitor, &mi)) {
            params->rgrc[0] = mi.rcWork;
            return 0;
          }
        }
      } else {
        // wParam == FALSE：入参直接是 RECT*（客户区矩形，坐标=客户区）。
        // 同样不缩进 = 整窗客户区（防标题栏在非下发场景复活）。
        auto* rect = reinterpret_cast<RECT*>(lparam);
        if (rect != nullptr) {
          RECT wr;
          if (GetWindowRect(hwnd, &wr)) {
            LONG width = wr.right - wr.left;
            LONG height = wr.bottom - wr.top;
            rect->left = 0;
            rect->top = 0;
            rect->right = width;
            rect->bottom = height;
          }
        }
      }
      return 0;

    case WM_NCHITTEST:
      // 767：边缘缩放带八向命中；其余 HTCLIENT（Flutter 收点击/手势）。
      return FramelessHitTest(hwnd, lparam);

    case WM_GETMINMAXINFO: {
      // 767：最大化几何 = 工作区（与 NCCALCSIZE 钳制双保险，窗口矩形
      // 也精确等于工作区，不留盖任务栏的悬空边）。
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      HMONITOR monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
      MONITORINFO mi{sizeof(mi)};
      if (GetMonitorInfo(monitor, &mi)) {
        info->ptMaxPosition.x = mi.rcWork.left - mi.rcMonitor.left;
        info->ptMaxPosition.y = mi.rcWork.top - mi.rcMonitor.top;
        info->ptMaxSize.x = mi.rcWork.right - mi.rcWork.left;
        info->ptMaxSize.y = mi.rcWork.bottom - mi.rcWork.top;
      }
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

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  // 778：主窗透明合成**默认关闭**（白条根因）——只有需要「透出下层原生
  // 视频 HWND」时才由调用方开启（`SetTransparentCompositing(true)`）。
  // 子窗仍需 EGL alpha（FlutterView 自身渲染管线），保持原设置。
  EnableTransparentWindowBackground(content);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  // 775：子窗边缘穿透挂接（缩放带交还父窗命中测试 → 原生八向缩放）。
  // 只挂一次（每进程一窗）。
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
  // 767：无边框后窗口圆角要自己要（Win11）；Win10 不认，静默直角。
  DWORD corner = DWMWCP_ROUND;
  DwmSetWindowAttribute(window, DWMWA_WINDOW_CORNER_PREFERENCE, &corner,
                        sizeof(corner));

  // 777：**关掉 DWM 非客户区绘制**——真机回归「悬停窗口按钮时标题带出现
  // 白条」：`DwmExtendFrameIntoClientArea{-1}` 让 DWM 在窗口边缘按主题色
  // 绘制系统框，`WM_NCACTIVATE` 时该带重绘为平白（Flutter 控件层 alpha
  // 被 DWM 补白）。776 的 SWP_FRAMECHANGED 只修几何缓存，不解决「DWM
  // 主动绘制」。这里显式停用非客户区渲染（保留透明合成能力）。
  // 注：不改 DWMWA_BORDER_COLOR（766 拍板深灰边框，守卫钉死）。
  DWORD nc_policy = DWMNCRP_DISABLED;
  DwmSetWindowAttribute(window, DWMWA_NCRENDERING_POLICY, &nc_policy,
                        sizeof(nc_policy));
}
