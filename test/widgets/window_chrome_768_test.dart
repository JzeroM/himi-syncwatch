import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/shell/shell_side_drawer.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/widgets/glass/connected_title_glass.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:himi_syncwatch/widgets/window_chrome_inset.dart';
import 'package:himi_syncwatch/widgets/window_title_bar.dart';

import '../helpers/test_fakes.dart';

/// 768：无边框窗口结构 widget 测试（根因回归钉死）。
///
/// 767 真机三现象（玻璃柱不贴顶/标题栏与侧边栏割裂、只有侧边栏右边能
/// 拖拽、首页顶部胶囊点不到要点下面一点）同源：app 级 `Padding(top: 44)`
/// 包整棵 shell，⌐ 玻璃与手势层被拖低 44px。本测试用真实布局钉死：
/// 1. 页面内容下沉后，标题带（y0..44）与内容区（y≥44）互不侵占——
///    **内容顶部控件可点**（旧手势层在 y44..88 吞点击，此处回归）；
/// 2. L 形玻璃贴窗口顶 (0,0)；
/// 3. 全宽 translucent 拖拽带：标题带拖拽发 `startDrag`、点击穿透下层；
/// 4. HIMI 标题条品牌在位；非 Windows 零占位。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('himi/window_controls');
  final calls = <String>[];

  setUp(() {
    calls.clear();
    WindowControls.supportedOverride = () => true;
    // 796：自绘标题栏默认关（房间安全）——非房间场景测试里显式开启。
    WindowControls.frameless.value = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
  });

  tearDown(() {
    WindowControls.supportedOverride = null;
    WindowControls.frameless.value = false;
    WindowControls.isFocused.value = true;
    WindowControls.isMaximized.value = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  void setViewSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// shell 布局需要 settingsProvider（GlassContainer 读 glassUi）——
  /// 与 main_shell_test 同款 fake override。
  Widget shellPump(Widget content) => ProviderScope(
        overrides: [
          settingsProvider
              .overrideWith((ref) => FakeSettingsNotifier(const AppSettings())),
        ],
        child: MaterialApp(
          home: ShellDesktopLayout(
            content: content,
            currentIndex: 0,
            onSelect: (_) {},
          ),
        ),
      );

  group('768 shell 布局（⌐ 玻璃贴顶 + 内容下沉）', () {
    testWidgets('L 形玻璃贴窗口顶 (0,0)，HIMI 品牌在横臂', (tester) async {
      setViewSize(tester, const Size(1200, 700));
      await tester.pumpWidget(shellPump(const SizedBox.expand()));

      final glass = find.byType(LShapedGlass);
      expect(glass, findsOneWidget, reason: '⌐ 玻璃必须挂载');
      // 玻璃贴窗口顶——767 真机「玻璃柱从 y44 才开始」的回归点。
      expect(tester.getTopLeft(glass), Offset.zero);
      // 770：品牌在标题横臂（收起态 = 单字母 H 字标），不再是裸 HIMI
      // 文字、也不在柱内。
      expect(find.text('H'), findsOneWidget);
      expect(find.text('HIMI'), findsNothing);
      expect(tester.getTopLeft(find.text('H')).dy, lessThan(44),
          reason: '品牌必须在标题横臂带内');
    });

    testWidgets('品牌在侧边栏与标题栏交界区（柱宽水平居中，771 修正）',
        (tester) async {
      setViewSize(tester, const Size(1200, 700));
      await tester.pumpWidget(shellPump(const SizedBox.expand()));
      // 导航第一个 item 顶 ≈ 55（44 横臂 + 8 呼吸 + 3 item padding）。
      final item = find.byKey(const ValueKey('shellDockItem_0'));
      expect(tester.getTopLeft(item).dy, moreOrLessEquals(55, epsilon: 2),
          reason: '品牌移除后导航整体上移（原 ~118）');
      // 收起态：H 字标居中于 72px 柱（中心 x=36）、在横臂带内。
      // 773：品牌再下移一点——中线 +6px（中心 y 22 → 28）。
      final h = find.text('H');
      expect(h, findsOneWidget);
      expect(tester.getCenter(h).dx, moreOrLessEquals(36, epsilon: 2),
          reason: '品牌居中于交界区（柱中心）');
      expect(tester.getCenter(h).dy, moreOrLessEquals(28, epsilon: 3),
          reason: '773：品牌下移一点（不顶窗沿）');
      expect(tester.getCenter(h).dy, lessThan(44));
      // 展开态：HIMI 居中于 200px 柱（中心 x=100 = 轨道中心）。
      await tester.tap(find.byKey(const ValueKey('drawerToggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('HIMI'), findsOneWidget);
      expect(find.text('同步观影'), findsOneWidget);
      expect(tester.getCenter(find.text('HIMI')).dx,
          moreOrLessEquals(100, epsilon: 2),
          reason: '展开态品牌中心 = 轨道中心');
      expect(tester.getCenter(find.text('HIMI')).dy, lessThan(44),
          reason: '品牌在标题横臂带内');
    });

    testWidgets('展开态图标文字整组居中（组中心 = 轨道中心 100）', (tester) async {
      setViewSize(tester, const Size(1200, 700));
      await tester.pumpWidget(shellPump(const SizedBox.expand()));
      await tester.tap(find.byKey(const ValueKey('drawerToggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // item0 组 = 图标左缘 .. 文字右缘，中心应落在轨道中心 100
      //（770：原来 MainAxisStart + Expanded 文字把整组推到左边）。
      final icon = find.byType(TintableIcon).first;
      final label = find.text('首页');
      expect(label, findsOneWidget);
      final left = tester.getTopLeft(icon).dx;
      final right = tester.getTopRight(label).dx;
      expect((left + right) / 2, moreOrLessEquals(100, epsilon: 4),
          reason: '展开态图标+文字整组居中（原左贴）');
    });

    testWidgets('折叠态图标居中（rail 72 内中心 x=36，769 修偏右）',
        (tester) async {
      setViewSize(tester, const Size(1200, 700));
      await tester.pumpWidget(shellPump(const SizedBox.expand()));
      // 折叠态（controller 初始 0）：48px 图标块应居中于 72px 轨道。
      final tile = find.byKey(const ValueKey('shellDockItem_0'));
      expect(tester.getCenter(tile).dx, moreOrLessEquals(36, epsilon: 1.5),
          reason: '原 padding 16/4 使图标中心偏右 6px（用户反馈「太靠右」）');
    });

    testWidgets('页面顶部控件可点（767 回归：手势层吞点击）', (tester) async {
      setViewSize(tester, const Size(1200, 700));
      var taps = 0;
      await tester.pumpWidget(shellPump(Column(
        children: [
          // 模拟首页顶部胶囊控件（内容区顶部 32px）。
          GestureDetector(
            key: const ValueKey('capsule'),
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox(width: 120, height: 32),
          ),
        ],
      )));

      // 内容区从 y44 起（下沉），胶囊占 y44..76——点它的**上半部**。
      final capsule = find.byKey(const ValueKey('capsule'));
      final topLeft = tester.getTopLeft(capsule);
      expect(topLeft.dy, moreOrLessEquals(44, epsilon: 1),
          reason: '内容应下沉 44px');
      await tester.tapAt(Offset(topLeft.dx + 60, topLeft.dy + 8));
      await tester.pump();
      expect(taps, 1, reason: '胶囊上半部必须可点（旧 bug：只能点下面）');
    });
  });

  group('768 全局 overlay（全宽 translucent 拖拽带）', () {
    testWidgets('标题带任意位置拖拽发 startDrag；点击穿透下层', (tester) async {
      setViewSize(tester, const Size(1200, 700));
      var underTaps = 0;
      await tester.pumpWidget(MaterialApp(
        home: Stack(
          children: [
            // 下层控件伸进标题带（模拟极端页面）——translucent 必须透点。
            Positioned(
              top: 10,
              left: 100,
              child: GestureDetector(
                key: const ValueKey('under'),
                behavior: HitTestBehavior.opaque,
                onTap: () => underTaps++,
                child: const SizedBox(width: 80, height: 24),
              ),
            ),
            const WindowControlsOverlay(),
          ],
        ),
      ));

      // ① 标题带中部（远离按钮/下层控件）拖拽 → startDrag。
      final gesture = await tester.startGesture(const Offset(600, 20));
      await gesture.moveBy(const Offset(24, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      expect(calls, contains('startDrag'),
          reason: '标题带拖拽必须进原生移动循环');

      // ② 下层控件点击穿透（translucent 不吞点击）。
      await tester.tapAt(const Offset(140, 22));
      await tester.pump();
      expect(underTaps, 1, reason: '拖拽带必须穿透点击给下层');
    });

    testWidgets('三钮挂载 + C6 失焦减淡渲染不炸', (tester) async {
      setViewSize(tester, const Size(1200, 700));
      await tester.pumpWidget(MaterialApp(
        home: Stack(children: [const WindowControlsOverlay()]),
      ));

      expect(find.byType(WindowControlButtons), findsOneWidget);
      // 780：Tooltip 已移除（白条真凶）——三钮用 key + Semantics label。
      expect(find.byKey(const ValueKey('windowCaptionMinimize')), findsOneWidget);
      expect(find.byKey(const ValueKey('windowCaptionClose')), findsOneWidget);

      WindowControls.isFocused.value = false;
      await tester.pumpAndSettle();
      WindowControls.isFocused.value = true;
      await tester.pumpAndSettle();
    });
  });

  group('768 WindowChromeInset / 平台门控', () {
    testWidgets('supported → 下沉 44；非 Windows → 零变化', (tester) async {
      const child = SizedBox(width: 100, height: 100);
      await tester.pumpWidget(MaterialApp(
        home: WindowChromeInset(child: child),
      ));
      expect(find.byType(Padding), findsOneWidget);

      WindowControls.supportedOverride = () => false;
      await tester.pumpWidget(MaterialApp(
        home: WindowChromeInset(child: child),
      ));
      expect(find.byType(Padding), findsNothing,
          reason: '非 Windows 不得下沉');
    });

    testWidgets('非 Windows：shell 零占位（无 ⌐ 玻璃/无 HIMI）', (tester) async {
      WindowControls.supportedOverride = () => false;
      setViewSize(tester, const Size(1200, 700));
      await tester.pumpWidget(shellPump(const SizedBox.expand()));
      expect(find.byType(LShapedGlass), findsNothing);
      expect(find.text('HIMI'), findsNothing);
    });
  });
}
