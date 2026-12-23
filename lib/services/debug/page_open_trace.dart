import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/services/log_service.dart';

/// 832：页面首开诊断打点（`[PagePerf]`）——定位「有些页面首次打开要等
/// 一会儿才显示」慢在 shader/raster 还是数据/构建。
///
/// 【为什么需要】Windows 玻璃改为「根层 minimal 钉档 + 仅首页胶囊
/// standard」（832）后，剩余的首开嫌疑面需要真机数据裁决：
/// - **第二帧间隔大**（首帧 build/raster 都小，但第二帧迟迟不来）
///   → raster 线程被 shader 编译 / GPU 阻塞（玻璃侧）；
/// - **首帧 build 大** → Dart 侧同步初始化/构建；
/// - **首帧与第二帧都快但内容晚** → 数据请求 / 图片解码（非玻璃）。
///
/// 【设计】
/// - [PageOpenTrace.begin] 由 [PageOpenTraceObserver] 在路由 push 时调用；
/// - [onFrame] 由 `main.dart` 的 `addTimingsCallback` 持续喂入；
/// - 首帧记 build/raster，第二帧记墙钟差即「首开到第二帧可见」耗时；
/// - **每路由只报告一次**（`_reported` 去重），避免刷屏；
/// - 首帧后 [secondFrameTimeout] 内没有第二帧（卡死场景，恰是最需要
///   取证的）→ 超时兜底报告已收集数据。
///
/// 报告格式（LogService tag = `PagePerf`）：
/// ```
/// [PagePerf] 首开=SettingsScreen 首帧=142ms build=8ms raster=3ms 第二帧=+380ms
/// [PagePerf] 首开=PlayerScreen 首帧=95ms build=4ms raster=2ms 第二帧=超时3000ms
/// ```
class PageOpenTrace {
  PageOpenTrace._();

  static final PageOpenTrace instance = PageOpenTrace._();

  /// 每路由只报告一次的去重集合。
  final Set<String> _reported = <String>{};

  _PageMark? _active;

  /// 首帧后等第二帧的超时（超时即报，抓「首帧后卡死」场景）。
  Duration secondFrameTimeout = const Duration(seconds: 3);

  /// 总开关（测试注入）。
  bool enabled = true;

  /// 已报告过的路由（测试断言用）。
  Set<String> get reported => Set.unmodifiable(_reported);

  /// 当前活跃追踪的路由标签（测试断言用）。
  String? get activeLabel => _active?.label;

  /// 开始追踪某路由的首开（每路由仅首次有效）。
  ///
  /// **不在这里创建超时 Timer**——超时计时从**首帧到达**起算（见 [onFrame]）。
  /// 原因：路由 push 到首帧之间没有第二帧可等，且 widget 测试里
  /// `addTimingsCallback` 不喂帧，push 即建 Timer 会让所有含路由的结构
  /// 测试以 pending timer 失败（54 个测试连环挂）。
  void begin(String label, {Duration? timeout}) {
    if (!enabled) return;
    if (_reported.contains(label)) {
      // 已报告过：不再追踪（首开只关心第一次）。
      _active?.timer?.cancel();
      _active = null;
      return;
    }
    final mark = _PageMark(label)
      ..timeout = timeout ?? secondFrameTimeout;
    mark.sw.start();
    _active = mark;
  }

  /// 取消追踪（路由 pop/移除：本次首开未完成，下次 push 重新追踪）。
  void cancel(String label) {
    if (_active?.label != label) return;
    _active?.timer?.cancel();
    _active = null;
  }

  /// 喂入一帧（`main.dart` addTimingsCallback 持续调用）。
  void onFrame({required int buildMs, required int rasterMs}) {
    final m = _active;
    if (m == null) return;
    m.frames++;
    // 长帧（>50ms）单独记录——raster 大头通常是 shader 编译/GPU 阻塞。
    if (buildMs > 50 && buildMs > m.maxBuildMs) m.maxBuildMs = buildMs;
    if (rasterMs > 50 && rasterMs > m.maxRasterMs) m.maxRasterMs = rasterMs;
    if (m.frames == 1) {
      m.firstFrameMs = m.sw.elapsedMilliseconds;
      m.buildMs = buildMs;
      m.rasterMs = rasterMs;
      // 首帧到达才起第二帧超时计时（卡死取证：首帧后第二帧永不来）。
      // 放在首帧后而非 begin：测试不喂帧就永不创建 Timer。
      m.timer = Timer(m.timeout, () {
        if (identical(_active, m)) _finish();
      });
      return;
    }
    if (m.frames == 2) {
      m.secondFrameMs = m.sw.elapsedMilliseconds;
      _finish();
    }
  }

  void _finish() {
    final m = _active;
    if (m == null) return;
    m.timer?.cancel();
    _active = null;
    _reported.add(m.label);

    final buf = StringBuffer('首开=${m.label}');
    buf.write(' 首帧=${m.firstFrameMs ?? '?'}ms');
    buf.write(' build=${m.buildMs ?? '?'}ms');
    buf.write(' raster=${m.rasterMs ?? '?'}ms');
    if (m.secondFrameMs != null) {
      buf.write(' 第二帧=+${m.secondFrameMs}ms');
    } else {
      buf.write(' 第二帧=超时${m.timeout.inMilliseconds}ms');
    }
    if (m.maxRasterMs > 0) buf.write(' 最大raster=${m.maxRasterMs}ms');
    if (m.maxBuildMs > 0) buf.write(' 最大build=${m.maxBuildMs}ms');
    LogService().log('PagePerf', buf.toString());
  }

  /// 测试重置。
  @visibleForTesting
  void reset() {
    _active?.timer?.cancel();
    _active = null;
    _reported.clear();
  }
}

class _PageMark {
  _PageMark(this.label);

  final String label;
  Duration timeout = const Duration(seconds: 3);
  final Stopwatch sw = Stopwatch();
  Timer? timer;
  int frames = 0;
  int? firstFrameMs;
  int? secondFrameMs;
  int? buildMs;
  int? rasterMs;
  int maxBuildMs = 0;
  int maxRasterMs = 0;
}

/// 路由观察者：push 时开始首开追踪，pop/移除时取消。
///
/// 挂载点（两处，见 `core/router.dart`）：
/// - GoRouter 根级 `observers`（详情/搜索/播放等根 push）；
/// - `branchObservers()`（分支内 push，设置子页等）。
///
/// 路由标签优先取 `Page.child.runtimeType`（`_themePage` 等自定义 page
/// 未设 name，GoRouter 的 `state.name ?? state.path` 不会生效），回退到
/// `RouteSettings.name`，再回退到 runtimeType。
class PageOpenTraceObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    PageOpenTrace.instance.begin(labelOf(route));
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    PageOpenTrace.instance.cancel(labelOf(route));
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    PageOpenTrace.instance.cancel(labelOf(route));
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) PageOpenTrace.instance.cancel(labelOf(oldRoute));
    if (newRoute != null) PageOpenTrace.instance.begin(labelOf(newRoute));
  }

  /// 路由标签（可单测）。
  static String labelOf(Route<dynamic> route) =>
      labelOfSettings(route.settings);

  /// 核心标签逻辑：`Page.child.runtimeType` 优先，回退 name/runtimeType。
  static String labelOfSettings(RouteSettings s) {
    if (s is MaterialPage) return s.child.runtimeType.toString();
    if (s is CustomTransitionPage) return s.child.runtimeType.toString();
    return s.name ?? s.runtimeType.toString();
  }
}
