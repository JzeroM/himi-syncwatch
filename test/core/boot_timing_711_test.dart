import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 711：Windows「打开软件要等好久」——先补**全程耗时打点**，让下一份
/// 日志能直接指出最贵的一段。
///
/// ## 为什么补
///
/// 真机日志（160552）首条是 `16:05:21.755 设备能力评估`，已是 bootstrap
/// 末段；此前的「双击 → Dart VM → bootstrap → runApp → 首帧 → 首页
/// 数据」全程零日志，慢在哪一段完全黑箱，无法定位。
///
/// ## 打点链（四段）
///
/// 1. `Boot 进程入口 → Dart main`：native `wWinMain` 把进程入口墙钟写进
///    环境变量 `HIMI_BOOT_WALL_MS`，Dart `main()` 首行读取算差值；
/// 2. `Boot <阶段> +Xms（累计 Yms）`：bootstrap 内 4 个分段；
/// 3. `Boot 首帧提交完成`：runApp 后 post-frame（713 勘误：打点语义是
///    「UI 线程提交绘制指令」，窗口 Show 已与首帧渲染解耦，见
///    `flutter_window.cpp SetNextFrameCallback → Show()`）；
/// 4. `Boot 首页 _init ...`：首页数据到位（用户感知「能用了」的终点）。
void main() {
  String read(String p) => File(p).readAsStringSync();

  String codeOnly(String s) => s
      .split('\n')
      .where((l) {
        final t = l.trimLeft();
        return !t.startsWith('//') && !t.startsWith('*');
      })
      .join('\n');

  group('1. 进程入口墙钟（native → Dart）', () {
    test('1.1 wWinMain 写 HIMI_BOOT_WALL_MS（FILETIME → Unix 毫秒）', () {
      final cpp = codeOnly(read('windows/runner/main.cpp'));
      expect(cpp, contains('SetEnvironmentVariableW(L"HIMI_BOOT_WALL_MS"'));
      expect(cpp, contains('GetSystemTimeAsFileTime'),
          reason: '用 FILETIME 起点，避免 GetTickCount64 的开机基准');
      expect(cpp, contains('11644473600000'),
          reason: 'FILETIME(1601) → Unix epoch 换算常量');
      // 必须在窗口创建之前（Dart main 跑之前就要就位）
      expect(
        cpp.indexOf('HIMI_BOOT_WALL_MS'),
        lessThan(cpp.indexOf('window.Create')),
        reason: '环境变量要在建窗（触发 Dart 启动）前设置',
      );
    });

    test('1.1b 712：GetProcessTimes 进程创建墙钟（测 DLL 加载/杀软段）', () {
      final cpp = codeOnly(read('windows/runner/main.cpp'));
      expect(cpp, contains('GetProcessTimes'),
          reason: '进程创建时刻是「双击 → wWinMain」耗时的唯一进程内基线');
      expect(cpp, contains('SetEnvironmentVariableW(L"HIMI_BOOT_PROC_CREATE_MS"'));
    });

    test('1.2 Dart main 首行读环境变量打点（其他平台静默）', () {
      final main = codeOnly(read('lib/main.dart'));
      final idx = main.indexOf('void main() async');
      expect(idx, greaterThan(0));
      final head = main.substring(idx, idx + 400);
      expect(head, contains('_logBootEntry()'),
          reason: 'main() 第一件事就是打点');
      expect(main, contains("Platform.environment['HIMI_BOOT_WALL_MS']"));
      // 防误报：负值/超 120s 不打
      expect(
        main,
        anyOf(contains('elapsed > 120000'), contains('toMain > 120000')),
        reason: '超界值不打（防时钟异常误导）',
      );
    });

    test('1.2b 712：三段拆分（进程创建→wWinMain→Dart main）', () {
      final main = codeOnly(read('lib/main.dart'));
      expect(main, contains("Platform.environment['HIMI_BOOT_PROC_CREATE_MS']"),
          reason: '进程创建墙钟要读');
      expect(main, contains('进程创建 → wWinMain'),
          reason: '13.6s 黑箱段（EXE/DLL 加载+杀软）要单独一行');
      expect(main, contains('进程入口 → Dart main'),
          reason: 'wWinMain → Dart main 段保留');
    });
  });

  group('2. bootstrap 分段计时', () {
    test('2.1 bootStage 打点含 +增量 与 累计', () {
      final main = codeOnly(read('lib/main.dart'));
      expect(main, contains('Stopwatch()..start()'));
      expect(
        main.contains(r".log('Boot', '$name +${now - bootMarkMs}ms") ||
            main.contains('累计'),
        isTrue,
        reason: '分段格式：+增量（累计）',
      );
    });

    test('2.2 关键分段齐全（并行项 / fvp / runApp 前 / 首帧）', () {
      final main = codeOnly(read('lib/main.dart'));
      expect(main, contains('并行启动项'));
      expect(main, contains('fvp/media_kit 初始化'));
      expect(main, contains('runApp 前置'));
      // 713 勘误后打点名：「首帧提交」≠「可见」（上屏在 raster 之后，
      // 窗口 Show 已与首帧渲染解耦，见 flutter_window.cpp）。
      expect(main, contains('首帧提交完成'));
    });

    test('2.3 首帧打点在 runApp 之后注册', () {
      final main = codeOnly(read('lib/main.dart'));
      final runIdx = main.indexOf('runApp(');
      final frameIdx = main.indexOf('首帧提交完成');
      expect(runIdx, greaterThan(0));
      expect(frameIdx, greaterThan(runIdx),
          reason: '首帧回调必须在 runApp 后注册才有意义');
    });
  });

  group('3. 首页首屏打点', () {
    test('3.1 _init 三处打点（列表/会话/完成）', () {
      final home = codeOnly(read('lib/screens/home/home_screen.dart'));
      expect(home, contains("'Boot', '首页 _init：读服务器列表"));
      expect(home, contains('首页 _init：会话/排序加载'));
      expect(home, contains('首页 _init 完成'));
      expect(home, contains('Stopwatch()..start()'));
    });

    test('3.2 home_screen 已 import LogService', () {
      final home = read('lib/screens/home/home_screen.dart');
      expect(home, contains("import 'package:himi_syncwatch/services/log_service.dart'"));
    });
  });

  group('4. stdout 无效句柄噪音（160552 日志开头 FATAL 栈的根因）', () {
    test('4.1 hasTerminal 判定 + 首次失败后永久关闭', () {
      final log = codeOnly(read('lib/services/log_service.dart'));
      expect(log, contains('stdout.hasTerminal'),
          reason: 'Windows GUI 无控制台 → 句柄无效，写前判定');
      expect(log, contains('_stdoutUsable = false'),
          reason: '写失败后置位，后续不再撞句柄');
      // 不能再有裸 writeln 暴露在 catch 外
      expect(log, isNot(contains('      stdout.writeln(entry);\n    } catch (_) {\n      // 698')));
    });

    test('4.2 Zone 不再被句柄错误刷屏（错误应被局部吞掉）', () {
      final main = codeOnly(read('lib/main.dart'));
      // 打点函数自身必须包 try（不能因为打点失败影响启动）
      expect(main, contains('void _logBootEntry()'));
      final idx = main.indexOf('void _logBootEntry()');
      expect(main.substring(idx, idx + 300), contains('try {'));
    });
  });
}
