import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/shell/desktop_shell.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/widgets/server_title_dropdown.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';

import '../helpers/test_fakes.dart';

/// 782/784：桌面沉浸式壳守卫（v5 定稿）。
///
/// 设计（用户逐轮拍板）：
/// - 左侧内容胶囊（首页/收藏/资源，旧 PNG 图标）常驻、纵向居中；
/// - 右侧工具胶囊（声网/设置，不含房间）纵向居中、与左侧对称；
/// - 左下角房间圆胶囊独立（开房间/加入房间），**仅首页**；
/// - 顶栏第二行（老形态服务器胶囊 + 裸搜索框）**仅首页**；
/// - 首页 hero 全宽出血，其余行加安全带（胶囊永不遮挡内容）。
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

  Future<void> pumpShell(
    WidgetTester tester, {
    Size size = const Size(1280, 720),
    int index = 0,
  }) async {
    setViewSize(tester, size);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsProvider
            .overrideWith((ref) => FakeSettingsNotifier(const AppSettings())),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: DesktopShellLayout(
            currentIndex: index,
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

  group('784 桌面沉浸式壳（结构）', () {
    testWidgets('首页：内容/工具胶囊 + 房间胶囊 + 顶栏服务器/搜索胶囊', (tester) async {
      await pumpShell(tester);
      expect(find.byKey(const ValueKey('desktopContentDock')), findsOneWidget);
      expect(find.byKey(const ValueKey('desktopToolsDock')), findsOneWidget);
      expect(find.byKey(const ValueKey('desktopRoomDock')), findsOneWidget);
      // 内容胶囊 3 项（首页/收藏/资源），工具胶囊 2 项（声网/设置）
      for (final l in ['首页', '收藏', '资源', '声网', '设置']) {
        expect(find.byKey(ValueKey('desktopCapsule_$l')), findsOneWidget,
            reason: '缺「$l」胶囊项');
      }
      // 房间胶囊 = 单个圆胶囊（点开已有房间面板），不是两个动作项
      expect(find.byKey(const ValueKey('desktopCapsule_房间')), findsOneWidget);
      expect(find.byKey(const ValueKey('desktopCapsule_开房间')), findsNothing);
      // 顶栏第二行：老形态服务器胶囊 + 裸搜索框
      expect(find.byType(ServerTitleDropdown), findsOneWidget);
      expect(find.byKey(const ValueKey('desktopSearchField')), findsOneWidget);
    });

    testWidgets('首页 hero 全宽出血 + 顶栏让出两行', (tester) async {
      await pumpShell(tester);
      final content = find.byKey(const ValueKey('shellContentArea'));
      expect(tester.getTopLeft(content).dx, 0,
          reason: '首页 hero 全宽（装饰图从胶囊下穿过）');
      expect(
          tester.getSize(content).width,
          1280,
          reason: '首页内容列全宽');
      // 786：首页轮播满屏出血——内容从 y=0 起，顶行/胶囊行浮在图上。
      expect(tester.getTopLeft(content).dy, 0);
    });

    testWidgets('非首页：双轨安全带、顶栏第二行与房间胶囊隐藏', (tester) async {
      await pumpShell(tester, index: 1);
      final content = find.byKey(const ValueKey('shellContentArea'));
      // 785：左右安全轨道已移除——非首页内容同样全宽。
      // 788：壳层内容列全宽（安全区只包各页 body，顶栏通栏）。
      expect(tester.getTopLeft(content).dx, 0);
      expect(tester.getSize(content).width, 1280,
          reason: '安全区下移到页面 body');
      expect(tester.getTopLeft(content).dy, DesktopShellLayout.topRowHeight,
          reason: '非首页只有一个顶行');
      expect(find.byType(ServerTitleDropdown), findsNothing,
          reason: '标题胶囊仅首页');
      expect(find.byKey(const ValueKey('desktopSearchField')), findsNothing,
          reason: '搜索框仅首页');
      expect(find.byKey(const ValueKey('desktopRoomDock')), findsNothing,
          reason: '房间胶囊仅首页');
      // 常驻胶囊仍在
      expect(find.byKey(const ValueKey('desktopContentDock')), findsOneWidget);
      expect(find.byKey(const ValueKey('desktopToolsDock')), findsOneWidget);
    });

    testWidgets('frameless=false（房间）：原样内容，不画浮动壳', (tester) async {
      WindowControls.frameless.value = false;
      await pumpShell(tester);
      expect(find.byKey(const ValueKey('probeContent')), findsOneWidget);
      expect(find.byKey(const ValueKey('desktopContentDock')), findsNothing);
      expect(find.byKey(const ValueKey('desktopToolsDock')), findsNothing);
      expect(find.byKey(const ValueKey('desktopRoomDock')), findsNothing);
    });
  });

  group('792 胶囊瘦身（只削厚度，长度不改）', () {
    test('源码常量：高 44 / 行 46 / 轨道 76 / dock 内容宽 36、项高 52', () {
      final src = File('lib/screens/shell/desktop_shell.dart').readAsStringSync();
      expect(src, contains('static const double capsuleHeight = 44'),
          reason: '顶栏胶囊 50 → 44');
      expect(src, contains('static const double capsuleRowHeight = 46'),
          reason: '胶囊行 52 → 46');
      expect(src, contains('static const double railWidth = 76'),
          reason: '安全轨道 84 → 76');
      expect(src, contains('static const double dockWidth = 36'),
          reason: 'dock 内容宽 44 → 36（厚度削）');
      expect(src, contains('static const double itemHeight = 52'),
          reason: 'dock 项高 52 不变（长度不改）');
      // 房间圆胶囊 52 → 44。
      expect(src, contains('width: 44,\n              height: 44,'),
          reason: '房间胶囊 44×44');
      // 搜索框内容宽 340 不变（长度不改）。
      expect(src, contains('width: 340,'), reason: '搜索胶囊长度不改');
      // 图标随厚度收窄：22 → 20。
      expect(src, contains('size: 20,'));
    });

    testWidgets('实物尺寸：房间 44×44、内容 dock 44×164、工具 dock 44×112',
        (tester) async {
      await pumpShell(tester);
      final room = tester.getSize(find.byKey(const ValueKey('desktopRoomDock')));
      expect(room, const Size(44, 44), reason: '房间圆胶囊 52 → 44');

      final contentDock =
          tester.getSize(find.byKey(const ValueKey('desktopContentDock')));
      expect(contentDock.width, 44, reason: '内容 dock 总宽 52 → 44');
      expect(contentDock.height, 164, reason: '长度不改：3 项 × 52 + 8 内距');

      final toolsDock =
          tester.getSize(find.byKey(const ValueKey('desktopToolsDock')));
      expect(toolsDock.width, 44, reason: '工具 dock 总宽 52 → 44');
      expect(toolsDock.height, 112, reason: '长度不改：2 项 × 52 + 8 内距');
    });

    testWidgets('实物尺寸：标题/搜索胶囊高 44、行高 46', (tester) async {
      await pumpShell(tester);
      final title = tester.getSize(find.byType(ServerTitleDropdown));
      expect(title.height, 44, reason: '标题胶囊 50 → 44');
      final search = tester.getSize(find.byType(DesktopSearchCapsule));
      expect(search.height, 44, reason: '搜索胶囊 50 → 44（与标题同高）');
      // 胶囊 = 内容 340 + 左右各 14 内距；长度由源码 340 内容宽守住。
      expect(search.width, 368, reason: '搜索长度不改（340 + 2×14）');
    });
  });

  group('784 胶囊导航接线', () {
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

  group('784 源码守卫', () {
    test('main_shell 桌面分支用新壳；旧侧边栏不再接入', () {
      final shell =
          File('lib/screens/shell/main_shell.dart').readAsStringSync();
      expect(shell, contains('DesktopShellLayout('));
      expect(shell, contains('content: scrollable'));
      final desktopBranch = shell.substring(shell.indexOf('if (isDesktop)'));
      expect(desktopBranch.substring(0, 600), isNot(contains('ShellDesktopLayout(')),
          reason: '旧左栏壳必须退出应用');
    });

    test('胶囊用旧 PNG 图标（NavIcons + 房间双形态）', () {
      final src = File('lib/screens/shell/desktop_shell.dart').readAsStringSync();
      expect(src, contains('NavIcons.outlines[0]'),
          reason: '内容胶囊 = 旧套件图标');
      expect(src, contains('NavIcons.selected[3]'),
          reason: '工具胶囊 = 旧套件图标');
      expect(src, contains('NavIcons.roomOutline'));
      expect(src, contains('NavIcons.roomSelected'));
      expect(src, contains('TintableIcon('), reason: '按主题色着色');
    });

    test('液态玻璃水滴：竖向 AnimatedGlassIndicator + 不写死 minimal', () {
      final src = File('lib/screens/shell/desktop_shell.dart').readAsStringSync();
      expect(src, contains('AnimatedGlassIndicator'));
      expect(src, contains('direction: Axis.vertical'));
      expect(src, contains('Curves.easeOutBack'));
      expect(src, isNot(contains('quality: lg.GlassQuality.minimal')),
          reason: '784：不再硬编码最低档（Windows 对齐手机 standard 真折射）');
      expect(src, contains('quality: lg.GlassQuality.premium'),
          reason: '请求包默认档，Skia 由引擎封顶 standard');
    });

    test('搜索胶囊：防抖 + 下拉建议 + 完整搜索页', () {
      final src = File('lib/screens/shell/desktop_shell.dart').readAsStringSync();
      expect(src, contains('Duration(milliseconds: 300)'));
      expect(src, contains('globalSearchProvider'));
      expect(src, contains('GlobalSearchScreen('));
      expect(src, contains('查看全部结果'));
    });

    test('785 滚动显隐 + 房间面板复用 + 搜索紧凑下拉（源码）', () {
      final src = File('lib/screens/shell/desktop_shell.dart').readAsStringSync();
      // 所有胶囊用手机同款 SlideHide（180ms 滑出 / 220ms 弹入）。
      expect(src, contains('SlideHide('));
      expect(src, contains('hideOffset: const Offset(0, -1.2)'));
      expect(src, contains('hideOffset: const Offset(-2, 0)'));
      expect(src, contains('hideOffset: const Offset(2, 0)'));
      // 786：胶囊常驻（滚动不再收起）——收起只由 push 覆盖触发。
      expect(src, contains('ShellPushObserver'));
      expect(src, isNot(contains('ScrollEndNotification')));
      // 786：首页顶部内缩 0（轮播顶到窗口最沿）。
      expect(src, contains('isHome ? 0.0 : DesktopShellLayout.topRowHeight'));
      // 房间面板复用既有静态入口。
      expect(src, contains('RoomMenuButton.showRoomCard('));
      expect(src, contains('NavIcons.roomSelected'));
      // 搜索：自绘图标 + 紧凑 4 条下拉。
      expect(src, contains('ComponentIcons.search'));
      expect(src, contains('results.take(4)'));
      expect(src, isNot(contains('width: 380')));
      // 786：安全轨道已恢复（胶囊常驻，内容行避让）。
      expect(src, contains('railWidth'));
    });

    test('房间双形态图标资产在仓（512×512 透明 PNG）', () {
      for (final p in [NavIcons.roomOutline, NavIcons.roomSelected]) {
        final f = File(p);
        expect(f.existsSync(), isTrue, reason: '缺资产 $p');
        final d = f.readAsBytesSync();
        expect(d.length, greaterThan(1000), reason: '$p 不应为空');
        // PNG IHDR: width/height 在 16..24
        final w = (d[16] << 24) | (d[17] << 16) | (d[18] << 8) | d[19];
        final h = (d[20] << 24) | (d[21] << 16) | (d[22] << 8) | d[23];
        expect(w, 512, reason: '$p 宽');
        expect(h, 512, reason: '$p 高');
      }
    });
  });
}