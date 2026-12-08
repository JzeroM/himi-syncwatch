#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>

#include "crash_handler.h"
#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // 712：崩溃取证——第一件事装 minidump 钩子（此后任何崩溃都留现场）。
  InstallCrashHandler();

  // 713（H4）：单实例守卫——二次启动聚焦已有主窗后安静退出，不拉新进程。
  // 切断「慢启动反复双击 → 双实例 → flutter_secure_storage.dat 抢读-改-写
  // → 文件锁/损坏循环」恶化链（真机 errno 32 + 任务管理器进程组 (2) 实证）。
  {
    HANDLE single_instance_mutex =
        ::CreateMutexW(nullptr, TRUE, L"HIMI_SyncWatch_SingleInstance");
    if (single_instance_mutex != nullptr &&
        ::GetLastError() == ERROR_ALREADY_EXISTS) {
      HWND existing = nullptr;
      ::EnumWindows(
          [](HWND hwnd, LPARAM lparam) -> BOOL {
            wchar_t cls[64];
            wchar_t title[64];
            if (::GetClassNameW(hwnd, cls, 64) > 0 &&
                ::GetWindowTextW(hwnd, title, 64) > 0 &&
                ::lstrcmpW(cls, L"FLUTTER_RUNNER_WIN32_WINDOW") == 0 &&
                ::lstrcmpW(title, L"HIMI") == 0) {
              *reinterpret_cast<HWND *>(lparam) = hwnd;
              return FALSE;
            }
            return TRUE;
          },
          reinterpret_cast<LPARAM>(&existing));
      if (existing != nullptr) {
        if (::IsIconic(existing)) {
          ::ShowWindow(existing, SW_RESTORE);
        }
        ::SetForegroundWindow(existing);
      }
      // mutex 句柄随进程退出自动释放；这里不再拉起任何窗口。
      return EXIT_SUCCESS;
    }
    // 首实例：mutex 保持打开直到进程退出（不显式 CloseHandle，
    // 保证守卫生命周期覆盖整个窗口生命周期）。
    (void)single_instance_mutex;
  }
  // 711：启动耗时取证——把**进程入口墙钟**塞进环境变量，Dart main() 首行
  // 读它算出「双击 → Dart VM 起来」的耗时。此前这段完全无日志（真机
  // 160552 日志首条已是 bootstrap 末段 21.755，前面 1~N 秒黑箱），
  // 「打开软件要等好久」无从定位。
  //
  // 712（真机 183740 实测）：Dart 侧全程只 ~1.4s，「等 15 秒」的 ~13.6s
  // 在**进程创建 → wWinMain**（EXE/DLL 映像加载 + 杀软扫描 + CRT 初始化）。
  // 这段要靠 GetProcessTimes 的**进程创建墙钟**才能测到——补第二个
  // 环境变量，Dart 侧拆三段：进程创建→wWinMain→Dart main→首帧。
  {
    FILETIME ft;
    ::GetSystemTimeAsFileTime(&ft);
    ULARGE_INTEGER uli;
    uli.LowPart = ft.dwLowDateTime;
    uli.HighPart = ft.dwHighDateTime;
    // FILETIME 是 1601 起的 100ns；转 Unix 毫秒与 Dart DateTime.now() 同源。
    const long long unixMs =
        static_cast<long long>(uli.QuadPart / 10000ULL) - 11644473600000LL;
    ::SetEnvironmentVariableW(L"HIMI_BOOT_WALL_MS",
                              std::to_wstring(unixMs).c_str());
    // 712：进程创建墙钟（GetProcessTimes 的 creation 即进程对象创建时刻，
    // 早于任何用户代码/DLL 用户初始化——「双击 → 本函数」的总耗时基线）。
    FILETIME creation, exitT, kernel, user;
    if (::GetProcessTimes(::GetCurrentProcess(), &creation, &exitT, &kernel,
                          &user)) {
      ULARGE_INTEGER culi;
      culi.LowPart = creation.dwLowDateTime;
      culi.HighPart = creation.dwHighDateTime;
      const long long procUnixMs =
          static_cast<long long>(culi.QuadPart / 10000ULL) - 11644473600000LL;
      ::SetEnvironmentVariableW(L"HIMI_BOOT_PROC_CREATE_MS",
                                std::to_wstring(procUnixMs).c_str());
    }
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"HIMI", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
