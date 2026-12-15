import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/widgets/artwork_ambient_background.dart';
import 'package:himi_syncwatch/core/router.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/tv_sync_provider.dart';
import 'package:himi_syncwatch/screens/agora/agora_config_screen.dart';
import 'package:himi_syncwatch/screens/home/home_screen.dart';
import 'package:himi_syncwatch/screens/shell/main_shell.dart';
import 'package:himi_syncwatch/widgets/slide_hide.dart';
import 'package:himi_syncwatch/screens/servers/server_manager_screen.dart';
import 'package:himi_syncwatch/screens/shell/shell_nav_bar.dart';
import 'package:himi_syncwatch/screens/shell/shell_side_drawer.dart';
import 'package:himi_syncwatch/screens/shell/desktop_shell.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/screens/shell/tv_top_nav_bar.dart';
import 'package:himi_syncwatch/widgets/tv/tv_app_bar_icon_button.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../helpers/test_fakes.dart';
import '../helpers/tintable_finder.dart';

/// 捕获 SystemChannels.platform 调用（断言 SystemNavigator.pop 是否触发）。
List<MethodCall> _mockPlatform(WidgetTester tester) {
  final calls = <MethodCall>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      calls.add(call);
      return null;
    },
  );
  addTearDown(() => tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));
  return calls;
}

bool _exited(List<MethodCall> calls) =>
    calls.any((c) => c.method == 'SystemNavigator.pop');

