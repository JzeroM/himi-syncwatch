import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 712：关闭崩溃取证 + 模板占位修复守卫。
///
/// ## 背景（真机 1000 事件 ×2，固定偏移 0x1551f）
///
/// 关闭 HIMI 时 `flutter_windows.dll` 0xc0000005——关闭链上异步通道调用
/// （getBounds/secure storage 写）与引擎拆除赛跑，应答打到已释放引擎。
/// 根治在 Dart 侧（`_WindowBoundsListener` 同步化，见
/// desktop_detail_708_test 的「711 关闭链零异步」守卫）；本文件守卫
/// **native 取证**（minidump）与 **Runner.rc 占位替换**。
void main() {
  String read(String p) => File(p).readAsStringSync();

  /// 去行注释（守卫只看代码——注释里提到占位符/await 是文档，不是回归）。
  String codeOnly(String s) => s
      .split('\n')
      .where((l) => !l.trimLeft().startsWith('//'))
      .join('\n');

  group('1. 崩溃 minidump 取证（C2）', () {
    test('1.1 crash_handler.cpp 写 dump 到 %TEMP%（MiniDumpNormal）', () {
      final cpp = read('windows/runner/crash_handler.cpp');
      expect(cpp, contains('SetUnhandledExceptionFilter'),
          reason: '进程顶层异常钩子');
      expect(cpp, contains('MiniDumpWriteDump'),
          reason: '写 minidump（调用栈可查，不再猜偏移）');
      expect(cpp, contains('MiniDumpNormal'));
      expect(cpp, contains('GetTempPathW'),
          reason: 'dump 落 %TEMP%（与 himi_runtime.log 同目录）');
      expect(cpp, contains('EXCEPTION_CONTINUE_SEARCH'),
          reason: '写完放行默认链——不掩盖 WER 现场');
    });

    test('1.2 wWinMain 第一件事装钩子', () {
      final cpp = read('windows/runner/main.cpp');
      final idx = cpp.indexOf('int APIENTRY wWinMain');
      expect(idx, greaterThan(0));
      final head = cpp.substring(idx, idx + 300);
      expect(head, contains('InstallCrashHandler()'),
          reason: '钩子必须在任何业务代码之前装上');
    });

    test('1.3 CMake 编译+链接（dbghelp.lib）', () {
      final cmake = read('windows/runner/CMakeLists.txt');
      expect(cmake, contains('"crash_handler.cpp"'));
      expect(cmake, contains('dbghelp.lib'),
          reason: 'MiniDumpWriteDump 在 dbghelp');
    });
  });

  group('2. Runner.rc 模板占位替换（D，任务管理器显示 {{projectName}} 的根因）', () {
    test('2.1 无 {{...}} 占位残留', () {
      // 去注释断言（注释里说明「替换掉 {{projectName}}」是文档，非残留）。
      final rc = codeOnly(read('windows/runner/Runner.rc'));
      expect(rc, isNot(contains('{{projectName}}')));
      expect(rc, isNot(contains('{{organization}}')));
      expect(rc, isNot(contains('{{year}}')));
    });

    test('2.2 描述/产品名是 HIMI，原始文件名是 exe 名', () {
      final rc = read('windows/runner/Runner.rc');
      expect(rc, contains('VALUE "FileDescription", "HIMI"'));
      expect(rc, contains('VALUE "ProductName", "HIMI"'));
      expect(rc, contains('VALUE "OriginalFilename", "himi_syncwatch.exe"'));
    });
  });

  group('3. 关闭链（与 Dart 侧守卫互锁）', () {
    test('3.1 QtPlayer 关闭链无 Flutter 通道调用（纯 socket/process）', () {
      // 712：closeQtPlayer → adapter.dispose → pipe.dispose 只动
      // socket/process/StreamController——不得出现 MethodChannel/invoke。
      final pipe = read('lib/services/player/qt_player_pipe.dart');
      final adapter = read('lib/services/player/qt_player_adapter.dart');
      expect(pipe, isNot(contains('invokeMethod')),
          reason: '关闭链不得调平台通道（应答打到已释放引擎）');
      expect(adapter, isNot(contains('invokeMethod')));
    });

    test('3.2 main.dart 关闭监听只做同步保存', () {
      final src = codeOnly(read('lib/main.dart'));
      final i = src.indexOf('void onWindowClose() {');
      expect(i, greaterThan(0));
      final end = (i + 500).clamp(0, src.length);
      final body = src.substring(i, end);
      expect(body, contains('saveSync(b)'));
      expect(body, isNot(contains('await ')),
          reason: '关闭回调里不得出现 await（引擎拆除竞态根因）');
      expect(body, isNot(contains('getBounds')),
          reason: '关闭时不得调通道 getBounds（应答打到已释放引擎）');
    });
  });
}
