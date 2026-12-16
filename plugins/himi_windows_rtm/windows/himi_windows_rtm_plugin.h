#ifndef FLUTTER_PLUGIN_HIMI_WINDOWS_RTM_PLUGIN_H_
#define FLUTTER_PLUGIN_HIMI_WINDOWS_RTM_PLUGIN_H_

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>

#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "rtm_client.h"

namespace himi_windows_rtm {

class HimiWindowsRtmPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);

  HimiWindowsRtmPlugin(flutter::PluginRegistrarWindows* registrar);
  ~HimiWindowsRtmPlugin() override;

  HimiWindowsRtmPlugin(const HimiWindowsRtmPlugin&) = delete;
  HimiWindowsRtmPlugin& operator=(const HimiWindowsRtmPlugin&) = delete;

 private:
  static constexpr UINT kRtmEventMessage = WM_APP + 41;
  // 803：工作线程 → 平台线程 的任务回投（把 result->Success 等平台线程
  // 上完成的动作送回消息泵线程，窗口消息处理全程不被 SDK 初始化堵住）。
  static constexpr UINT kRtmTaskMessage = WM_APP + 42;
  static constexpr wchar_t kWindowClassName[] = L"HimiWindowsRtmEventWindow";

  static LRESULT CALLBACK WindowProc(HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam);

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  bool CreateEventWindow();
  void DestroyEventWindow();
  // 803：把任务投回平台线程执行（PostMessage 唤醒消息泵）。
  void PostTask(std::function<void()> task);
  void DrainTasks();
  // SDK 工作线程 → PostMessage → 平台线程 WindowProc → event sink
  void PostRtmEvent(RtmEvent event);
  void SendEvent(const flutter::EncodableMap& event);

  flutter::MethodChannel<flutter::EncodableValue> method_channel_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> event_sink_;
  std::mutex sink_mutex_;
  std::unique_ptr<RtmClient> rtm_;
  HWND event_hwnd_ = nullptr;
  std::mutex task_mutex_;
  std::vector<std::function<void()>> tasks_;
  // 803：SDK 工作线程（析构时 join——防 detached 线程持悬空 this/rtm_）。
  std::mutex worker_mutex_;
  std::vector<std::thread> workers_;
};

}  // namespace himi_windows_rtm

#endif  // FLUTTER_PLUGIN_HIMI_WINDOWS_RTM_PLUGIN_H_
