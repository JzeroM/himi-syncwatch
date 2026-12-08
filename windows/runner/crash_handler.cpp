#include "crash_handler.h"

#include <windows.h>

#include <dbghelp.h>

#include <string>

// 711/712：崩溃 minidump 取证（见 crash_handler.h 注释）。
//
// 用 SetUnhandledExceptionFilter（进程顶层最后一道）+ MiniDumpWriteDump
// 写 MiniDumpNormal（含栈+模块表，KB 级）；dump 落 %TEMP%\himi_crash_*.dmp
// 与 himi_runtime.log 同目录，分享日志时顺手带上。
//
// 【写 dump 的铁律】异常期间只能用 async-signal-safe 级别的调用：
// 不分配内存、不加锁、不调 Dart/Flutter——全程只用 Win32 原语。

namespace {

LONG WINAPI UnhandledExceptionDump(EXCEPTION_POINTERS* info) {
  // 冷路径，允许宽字符路径拼接；任何失败都直接放行默认处理。
  wchar_t tempPath[MAX_PATH];
  const DWORD len = ::GetTempPathW(MAX_PATH, tempPath);
  if (len == 0 || len >= MAX_PATH) {
    return EXCEPTION_CONTINUE_SEARCH;
  }
  std::wstring path(tempPath, len);
  path += L"himi_crash_";
  path += std::to_wstring(::GetTickCount64());
  path += L".dmp";

  HANDLE file = ::CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr,
                              CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    return EXCEPTION_CONTINUE_SEARCH;
  }

  MINIDUMP_EXCEPTION_INFORMATION mei{};
  mei.ThreadId = ::GetCurrentThreadId();
  mei.ExceptionPointers = info;
  mei.ClientPointers = FALSE;

  // MiniDumpNormal：栈/模块/线程（KB 级，不含堆——体积与速度优先）。
  ::MiniDumpWriteDump(::GetCurrentProcess(), ::GetCurrentProcessId(), file,
                      MiniDumpNormal, &mei, nullptr, nullptr);
  ::CloseHandle(file);
  // 继续默认链（WER 弹窗/退出）——不掩盖现场。
  return EXCEPTION_CONTINUE_SEARCH;
}

}  // namespace

void InstallCrashHandler() {
  ::SetUnhandledExceptionFilter(UnhandledExceptionDump);
}
