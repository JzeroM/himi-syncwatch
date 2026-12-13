#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // 779：是否自绘无边框（false = 系统标题栏，房间模式下用）。
  bool frameless_ = true;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // 767：无边框自绘标题条的窗口控制通道（拖拽/最小化/最大化/关闭/系统
  // 菜单），见 FlutterWindow::OnCreate 注册。
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  // 767：窗口最大化/还原状态推给 Flutter（标题条按钮图标 ⇄）。
  void NotifyWindowState();

  // 768（C6）：焦点激活态推给 Flutter（失焦时玻璃整体减淡）。
  void NotifyFocusState(bool focused);
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