Future<void> pumpApp(
  WidgetTester tester,
  Size size, {
  AppSettings settings = const AppSettings(),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  late GoRouter router;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => FakeSettingsNotifier(settings)),
        embyAuthServiceProvider.overrideWith((ref) => FakeEmbyAuthService()),
        embyServiceProvider.overrideWith((ref) => FakeEmbyService()),
        tvDiscoveryProvider.overrideWith((ref) => FakeTvDiscoveryNotifier()),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          router = ref.watch(appRouterProvider);
          // 与生产（core/app.dart）一致：提供 GlassBackgroundSource 所需的采样键
          return lg.LiquidGlassScope(
            child: MaterialApp.router(
              routerConfig: router,
              // 698 N47：全局背景四合一层（同生产 app builder）。
              builder: (context, child) => Stack(
                fit: StackFit.passthrough,
                children: [
                  Positioned.fill(
                    child: KeyedSubtree(
                      key: const ValueKey('shellBackground'),
                      child: const ArtworkAmbientBackground(),
                    ),
                  ),
                  child ?? const SizedBox.shrink(),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
  // 手动推进帧：首页含循环 shimmer 动画，pumpAndSettle 会超时
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

double contentWidth(WidgetTester tester) {
  final box = tester.renderObject<RenderBox>(
    find.byKey(const ValueKey('shellContentArea')),
  );
  return box.size.width;
}

/// 底部胶囊导航当前不透明度（1=显示，0=滑到底隐藏）。
double navOpacity(WidgetTester tester) {
  // 703e A3：滑入滑出显隐（SlideHide）——1 = 显示，0 = 隐藏。
  final slide = tester.widget<SlideHide>(
    find.byKey(const ValueKey('shellNavVisibility')),
  );
  return slide.visible ? 1.0 : 0.0;
}

void main() {
  testWidgets('桌面沉浸式壳：三组悬浮胶囊 + 双轨安全带（v8）', (tester) async {
    MainShell.debugIsDesktopPlatformOverride = true;
    addTearDown(() => MainShell.debugIsDesktopPlatformOverride = null);
    WindowControls.supportedOverride = () => true;
    WindowControls.frameless.value = true;
    addTearDown(() {
      WindowControls.supportedOverride = null;
      WindowControls.frameless.value = false;
    });
    await pumpApp(tester, const Size(1280, 720));

    // 无底部胶囊导航、无侧边栏把手（旧左栏整体退场）
    expect(find.byKey(const ValueKey('shellNavBarPadding')), findsNothing);
    expect(find.byKey(const ValueKey('drawerToggle')), findsNothing);

    // 三组悬浮胶囊在位
    expect(find.byKey(const ValueKey('desktopContentDock')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktopRoomDock')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktopToolsDock')), findsOneWidget);
    for (final l in ['首页', '收藏', '资源', '声网', '设置', '房间']) {
      expect(find.byKey(ValueKey('desktopCapsule_$l')), findsOneWidget,
          reason: '缺「$l」胶囊项');
    }

    // 786/787：首页 hero 全宽出血（首页各行自加安全带）。
    expect(contentWidth(tester), 1280, reason: '首页内容列全宽');

    // 底层背景仍全宽
    final bg = tester.renderObject<RenderBox>(
      find.byKey(const ValueKey('shellBackground')),
    );
    expect(bg.size.width, 1280);
  });

  testWidgets('点工具胶囊切分支，三组胶囊常驻（v8）', (tester) async {
    MainShell.debugIsDesktopPlatformOverride = true;
    addTearDown(() => MainShell.debugIsDesktopPlatformOverride = null);
    WindowControls.supportedOverride = () => true;
    WindowControls.frameless.value = true;
    addTearDown(() {
      WindowControls.supportedOverride = null;
      WindowControls.frameless.value = false;
    });
    await pumpApp(tester, const Size(1280, 720));

    await tester.tap(find.byKey(const ValueKey('desktopCapsule_设置')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 已切到设置分支，胶囊仍在（无需展开/收起概念）
    expect(find.byKey(const ValueKey('settingsPage')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktopContentDock')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktopToolsDock')), findsOneWidget);
    // 787：胶囊可见的非首页（设置页）内容让出安全轨道。
    expect(contentWidth(tester), 1280 - 2 * DesktopShellLayout.railWidth,
        reason: '胶囊可见 → 内容进安全区');
  });

  testWidgets('手机宽度保持底部胶囊导航且无汉堡无抽屉', (tester) async {
    await pumpApp(tester, const Size(390, 844));

    expect(find.byKey(const ValueKey('shellNavBarPadding')), findsOneWidget);
    expect(find.byKey(const ValueKey('drawerToggle')), findsNothing);
    expect(find.byKey(const ValueKey('shellContentArea')), findsNothing);
    // 702：①款照搬 example——壳层整宽、只垫安全区；bar 自带 21/20 悬浮
    // 留白（水滴的表演空间），platter 仍距屏底约 20，不贴屏底。
    final padding = tester
        .widget<Padding>(find.byKey(const ValueKey('shellNavBarPadding')));
    expect(padding.padding, EdgeInsets.zero, reason: '①款整宽，留白由 bar 自带');
    final barHeight = tester
        .getSize(find.descendant(
          of: find.byType(ShellNavBar),
          matching: find.byType(lg.GlassTabBar),
        ))
        .height;
    expect(barHeight, moreOrLessEquals(102, epsilon: 1),
        reason: 'bar 自带 62+2×20 悬浮留白（example 默认几何）');
  });

  testWidgets('手机：②③款壳层边距保持 18+bottomGap（702 只迁就①款）',
      (tester) async {
    await pumpApp(tester, const Size(390, 844),
        settings: const AppSettings(navBarStyle: 'squircle'));

    final padding = tester
        .widget<Padding>(find.byKey(const ValueKey('shellNavBarPadding')));
    expect(padding.padding, const EdgeInsets.fromLTRB(18, 0, 18, 20),
        reason: '③款观感不动：18 边距 + 胶囊上移 20');
  });

  testWidgets('手机：进入子页导航自动隐藏，返回设置首页恢复（v1.1.243）',
      (tester) async {
    await pumpApp(tester, const Size(390, 844));

    // 进入设置分支
    await tester.tap(find.descendant(
      of: find.byType(ShellNavBar),
      matching: find.text('设置'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('settingsPage')), findsOneWidget);
    expect(navOpacity(tester), 1);

    // 进入「外观」子页 → 导航应自动隐藏（push 非根路由）
    await tester.tap(find.byKey(const ValueKey('settingsCategoryAppearance')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('settingsSubPageList')), findsOneWidget);
    expect(navOpacity(tester), 0, reason: 'push 子页自动隐藏底部导航');

    // 返回设置首页（分支根路由）→ 导航恢复
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('settingsPage')), findsOneWidget);
    expect(navOpacity(tester), 1, reason: '返回分支根路由应恢复底部导航');
  });

  testWidgets('桌面：切 tab 时源分支退回其首页，回来时在首页（v1.1.243）',
      (tester) async {
    // 桌面宽度：胶囊导航在子页/表单态仍可点（手机底部导航此时已隐藏）
    MainShell.debugIsDesktopPlatformOverride = true;
    addTearDown(() => MainShell.debugIsDesktopPlatformOverride = null);
    WindowControls.supportedOverride = () => true;
    WindowControls.frameless.value = true;
    addTearDown(() {
      WindowControls.supportedOverride = null;
      WindowControls.frameless.value = false;
    });
    await pumpApp(tester, const Size(1280, 720));

    // 设置 → 外观子页
    await tester.tap(find.byKey(const ValueKey('desktopCapsule_设置')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('settingsPage')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settingsCategoryAppearance')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('settingsSubPageList')), findsOneWidget);

    // 787：设置子页上胶囊按用户要求收起（与手机端子页隐藏底部导航同语义）——
    // 先返回设置首页（胶囊恢复），再切 tab。
    expect(find.byType(TvBackButton), findsOneWidget);
    await tester.tap(find.byType(TvBackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settingsPage')), findsOneWidget);

    // 胶囊切到资源（源分支设置的子页应被弹回首页）
    await tester.tap(find.byKey(const ValueKey('desktopCapsule_资源')));
    await tester.pump();
    // 773：设置子页并入主题转场（默认 builder 450ms 量级）——pop 出树
    // 用 pumpAndSettle 等真实完成（语义断言与转场时长解耦）。
    await tester.pumpAndSettle();
    expect(find.byType(ServerManagerScreen), findsOneWidget);

    // 切回设置 → 应落在设置首页（子页已丢弃）
    await tester.tap(find.byKey(const ValueKey('desktopCapsule_设置')));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settingsPage')), findsOneWidget,
        reason: '下次切到设置应在其首页');
    expect(find.byKey(const ValueKey('settingsSubPageList')), findsNothing);
  });

  group('navBottomGap（胶囊底距上移 v1.1.84）', () {
    test('无安全区 / 手势条（<40）：统一 20', () {
      expect(MainShell.navBottomGap(0), 20, reason: '原 4，两轮上移');
      expect(MainShell.navBottomGap(34), 20, reason: '原 6，两轮上移');
    });

    test('三键虚拟按键（≥40）：紧贴其上沿 +12', () {
      expect(MainShell.navBottomGap(40), 52, reason: '原 +2，上移 10');
      expect(MainShell.navBottomGap(80), 92);
    });
  });

  testWidgets('TV 模式隐藏声网分支：停在声网页时自动回首页', (tester) async {
    // 非 TV 进入声网分支（currentIndex==2），再打开 TV 模式
    await pumpApp(tester, const Size(390, 844));
    await tester.tap(find.text('声网'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(AgoraConfigScreen), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MainShell)),
    );
    container.read(settingsProvider.notifier).update(tvMode: true);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 顶栏接管 + 声网页不可达，兜底回首页
    expect(find.byType(TvTopNavBar), findsOneWidget);
    expect(find.byType(AgoraConfigScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('TV 模式窄宽度（<1000）用顶部横排导航，无底部胶囊无桌面把手', (tester) async {
    // 模拟高 DPI 盒子：逻辑宽度 960 < 1000，未特判会落入底部胶囊
    await pumpApp(
      tester,
      const Size(960, 540),
      settings: const AppSettings(tvMode: true),
    );
    await tester.pump();

    expect(find.byType(TvTopNavBar), findsOneWidget);
    expect(find.byKey(const ValueKey('shellNavBarPadding')), findsNothing);
    expect(find.byKey(const ValueKey('drawerToggle')), findsNothing);
    expect(
      find.descendant(
          of: find.byType(TvTopNavBar), matching: find.text('HIMI')),
      findsOneWidget,
    );
    // 首页并入标题：顶栏不再有「首页」导航项；TV 取消房间模式，
    // 顶栏也不再渲染房间入口
    expect(
      find.descendant(of: find.byType(TvTopNavBar), matching: find.text('首页')),
      findsNothing,
    );
    expect(
      find.descendant(
          of: find.byType(TvTopNavBar),
          matching: find.byIcon(Icons.meeting_room_outlined)),
      findsNothing,
    );

    // 点顶部导航切分支（纯图标导航项按图标定位）
    await tester.tap(findTintableIcon(kShellNavIcons[4]).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('settingsPage')), findsOneWidget);
  });

  testWidgets('TV 模式宽宽度（≥1000）同样用顶部导航，覆盖桌面抽屉', (tester) async {
    await pumpApp(
      tester,
      const Size(1280, 720),
      settings: const AppSettings(tvMode: true),
    );
    await tester.pump();

    expect(find.byType(TvTopNavBar), findsOneWidget);
    expect(find.byKey(const ValueKey('drawerToggle')), findsNothing);
    expect(find.byKey(const ValueKey('shellNavBarPadding')), findsNothing);
    expect(find.byKey(const ValueKey('shellContentArea')), findsNothing);
  });

  testWidgets('TV：设置标签按返回 → 回首页，不退出', (tester) async {
    final calls = _mockPlatform(tester);
    await pumpApp(
      tester,
      const Size(720, 480),
      settings: const AppSettings(tvMode: true),
    );
    await tester.pump();

    await tester.tap(findTintableIcon(kShellNavIcons[4]).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.byKey(const ValueKey('settingsPage')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('settingsPage')), findsNothing);
    expect(_exited(calls), isFalse, reason: '回首页不退出');
    expect(find.text('再按一次返回退出应用'), findsNothing, reason: '非首页静默回首页，不弹提示');
  });

  testWidgets('TV：首页首按返回仅提示，窗口内再按才退出到桌面', (tester) async {
    final calls = _mockPlatform(tester);
    await pumpApp(
      tester,
      const Size(720, 480),
      settings: const AppSettings(tvMode: true),
    );
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();

    expect(find.text('再按一次返回退出应用'), findsOneWidget);
    expect(_exited(calls), isFalse, reason: '首按不退出');

    await tester.binding.handlePopRoute();
    await tester.pump();

    expect(_exited(calls), isTrue, reason: '窗口内第二按退出到桌面');
  });

  testWidgets('非 TV：首页根页返回 → 直接退桌面（无提示）', (tester) async {
    final calls = _mockPlatform(tester);
    await pumpApp(tester, const Size(390, 844));
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();

    expect(_exited(calls), isTrue, reason: '首页根页直接退出');
    expect(find.text('再按一次返回退出应用'), findsNothing);
  });

  testWidgets('非 TV：收藏 tab 根页返回 → 回首页，不退桌面', (tester) async {
    final calls = _mockPlatform(tester);
    await pumpApp(tester, const Size(390, 844));
    await tester.pump();

    // 切到收藏 tab
    await tester.tap(find.byKey(const ValueKey('shellNavBarPadding')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // 底部胶囊 5 个图标，收藏是第 2 个
    final navIcons = find.descendant(
      of: find.byKey(const ValueKey('shellNavBarPadding')),
      matching: findTintableIcon(kShellNavIcons[1]).last,
    );
    await tester.tap(navIcons);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 系统返回 → 回首页，不退桌面
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(HomeScreen), findsOneWidget, reason: '回首页');
    expect(_exited(calls), isFalse, reason: '不退桌面');
  });

  testWidgets('非 TV：设置 tab 根页返回 → 回首页，不退桌面', (tester) async {
    final calls = _mockPlatform(tester);
    await pumpApp(tester, const Size(390, 844));
    await tester.pump();

    // 切到设置 tab
    final navIcons = find.descendant(
      of: find.byKey(const ValueKey('shellNavBarPadding')),
      matching: findTintableIcon(kShellNavIcons[4]).last,
    );
    await tester.tap(navIcons);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('settingsPage')), findsOneWidget);

    // 系统返回 → 回首页，不退桌面
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(HomeScreen), findsOneWidget, reason: '回首页');
    expect(_exited(calls), isFalse, reason: '不退桌面');
  });

  testWidgets('非 TV：设置子页返回 → 弹子页回设置 tab，不退桌面', (tester) async {
    final calls = _mockPlatform(tester);
    await pumpApp(tester, const Size(390, 844));
    await tester.pump();

    // 切到设置 tab
    final navIcons = find.descendant(
      of: find.byKey(const ValueKey('shellNavBarPadding')),
      matching: findTintableIcon(kShellNavIcons[4]).last,
    );
    await tester.tap(navIcons);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 进入外观子页
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('appearanceSettingsPage')), findsOneWidget);

    // 系统返回 → 弹子页，回到设置 tab 根页
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settingsPage')), findsOneWidget,
        reason: '回设置 tab 根页');
    expect(find.byKey(const ValueKey('appearanceSettingsPage')), findsNothing,
        reason: '子页已弹出');
    expect(_exited(calls), isFalse, reason: '不退桌面');
  });
}
