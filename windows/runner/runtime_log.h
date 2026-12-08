#ifndef RUNNER_RUNTIME_LOG_H_
#define RUNNER_RUNTIME_LOG_H_

#include <windows.h>

#include <string>

// 713：native 侧追加写 %TEMP%\himi_runtime.log（与 Dart LogService 同一文件）。
//
// 用途：在 Dart 跑不起来/跑晚了的时段（引擎首帧渲染前、崩溃现场）留痕。
// 铁律：只用 Win32 原语、同步写、失败静默——崩溃处理器里也敢用。
inline void AppendRuntimeLog(const wchar_t* line) {
  wchar_t tempPath[MAX_PATH];
  const DWORD len = ::GetTempPathW(MAX_PATH, tempPath);
  if (len == 0 || len >= MAX_PATH) {
    return;
  }
  std::wstring path(tempPath, len);
  path += L"himi_runtime.log";

  HANDLE file = ::CreateFileW(path.c_str(), FILE_APPEND_DATA,
                              FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
                              OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    return;
  }

  // 时间戳 [HH:MM:SS.mmm] + UTF-8 文本 + 换行。
  SYSTEMTIME st;
  ::GetLocalTime(&st);
  char prefix[64];
  const int prefixLen = ::wsprintfA(prefix, "[%02u:%02u:%02u.%03u][native] ",
                                    st.wHour, st.wMinute, st.wSecond,
                                    st.wMilliseconds);

  std::wstring wtext(line);
  // 宽字符 → UTF-8（日志路径/异常码均为 ASCII，MultiByte 一次转换足够）。
  // 显式长度转换（不含终止符），缓冲区精确按返回值分配。
  const int utf8Len = ::WideCharToMultiByte(
      CP_UTF8, 0, wtext.c_str(), static_cast<int>(wtext.size()), nullptr, 0,
      nullptr, nullptr);
  std::string utf8(utf8Len > 0 ? utf8Len : 0, '\0');
  if (utf8Len > 0) {
    ::WideCharToMultiByte(CP_UTF8, 0, wtext.c_str(),
                          static_cast<int>(wtext.size()), utf8.data(),
                          utf8Len, nullptr, nullptr);
  }

  DWORD written = 0;
  ::WriteFile(file, prefix, static_cast<DWORD>(prefixLen), &written, nullptr);
  ::WriteFile(file, utf8.data(), static_cast<DWORD>(utf8.size()), &written,
              nullptr);
  ::WriteFile(file, "\r\n", 2, &written, nullptr);
  ::CloseHandle(file);
}

#endif  // RUNNER_RUNTIME_LOG_H_
