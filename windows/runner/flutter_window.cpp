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
