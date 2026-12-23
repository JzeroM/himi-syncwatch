import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/services/debug/page_open_trace.dart';
import 'package:himi_syncwatch/services/log_service.dart';

/// 832：`[PagePerf]` 首开打点纯逻辑单测。
///
/// 锁死语义：
/// 1. 首帧记 build/raster，第二帧记墙钟差并报告（格式固定）；
/// 2. 每路由只报告一次（去重），pop 取消后可重新追踪；
/// 3. 首帧后超时无第二帧 → 超时兜底报告（抓「首帧后卡死」）；
/// 4. 长帧（>50ms）计入报告；
/// 5. 路由标签：Page.child.runtimeType 优先，回退 name/runtimeType。
void main() {
  late PageOpenTrace trace;
  List<String> perfLogs() => LogService()
      .entries
      .where((e) => e.contains('[PagePerf]'))
      .toList();

  setUp(() {
    LogService().clear();
    trace = PageOpenTrace.instance;
    trace.reset();
    trace.enabled = true;
    trace.secondFrameTimeout = const Duration(seconds: 3);
  });

  tearDown(() {
    trace.reset();
  });

  test('首开两帧报告：格式与耗时', () {
    trace.begin('SettingsScreen');
    trace.onFrame(buildMs: 8, rasterMs: 3);
    expect(perfLogs(), isEmpty, reason: '首帧只记录不报告');
    trace.onFrame(buildMs: 5, rasterMs: 2);

    final logs = perfLogs();
    expect(logs, hasLength(1));
    expect(logs.single, contains('首开=SettingsScreen'));
    expect(logs.single, contains('首帧='));
    expect(logs.single, contains('build=8ms'));
    expect(logs.single, contains('raster=3ms'));
    expect(logs.single, contains('第二帧=+'));
    expect(trace.reported, contains('SettingsScreen'));
    expect(trace.activeLabel, isNull);
  });

  test('每路由只报告一次', () {
    trace.begin('HomeScreen');
    trace.onFrame(buildMs: 1, rasterMs: 1);
    trace.onFrame(buildMs: 1, rasterMs: 1);
    expect(perfLogs(), hasLength(1));

    trace.begin('HomeScreen'); // 第二次进入同一路由
    expect(trace.activeLabel, isNull, reason: '已报告的路由不再追踪');
    trace.onFrame(buildMs: 1, rasterMs: 1);
    expect(perfLogs(), hasLength(1), reason: '不重复报告');
  });

  test('pop 取消后可重新追踪（未完成的首开不算数）', () {
    trace.begin('DetailScreen');
    trace.onFrame(buildMs: 1, rasterMs: 1);
    trace.cancel('DetailScreen'); // 用户 pop 了，首开未完成
    expect(perfLogs(), isEmpty);
    expect(trace.reported, isEmpty);

    trace.begin('DetailScreen'); // 再次 push → 重新追踪
    expect(trace.activeLabel, 'DetailScreen');
    trace.onFrame(buildMs: 1, rasterMs: 1);
    trace.onFrame(buildMs: 1, rasterMs: 1);
    expect(perfLogs(), hasLength(1));
  });

  test('首帧后超时无第二帧 → 超时兜底报告', () async {
    trace.secondFrameTimeout = Duration.zero;
    trace.begin('StuckScreen');
    trace.onFrame(buildMs: 2, rasterMs: 1);
    // Duration.zero 的 Timer 在事件循环下一轮触发。
    await Future<void>.delayed(Duration.zero);

    final logs = perfLogs();
    expect(logs, hasLength(1), reason: '卡死场景必须取证（第二帧永远不来）');
    expect(logs.single, contains('第二帧=超时0ms'));
    expect(trace.reported, contains('StuckScreen'));
  });

  test('长帧（>50ms）计入报告——shader 编译/GPU 阻塞的直接证据', () {
    trace.begin('PlayerScreen');
    trace.onFrame(buildMs: 8, rasterMs: 320); // 首帧 raster 320ms（长帧）
    trace.onFrame(buildMs: 6, rasterMs: 120); // 第二帧也长

    final logs = perfLogs();
    expect(logs, hasLength(1));
    expect(logs.single, contains('最大raster=320ms'),
        reason: '记录第一帧的长帧值（320 > 120 取最大）');
  });

  test('disabled 时不追踪', () {
    trace.enabled = false;
    trace.begin('X');
    expect(trace.activeLabel, isNull);
    trace.onFrame(buildMs: 1, rasterMs: 1);
    expect(perfLogs(), isEmpty);
  });

  group('路由标签', () {
    test('MaterialPage → child.runtimeType', () {
      final page = MaterialPage<void>(child: const Scaffold(body: SizedBox()));
      expect(PageOpenTraceObserver.labelOfSettings(page), 'Scaffold');
    });

    test('CustomTransitionPage → child.runtimeType', () {
      final page = CustomTransitionPage<void>(
        child: const Scaffold(body: SizedBox()),
        transitionsBuilder: (_, __, ___, child) => child,
      );
      expect(PageOpenTraceObserver.labelOfSettings(page), 'Scaffold');
    });

    test('无 name 的 Page → runtimeType 兜底', () {
      final page = MaterialPage<void>(child: const SizedBox());
      expect(PageOpenTraceObserver.labelOfSettings(page), 'SizedBox');
    });

    test('显式 name 的 RouteSettings → name', () {
      const settings = RouteSettings(name: '/settings');
      expect(PageOpenTraceObserver.labelOfSettings(settings), '/settings');
    });
  });

  group('NavigatorObserver 接线', () {
    test('didPush 开始追踪，didPop 取消', () {
      final observer = PageOpenTraceObserver();
      final route = MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/detail'),
        builder: (_) => const Scaffold(body: SizedBox()),
      );

      observer.didPush(route, null);
      expect(trace.activeLabel, '/detail');

      observer.didPop(route, null);
      expect(trace.activeLabel, isNull);
      expect(perfLogs(), isEmpty);
    });
  });
}
