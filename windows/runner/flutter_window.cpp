#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "runtime_log.h"

namespace {
// 713（R1）：窗口 Show 看门狗定时器（3s 兜底强制 Show）。
constexpr UINT_PTR kShowWatchdogTimerId = 0x713;
}  // namespace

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

  // 776：**一次性硬化**无边框几何——微软 Custom Window Frame 文档：
  // 「WM_NCCALCSIZE 的效果直到客户区需要重算才可见；否则窗口初始视图
  // 仍是**标准框 + 扩展边**」。创建时 WM_NCCALCSIZE 可能带 wParam=0
  // （超时/延迟初始化）而没生效 → 真机「悬停窗口按钮时标题带变灰」
  //（DwmExtendFrameIntoClientArea{-1} 把标准标题 "HIMI" 画进窗口边缘）。
  // 这里强制一次 FRAMECHANGED 触发 wParam=TRUE 的标准重算。
  {
    RECT wr;
    ::GetWindowRect(GetHandle(), &wr);
    ::SetWindowPos(GetHandle(), nullptr, wr.left, wr.top, wr.right - wr.left,
                   wr.bottom - wr.top,
                   SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
  }

  // 767：窗口控制通道——自绘标题条的按钮/手势在 Flutter 侧，动作全部
  // 回到原生执行（startDrag 进原生移动循环 = 拖拽/双击最大化/拖顶贴边
  // 全套系统行为免费）。状态反向推送 onWindowStateChanged（最大化⇄还原
  // 图标同步）。
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "himi/window_controls",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        HWND hwnd = GetHandle();
        if (method == "startDrag") {
          // 伪造标题栏拖拽——DefWindowProc 进入原生移动循环。
          ::ReleaseCapture();
          ::SendMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          result->Success();
        } else if (method == "toggleMaximize") {
          ::ShowWindow(hwnd, ::IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
          result->Success();
        } else if (method == "minimize") {
          ::ShowWindow(hwnd, SW_MINIMIZE);
          result->Success();
        } else if (method == "close") {
          ::PostMessage(hwnd, WM_CLOSE, 0, 0);
          result->Success();
        } else if (method == "setFrameless") {
          // 779：房间模式回退——关掉自绘无边框，恢复**系统标题栏**
          // （DefWindowProc 标准几何 + 系统缩放）。退房再开回无边框。
          if (auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
            auto it = args->find(flutter::EncodableValue("frameless"));
            if (it != args->end()) {
              if (auto* v = std::get_if<bool>(&it->second)) {
                frameless_ = *v;
              }
            }
          }
          {
            RECT wr;
            ::GetWindowRect(hwnd, &wr);
            ::SetWindowPos(hwnd, nullptr, wr.left, wr.top, wr.right - wr.left,
                           wr.bottom - wr.top,
                           SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
          }
          result->Success();
        } else if (method == "systemMenu") {
          POINT pt;
          ::GetCursorPos(&pt);
          HMENU menu = ::GetSystemMenu(hwnd, FALSE);
          if (menu != nullptr) {
            UINT cmd = static_cast<UINT>(::TrackPopupMenu(
                menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, pt.x, pt.y, 0, hwnd,
                nullptr));
            if (cmd != 0) {
              ::SendMessage(hwnd, WM_SYSCOMMAND, cmd, 0);
            }
          }
          result->Success();
        } else {
          result->NotImplemented();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    // 713（P0）：首帧**光栅化完成**时刻——与 Dart「首帧提交」打点对表，
    // 两者差值即启动黑箱（真机实测差 ~13s：玻璃着色器编译落在首帧）。
    AppendRuntimeLog(L"首帧渲染完成（SetNextFrameCallback）→ 窗口已显示");
    ::KillTimer(GetHandle(), kShowWatchdogTimerId);
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  // 713（R1）：Show 与首帧渲染**解耦**——OnCreate 结束（≈Dart main 时刻，
  // 进程内 ~1.3s）即显示窗口。此后首帧着色器编译再慢也挡不住窗口出现；
  // Dart 侧 BootSkeletonGate 保证首帧是轻骨架（零玻璃），窗口出现后
  // ~100ms 即有内容。SetNextFrameCallback 的 Show 保留为幂等重申。
  AppendRuntimeLog(L"窗口 Show（R1 解耦：不等首帧渲染）");
  this->Show();
  // 看门狗：病态情形（首帧渲染挂死）3s 后兜底再 Show 一次。
  ::SetTimer(GetHandle(), kShowWatchdogTimerId, 3000, nullptr);

  return true;
}

void FlutterWindow::OnDestroy() {
  // 713（H1 硬化）：**故意泄漏** FlutterViewController，不走引擎析构。
  // 真机 1000 事件 ×3（flutter_windows.dll 0xc0000005 固定偏移 0x1551f）
  // 全部发生在关闭时的引擎拆除序列/在途通道应答撞已释放引擎。进程随后
  // 立即退出（PostQuitMessage → wWinMain 返回），OS 全量回收，泄漏不可
  // 观测；跳过析构 = 跳过崩溃路径。若日后 minidump 证明真因另有其人，
  // 再恢复 reset()（git 历史一行之差）。
  if (flutter_controller_) {
    (void)flutter_controller_.release();
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::NotifyWindowState() {
  if (!channel_) {
    return;
  }
  flutter::EncodableMap args;
  args[flutter::EncodableValue("maximized")] =
      flutter::EncodableValue(::IsZoomed(GetHandle()) != 0);
  // 774：最小化态一并回传（双窗联动：Flutter 最小化 → Qt 跟随）。
  args[flutter::EncodableValue("minimized")] =
      flutter::EncodableValue(::IsIconic(GetHandle()) != 0);
  channel_->InvokeMethod("onWindowStateChanged",
                         std::make_unique<flutter::EncodableValue>(args));
}

void FlutterWindow::NotifyFocusState(bool focused) {
  if (!channel_) {
    return;
  }
  flutter::EncodableMap args;
  args[flutter::EncodableValue("focused")] =
      flutter::EncodableValue(focused);
  channel_->InvokeMethod("onFocusChanged",
                         std::make_unique<flutter::EncodableValue>(args));
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  switch (message) {
    case WM_GETMINMAXINFO:
      // 767：无边框最大化几何 = 显示器工作区（防盖任务栏）——先灌
      // ptMaxPosition/ptMaxSize，**再放行插件链**：window_manager 无条件
      // 消费此消息叠加 ptMinTrackSize/ptMaxTrackSize（main.dart 的
      // setMinimumSize 依赖它），两方写不同字段、都生效。
      Win32Window::MessageHandler(hwnd, message, wparam, lparam);
      break;
    case WM_SIZE:
      // 767：最大化/还原状态推给 Flutter（自绘按钮图标 ⇄）。
      // 不 return——继续走引擎、插件与基类的子视图 MoveWindow。
      NotifyWindowState();
      break;
    case WM_ACTIVATE:
      // 768（C6）：激活态推给 Flutter（失焦时玻璃/按钮整体减淡）。
      // 不 return——DefWindowProc 仍要处理激活链。
      NotifyFocusState(LOWORD(wparam) != WA_INACTIVE);
      break;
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
    case WM_NCCALCSIZE:
    case WM_NCHITTEST:
      // 779：房间模式关掉自绘无边框（frameless_=false）→ 完全不介入，
      // 走 DefWindowProc 的标准标题栏几何 + 系统八向缩放。
      if (!frameless_) {
        break;
      }
      // 767：无边框自绘标题条——**插件链之后**兜底：window_manager 的
      // 全屏/不可缩放分支先认领（它认领时上面已 return），其余场景由
      // 基类实现整窗客户区 + 边缘缩放带。不在此 return 会落到
      // DefWindowProc 的标准标题栏几何（标题栏复活）。
      return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
    case WM_NCACTIVATE:
      // 767：无边框后非客户区为零，DefWindowProc 的激活态标题栏绘制
      // 会闪原生标题条——回 1 = 「已自行处理」（window_manager
      // frameless 分支同款）。
      // 776：标题栏复活问题的根治在 OnCreate 的一次性 SWP_FRAMECHANGED
      // （微软文档「WM_NCCALCSIZE 效果直到重算才生效」正解）；此处保持
      // 纯短路，不做逐次激活重算（避免激活链抖动）。
      return 1;
    case WM_TIMER:
      if (wparam == kShowWatchdogTimerId) {
        ::KillTimer(hwnd, kShowWatchdogTimerId);
        if (!::IsWindowVisible(hwnd)) {
          AppendRuntimeLog(L"看门狗触发：首帧 3s 未 Show → 兜底 Show");
          this->Show();
        }
        return 0;
      }
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
