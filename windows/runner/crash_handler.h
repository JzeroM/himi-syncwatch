#ifndef RUNNER_CRASH_HANDLER_H_
#define RUNNER_CRASH_HANDLER_H_

// 711/712：崩溃取证——未捕获异常时写 minidump 到 %TEMP%\himi_crash_*.dmp。
//
// 【为什么】真机 1000 事件（flutter_windows.dll 0xc0000005 固定偏移）
// 只有事件查看器的偏移量，无法定位。minidump 可直接在 WinDbg/VS 里看
// 调用栈，把「猜」变成「查」。
//
// 【范围】只处理**未捕获的结构化异常**（崩溃级），不吞业务错误；
// 写完 dump 继续默认流程（弹 WER/退出），不掩盖现场。
void InstallCrashHandler();

#endif  // RUNNER_CRASH_HANDLER_H_
