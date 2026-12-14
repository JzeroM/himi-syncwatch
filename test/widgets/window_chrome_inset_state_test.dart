import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/widgets/window_chrome_inset.dart';

/// 781：[WindowChromeInset] **恒定子树**守卫。
///
/// 真因：旧实现 `if (!framelessOn) return child;` 在 frameless 翻转时换
/// 子树根（Padding ⇄ 页面）→ Flutter 判定不可复用 → **整棵页面 State 被
/// 销毁重建**（进房 setFrameless(false) 一次、退房 true 一次，每次翻转）：
/// - 房间资源列表被二次 initState 读空（pendingRoomEpisodesProvider 一次性消费）
/// - 房间关闭拦截被旧 State 的 dispose 拆掉（✕ 直接关掉两窗）
/// - 详情页选集/滚动、首页各栏状态在进/退房时全部重置
///
/// 守卫：翻转后页面 State **不重建**（createState 只跑一次、状态保留），
/// 顶距 0 ⇄ 44 参数化变化。
class _Probe extends StatefulWidget {
  const _Probe();

  static int createCount = 0;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  int marker = 0;

  @override
  void initState() {
    super.initState();
    _Probe.createCount++;
    marker = 42;
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 50, height: 50);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    WindowControls.supportedOverride = () => true;
    WindowControls.frameless.value = true;
  });

  tearDown(() {
    WindowControls.supportedOverride = null;
    WindowControls.frameless.value = false;
  });

  group('781 WindowChromeInset 恒定子树', () {
    test('源码守卫：builder 不换根（无 return child 早退），顶距参数化', () {
      final src =
          File('lib/widgets/window_chrome_inset.dart').readAsStringSync();
      final builder = src.substring(src.indexOf('ValueListenableBuilder'));
      // 先剥注释（解说文字里会有历史写法示例，不能当代码断言）。
      final code = builder
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(code, isNot(contains('return child')),
          reason: '换根 = 翻转时整页 State 重建（真因）');
      expect(
          code,
          contains(
              'top: (!bleed && framelessOn) ? WindowTitleBar.defaultHeight : 0'),
          reason: '顶距参数化（0 ⇄ 44，bleed 详情页始终 0），子树恒定');
    });

    testWidgets('frameless 翻转：页面 State 不重建、状态保留', (tester) async {
      _Probe.createCount = 0;
      await tester.pumpWidget(MaterialApp(
        home: WindowChromeInset(child: const _Probe()),
      ));
      expect(_Probe.createCount, 1);

      for (final next in [false, true, false, true]) {
        WindowControls.frameless.value = next;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(_Probe.createCount, 1,
            reason: '翻转到 $next 后页面 State 不得重建');
        final state = tester.state<_ProbeState>(find.byType(_Probe));
        expect(state.marker, 42, reason: '页面状态必须保留');
      }
    });

    testWidgets('顶距 0 ⇄ 44 随 frameless 变化（内容让出标题条）', (tester) async {
      WindowControls.frameless.value = false;
      await tester.pumpWidget(MaterialApp(
        home: WindowChromeInset(child: const _Probe()),
      ));
      expect(tester.getTopLeft(find.byType(_Probe)).dy, 0);
      WindowControls.frameless.value = true;
      await tester.pump();
      expect(tester.getTopLeft(find.byType(_Probe)).dy, 44);
    });

    testWidgets('785 bleed：详情页 frameless 下顶距仍为 0（整体上移）',
        (tester) async {
      WindowControls.frameless.value = true;
      await tester.pumpWidget(MaterialApp(
        home: WindowChromeInset(bleed: true, child: const _Probe()),
      ));
      expect(tester.getTopLeft(find.byType(_Probe)).dy, 0,
          reason: '详情页不要顶栏（顶距 0）');
    });
  });
}
