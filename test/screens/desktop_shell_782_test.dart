import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/shell/desktop_shell.dart';
import 'package:himi_syncwatch/services/window_controls.dart';

import '../helpers/test_fakes.dart';

/// 782（v8）：桌面沉浸式壳守卫。
///
/// 设计（用户逐轮拍板）：
/// - 撤掉左侧边栏 + 连体标题栏；
/// - 顶行 = 系统三钮（全局 WindowControlsOverlay，44px）；
/// - 第二行 = 标题胶囊（服务器切换）居左 + 搜索胶囊居右；
/// - 三组悬浮胶囊：内容（左中纵排）/ 房间（左下）/ 工具（右下）；
/// - 全部胶囊 = 手机同款液态玻璃 + 水滴弹簧（`AnimatedGlassIndicator`，
///   竖排 easeOutBack 350ms）；
/// - **双向安全轨道**：内容列左右各让 [DesktopShellLayout.railWidth]，
///   滚动内容任何位置不被胶囊遮挡。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final calls = <int>[];

  setUp(() {
    calls.clear();
    WindowControls.supportedOverride = () => true;
    WindowControls.frameless.value = true;
  });

  tearDown(() {
    WindowControls.supportedOverride = null;
    WindowControls.frameless.value = false;
  });

  void setViewSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpShell(WidgetTester tester, {Size size = const Size(1280, 720)}) async {
    setViewSize(tester, size);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsProvider
            .overrideWith((ref) => FakeSettingsNotifier(const AppSettings())),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: DesktopShellLayout(
            currentIndex: 0,
            onSelect: calls.add,
            content: const SizedBox.expand(
              key: ValueKey('probeContent'),
              child: ColoredBox(color: Color(0xFF101010)),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  group('782 桌面沉浸式壳（结构）', () {
    testWidgets('三组胶囊 + 服务器/搜索胶囊在位', (tester) async {
      await pumpShell(tester);
      expect(find.byKey(const ValueKey('desktopContentDock')), findsOneWidget);
      expect(find.byKey(const ValueKey('desktopRoomDock')), findsOneWidget);
      expect(find.byKey(const ValueKey('desktopToolsDock')), findsOneWidget);
      for (final l in ['首页', '收藏', '资源', '声网', '设置', '开房间', '加入房间']) {
        expect(find.byKey(ValueKey('desktopCapsule_$l')), findsOneWidget,
            reason: '缺「$l」胶囊项');
      }
      expect(find.byKey(const ValueKey('desktopSearchField')), findsOneWidget);
      expect(find.text('HIMI'), findsOneWidget);
      // 未配置服务器时的兜底文案
      expect(find.text('未连接服务器'), findsOneWidget);
    });

    testWidgets('双向安全轨道：内容列 = 窗宽-2*rail，顶部让出两行', (tester) async {
      await pumpShell(tester);
      final content = find.byKey(const ValueKey('shellContentArea'));
      expect(tester.getTopLeft(content).dx, DesktopShellLayout.railWidth);
      expect(
          tester.getSize(content).width,
          1280 - 2 * DesktopShellLayout.railWidth,
          reason: '左右胶囊所在竖带永不与内容重叠');
      expect(tester.getTopLeft(content).dy,
          DesktopShellLayout.topRowHeight + DesktopShellLayout.capsuleRowHeight,
          reason: '内容从顶行+胶囊行之下开始');
    });

    testWidgets('frameless=false（房间）：原样内容，不画浮动壳', (tester) async {
      WindowControls.frameless.value = false;
      await pumpShell(tester);
      expect(find.byKey(const ValueKey('probeContent')), findsOneWidget);
      expect(find.byKey(const ValueKey('desktopContentDock')), findsNothing);
      expect(find.byKey(const ValueKey('desktopRoomDock')), findsNothing);
      expect(find.byKey(const ValueKey('desktopToolsDock')), findsNothing);
    });
  });

  group('782 胶囊导航接线', () {
    testWidgets('内容胶囊 → onSelect(1/2)；工具胶囊 → onSelect(3/4)', (tester) async {
      await pumpShell(tester);
      await tester.tap(find.byKey(const ValueKey('desktopCapsule_收藏')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('desktopCapsule_资源')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('desktopCapsule_声网')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('desktopCapsule_设置')));
      await tester.pump();
      expect(calls, [1, 2, 3, 4]);
    });
  });

  group('782 源码守卫', () {
    test('main_shell 桌面分支用新壳；旧侧边栏不再接入', () {
      final shell =
          File('lib/screens/shell/main_shell.dart').readAsStringSync();
      expect(shell, contains('DesktopShellLayout('));
      expect(shell, contains('content: scrollable'));
      // 桌面分支不再实例化旧壳
      final desktopBranch = shell.substring(shell.indexOf('if (isDesktop)'));
      expect(desktopBranch.substring(0, 600), isNot(contains('ShellDesktopLayout(')),
          reason: '旧左栏壳必须退出应用');
    });

    test('液态玻璃水滴：AnimatedGlassIndicator 竖向 + easeOutBack 弹簧', () {
      final src = File('lib/screens/shell/desktop_shell.dart').readAsStringSync();
      expect(src, contains('AnimatedGlassIndicator'));
      expect(src, contains('direction: Axis.vertical'));
      expect(src, contains('Curves.easeOutBack'));
      expect(src, contains('GlassContainer('), reason: '胶囊玻璃外框');
    });

    test('搜索胶囊：防抖 + 下拉建议 + 完整搜索页', () {
      final src = File('lib/screens/shell/desktop_shell.dart').readAsStringSync();
      expect(src, contains('Duration(milliseconds: 300)'));
      expect(src, contains('globalSearchProvider'));
      expect(src, contains('GlobalSearchScreen('));
      expect(src, contains('查看全部结果'));
    });
  });
}
