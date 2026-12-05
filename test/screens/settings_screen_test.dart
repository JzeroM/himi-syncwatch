import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/top_bar_clock_format.dart';
import 'package:himi_syncwatch/providers/cache_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/appearance_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/cache_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/player_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/intro_outro_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/engine_config_screen.dart';
import 'package:himi_syncwatch/screens/settings/engine_detail_screen.dart';
import 'package:himi_syncwatch/services/player/player_adapter.dart';
import 'package:himi_syncwatch/screens/settings/general_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/tmdb_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/qr_config_screen.dart';
import 'package:himi_syncwatch/screens/settings/experimental_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/about_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';
import 'package:himi_syncwatch/widgets/glass/glass_controls.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/widgets/tv/tv_remote_shell.dart';

import '../helpers/cache_fakes.dart';
import '../helpers/test_fakes.dart';

/// 最小 GoRouter：仅含设置主页 + 四个分类子页（测试环境不需要完整路由表）。
GoRouter _testRouter() => GoRouter(
      initialLocation: '/settings',
      routes: [
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsScreen(),
          routes: [
            GoRoute(
              path: 'appearance',
              builder: (context, state) => const AppearanceSettingsScreen(),
            ),
            GoRoute(
              path: 'player',
              builder: (context, state) => const PlayerSettingsScreen(),
              routes: [
                GoRoute(
                  path: 'engine-config',
                  builder: (context, state) => const EngineConfigScreen(),
                  routes: [
                    // 697：TV 引擎板块 → 独立子页
                    GoRoute(
                      path: ':engineId',
                      builder: (context, state) => EngineDetailScreen(
                        engine: PlayerEngine.fromId(
                          state.pathParameters['engineId'],
                        ),
                      ),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'intro-outro',
                  builder: (context, state) => const IntroOutroSettingsScreen(),
                ),
              ],
            ),
            // 690：数据页（缓存管理）
            GoRoute(
              path: 'data',
              builder: (context, state) => const CacheSettingsScreen(),
            ),
            GoRoute(
              path: 'general',
              builder: (context, state) => const GeneralSettingsScreen(),
              routes: [
                GoRoute(
                  path: 'cache',
                  builder: (context, state) => const CacheSettingsScreen(),
                ),
                GoRoute(
                  path: 'tmdb',
                  builder: (context, state) => const TmdbSettingsScreen(),
                  routes: [
                    GoRoute(
                      path: 'qr',
                      builder: (context, state) =>
                          const QrConfigScreen(mode: 'tmdb'),
                    ),
                  ],
                ),
              ],
            ),
            GoRoute(
              path: 'experimental',
              builder: (context, state) => const ExperimentalSettingsScreen(),
            ),
            GoRoute(
              path: 'about',
              builder: (context, state) => const AboutSettingsScreen(),
            ),
          ],
        ),
      ],
    );

/// 挂载设置主页；[category] 非空时自动点进对应分类子页（外观/播放器/通用/实验性）。
Future<ProviderContainer> _pumpScreen(
  WidgetTester tester, {
  AppSettings initial = const AppSettings(),
  bool remote = false,
  String? category,
}) async {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith((ref) => FakeSettingsNotifier(initial)),
      appCacheServiceProvider.overrideWithValue(
        FakeAppCacheService(cacheSnapshot()),
      ),
    ],
  );
  addTearDown(container.dispose);

  final router = _testRouter();
  addTearDown(router.dispose);
  final Widget page = MaterialApp.router(routerConfig: router);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: remote ? TvRemoteShell(child: page) : page,
    ),
  );
  await tester.pumpAndSettle();
  if (category != null) {
    await tester.tap(find.text(category));
    await tester.pumpAndSettle();
  }
  return container;
}

/// 挂载设置主页并导航到 MDK 引擎设置子页（解码/音视频输出等已移入）。
/// 打开「播放器配置」子页。
///
/// 【681】引擎收敛后，**MDK 子页只存在于安卓 TV**（手机只 MPV、
/// 鸿蒙/Windows 只 MPV、iOS 只 Erika）。因此默认按 TV 模式打开，
/// 保证 MDK 专属选项（音频后端 / 段缓存 / 网络流缓冲）可测。
/// 进入引擎设置（697：TV 模式下引擎改为纵向板块 → 需先点板块进子页）。
///
/// ## 697 变更
///
/// TV 模式的「播放器配置」不再是分段胶囊 + 内嵌内容，而是**纵向引擎板块**，
/// 点板块跳独立子页。因此测试必须多一步「点板块」。
///
/// 非 TV 平台仍是 TabBar + 内嵌内容，行为不变。
Future<ProviderContainer> _pumpMdkSettings(
  WidgetTester tester, {
  AppSettings initial = const AppSettings(),
  bool remote = false,
  bool tvMode = true,
}) async {
  final container = await _pumpScreen(
    tester,
    initial: initial.copyWith(tvMode: tvMode),
    remote: remote,
    category: '播放器',
  );
  await tester.tap(find.text('播放器配置'));
  await tester.pumpAndSettle();

  // 697：TV 多引擎时先点第一个引擎板块进子页
  if (tvMode) {
    final board = find.byKey(const ValueKey('engineBoardList'));
    if (board.evaluate().isNotEmpty) {
      final firstBoard = find
          .descendant(
            of: board,
            matching: find.byWidgetPredicate(
              (w) => w.key is ValueKey<String> &&
                  (w.key! as ValueKey<String>).value.startsWith('engineBoard_'),
            ),
          )
          .first;
      await tester.tap(firstBoard);
      await tester.pumpAndSettle();
    }
  }
  return container;
}

/// 分类子页的滚动容器（设置主页 ListView 仍在树上，需精确定位子页列表）。
///
/// 【681】引擎收敛后各平台可用引擎不同：
/// - 安卓手机 / 鸿蒙 / Windows → 只有 MPV（`engineTab_mpv`）
/// - 安卓 TV → MDK / Erika / MPV
/// - iOS → 只有 Erika（`engineTab_erika`）
/// 因此不能再写死 `engineTab_mdk`，要按平台取第一个存在的 tab。
///
/// 【697】TV 模式进入引擎子页后没有 `engineTab_*`（子页直接铺设置项），
/// 回退到子页列表 `settingsSubPageList`。
Finder _subScrollable() {
  for (final id in ['mdk', 'mpv', 'erika']) {
    final tab = find.byKey(ValueKey('engineTab_$id'));
    if (tab.evaluate().isNotEmpty) {
      return find.descendant(of: tab, matching: find.byType(Scrollable));
    }
  }
  return find.descendant(
    of: find.byKey(const ValueKey('settingsSubPageList')),
    matching: find.byType(Scrollable),
  );
}

Finder _glassSwitch(WidgetTester tester) {
  // 690：分组玻璃卡片后 `find.ancestor` 可能命中多层容器，直接按
  // 标题文本定位到**唯一**那个开关。
  // 701：统一行规格后行是 `SettingsRow`（玻璃开关在其 trailing 内），
  // 开关本体仍是语义 `Switch`（GlassSwitch 内部）。
  return find.descendant(
    of: find.widgetWithText(SettingsRow, '液态玻璃'),
    matching: find.byType(Switch),
  );
}

/// 701 控件玻璃化适配：滑杆本体是 `GlassSlider`（内部保留语义 `Slider`），
/// 取 GlassSlider 直接读写其 `value/max/divisions/onChanged`。
void main() {
  /// 滚到目标文本并回滚一段：滚动停点常把目标顶到视口最上沿
  /// （y≈0，被透明 AppBar 遮挡，tap/drag 必 miss）。
  Future<void> _scrollToText(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: _subScrollable(),
    );
    // 690：分组玻璃卡片后布局更紧凑，`scrollUntilVisible` 可能把目标
    // 贴到视口边缘（被 AppBar 玻璃背板遮住 / 滚出屏外）→ tap 命中不到。
    // 用 `ensureVisible` + 精确居中，避免手工 drag 的过冲。
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    // 目标若贴在顶边（被 AppBar 遮），向下轻推 80px 让它进入可点区域
    final box = tester.getRect(find.text(text));
    if (box.top < 120) {
      await tester.drag(_subScrollable(), const Offset(0, 80));
      await tester.pumpAndSettle();
    }
  }

  Future<void> _scrollToGlass(WidgetTester tester) =>
      _scrollToText(tester, '液态玻璃');

  testWidgets('设置主页展示五个分类入口', (tester) async {
    await _pumpScreen(tester);
    for (final label in const ['外观', '播放器', '通用', '实验性', '关于']) {
      expect(find.text(label), findsOneWidget, reason: '$label 分类入口缺失');
    }
    expect(find.byKey(const ValueKey('settingsCategoryAppearance')),
        findsOneWidget);
    expect(
        find.byKey(const ValueKey('settingsCategoryPlayer')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('settingsCategoryGeneral')), findsOneWidget);
    expect(find.byKey(const ValueKey('settingsCategoryExperimental')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('settingsCategoryAbout')), findsOneWidget);
  });

  testWidgets('点关于入口进入关于页并展示版本信息', (tester) async {
    await _pumpScreen(tester);
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('关于'), 200,
        scrollable: scrollable);
    await tester.drag(scrollable, const Offset(0, 120));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关于'));
    await tester.pumpAndSettle();

    expect(find.byType(AboutSettingsScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('aboutSettingsPage')), findsOneWidget);
    expect(find.text('HIMI 私密同步观影'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
  });

  testWidgets('点分类入口进入对应子页', (tester) async {
    await _pumpScreen(tester);
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    expect(find.byType(AppearanceSettingsScreen), findsOneWidget);
    expect(
        find.byKey(const ValueKey('appearanceSettingsPage')), findsOneWidget);
  });

  testWidgets('外观子页展示液态玻璃开关（默认开）', (tester) async {
    final container = await _pumpScreen(tester, category: '外观');
    await _scrollToGlass(tester);

    expect(find.text('液态玻璃'), findsOneWidget);
    expect(
      find.text('液态折射与动态高光；关闭后顶栏保留轻量磨砂，其余面板降级为纯色以提升流畅度'),
      findsOneWidget,
    );
    expect(container.read(settingsProvider).glassUi, isTrue);
    expect(tester.widget<Switch>(_glassSwitch(tester)).value, isTrue);
  });

  testWidgets('切换开关后 glassUi 变为 false', (tester) async {
    final container = await _pumpScreen(tester, category: '外观');
    await _scrollToGlass(tester);

    // 690：分组玻璃卡片后 Switch 可能贴边/被 AppBar 遮，`tap` 坐标不可靠。
    // 直接触发 `onChanged`（等价用户拨动开关，且不依赖布局位置）。
    tester.widget<Switch>(_glassSwitch(tester)).onChanged!(false);
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).glassUi, isFalse);
  });

  testWidgets('再次切换恢复开启', (tester) async {
    final container = await _pumpScreen(tester,
        initial: const AppSettings(glassUi: false), category: '外观');
    await _scrollToGlass(tester);

    expect(tester.widget<Switch>(_glassSwitch(tester)).value, isFalse);

    tester.widget<Switch>(_glassSwitch(tester)).onChanged!(true);
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).glassUi, isTrue);
  });

  testWidgets('通用子页：TV 模式开关默认关，切换后 tvMode 为 true', (tester) async {
    // 642：TV 模式开关仅安卓可见；测试跑在 Linux 上需显式打开覆盖。
    GeneralSettingsScreen.debugPlatformIsAndroidOverride = true;
    addTearDown(() => GeneralSettingsScreen.debugPlatformIsAndroidOverride = null);
    final container = await _pumpScreen(tester, category: '通用');
    await tester.scrollUntilVisible(
      find.text('TV 模式'),
      250,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();

    expect(find.text('TV 模式'), findsOneWidget);
    expect(container.read(settingsProvider).tvMode, isFalse);

    final tvSwitch = find.descendant(
      of: find.ancestor(
        of: find.text('TV 模式'),
        matching: find.byType(SettingsRow),
      ),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(tvSwitch).value, isFalse);

    await tester.tap(tvSwitch);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).tvMode, isTrue);
  });

  testWidgets('通用子页：同步到 TV 开关默认开，切换后 tvSyncEnabled 为 false', (tester) async {
    final container = await _pumpScreen(tester, category: '通用');
    await tester.scrollUntilVisible(
      find.text('同步到 TV'),
      250,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();

    expect(find.text('同步到 TV'), findsOneWidget);
    expect(container.read(settingsProvider).tvSyncEnabled, isTrue,
        reason: '默认开启（升级后行为不变）');

    final syncSwitch = find.descendant(
      of: find.ancestor(
        of: find.text('同步到 TV'),
        matching: find.byType(SettingsRow),
      ),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(syncSwitch).value, isTrue);

    await tester.tap(syncSwitch);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).tvSyncEnabled, isFalse);
    final notifier =
        container.read(settingsProvider.notifier) as FakeSettingsNotifier;
    expect(notifier.persistCount, greaterThan(0), reason: '切换应触发落盘');
  });

  testWidgets('通用子页：同步到 TV 开关初始为关时可重新打开', (tester) async {
    final container = await _pumpScreen(tester,
        initial: const AppSettings(tvSyncEnabled: false), category: '通用');
    await tester.scrollUntilVisible(
      find.text('同步到 TV'),
      250,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();

    final syncSwitch = find.descendant(
      of: find.ancestor(
        of: find.text('同步到 TV'),
        matching: find.byType(SettingsRow),
      ),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(syncSwitch).value, isFalse);

    await tester.tap(syncSwitch);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).tvSyncEnabled, isTrue);
  });

  testWidgets('通用子页：TV 模式开启时不显示同步到 TV 开关', (tester) async {
    // 642：TV 模式开关仅安卓可见。
    GeneralSettingsScreen.debugPlatformIsAndroidOverride = true;
    addTearDown(() => GeneralSettingsScreen.debugPlatformIsAndroidOverride = null);
    await _pumpScreen(tester,
        initial: const AppSettings(tvMode: true), category: '通用');
    await tester.scrollUntilVisible(
      find.text('TV 模式'),
      250,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();

    expect(find.text('TV 模式'), findsOneWidget);
    expect(find.text('同步到 TV'), findsNothing, reason: 'TV 是被推送方，无需此开关');
  });

  testWidgets('通用子页：非 TV 隐藏顶栏时间设置', (tester) async {
    // 697：导出日志已迁到「实验性」，改用「Trakt 同步」作滚动锚点。
    await _pumpScreen(tester, category: '通用');
    await tester.scrollUntilVisible(
      find.text('Trakt 同步'),
      250,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('topBarClockSetting')), findsNothing);
    expect(find.text('顶栏时间'), findsNothing);
  });

  testWidgets('通用子页不再包含导出运行日志（697 迁到实验性）', (tester) async {
    await _pumpScreen(tester, category: '通用');
    await tester.pumpAndSettle();

    expect(find.text('导出运行日志'), findsNothing);
    expect(find.text('诊断'), findsNothing, reason: '诊断分组整组迁走');
  });

  testWidgets('通用子页 TV：顶栏时间默认关闭，弹层切到 24 小时制并落盘', (tester) async {
    final container = await _pumpScreen(
      tester,
      initial: const AppSettings(tvMode: true),
      category: '通用',
    );
    await _scrollToText(tester, '顶栏时间');

    expect(find.text('顶栏时间'), findsOneWidget);
    expect(
      container.read(settingsProvider).topBarClockFormat,
      TopBarClockFormat.off,
    );
    expect(find.byType(DropdownButton<String>), findsNothing,
        reason: 'TV 模式走弹层');

    await tester.tap(find.text('顶栏时间'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settingOption_24h')), findsOneWidget);
    await tester.tap(find.byKey(const Key('settingOption_24h')));
    await tester.pumpAndSettle();

    expect(
      container.read(settingsProvider).topBarClockFormat,
      TopBarClockFormat.twentyFourHour,
    );
    final notifier =
        container.read(settingsProvider.notifier) as FakeSettingsNotifier;
    expect(notifier.persistCount, greaterThan(0), reason: '切换应触发落盘');
  });

  testWidgets('690：缓存管理已迁到「数据」分类（通用页不再有入口）', (tester) async {
    // 通用页：不再有缓存入口
    await _pumpScreen(tester, category: '通用');
    expect(find.byKey(const ValueKey('cacheSettingsEntry')), findsNothing);

    // 主页有「数据」分类卡片
    await _pumpScreen(tester);
    expect(find.byKey(const ValueKey('settingsCategoryData')), findsOneWidget);

    // 点进去是数据页（复用 cacheSettingsPage key）
    await tester.tap(find.byKey(const ValueKey('settingsCategoryData')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cacheSettingsPage')), findsOneWidget);
    expect(find.text('数据'), findsWidgets);
  });

  testWidgets('播放器子页：显示网速开关默认开，切换写入 settings', (tester) async {
    final container = await _pumpScreen(tester, category: '播放器');
    await tester.scrollUntilVisible(
      find.text('显示网速'),
      250,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();

    expect(find.text('显示网速'), findsOneWidget);
    expect(container.read(settingsProvider).showNetworkSpeed, isTrue);

    final speedSwitch = find.descendant(
      of: find.ancestor(
        of: find.text('显示网速'),
        matching: find.byType(SettingsRow),
      ),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(speedSwitch).value, isTrue, reason: '默认开');

    await tester.tap(speedSwitch);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).showNetworkSpeed, isFalse);

    await tester.tap(speedSwitch);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).showNetworkSpeed, isTrue);
  });

  testWidgets('播放器子页：进入片头片尾配置并切换总开关/自动跳过', (tester) async {
    final container = await _pumpScreen(tester, category: '播放器');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('introOutroConfigEntry')),
      200,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('skipIntroOutroSwitch')),
      findsNothing,
      reason: '总开关已移入子页',
    );

    await tester.tap(find.byKey(const ValueKey('introOutroConfigEntry')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('introOutroSettingsPage')),
      findsOneWidget,
    );

    expect(container.read(settingsProvider).skipIntroOutroEnabled, isFalse);
    expect(
      container.read(settingsProvider).autoSkipIntroOutroEnabled,
      isFalse,
    );

    final skipSwitch = find.descendant(
      of: find.byKey(const ValueKey('skipIntroOutroSwitch')),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(skipSwitch).value, isFalse);
    await tester.tap(skipSwitch);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).skipIntroOutroEnabled, isTrue);

    final autoSwitch = find.descendant(
      of: find.byKey(const ValueKey('autoSkipIntroOutroSwitch')),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(autoSwitch).value, isFalse);
    await tester.tap(autoSwitch);
    await tester.pumpAndSettle();
    expect(
      container.read(settingsProvider).autoSkipIntroOutroEnabled,
      isTrue,
    );

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('introOutroUsageSection')),
      200,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('使用说明'), findsOneWidget);
    expect(find.textContaining('手动设置片头片尾'), findsOneWidget);
    expect(find.textContaining('自动跳过开启后'), findsOneWidget);
  });

  testWidgets('TV 遥控器：进入片头片尾配置并切换两个开关', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = await _pumpScreen(
      tester,
      initial: const AppSettings(tvMode: true),
      remote: true,
      category: '播放器',
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('introOutroConfigEntry')),
      200,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();

    Finder tvWrappers() => find.byWidgetPredicate(
        (w) => w is Focus && w.focusNode?.debugLabel == 'TvFocusable');

    final entryWrapper = find.ancestor(
      of: find.byKey(const ValueKey('introOutroConfigEntry')),
      matching: tvWrappers(),
    );
    expect(entryWrapper, findsOneWidget);
    tester.widget<Focus>(entryWrapper).focusNode!.requestFocus();
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('introOutroSettingsPage')),
      findsOneWidget,
    );

    final skipWrapper = find.ancestor(
      of: find.byKey(const ValueKey('skipIntroOutroSwitch')),
      matching: tvWrappers(),
    );
    expect(skipWrapper, findsOneWidget);
    tester.widget<Focus>(skipWrapper).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).skipIntroOutroEnabled, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final autoWrapper = find.ancestor(
      of: find.byKey(const ValueKey('autoSkipIntroOutroSwitch')),
      matching: tvWrappers(),
    );
    expect(
      FocusManager.instance.primaryFocus,
      tester.widget<Focus>(autoWrapper).focusNode,
      reason: '方向键应落到自动跳过开关',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      container.read(settingsProvider).autoSkipIntroOutroEnabled,
      isTrue,
    );
  });

  testWidgets('TV 遥控器 OK 两段式：作用域落焦首个分类入口并激活进入', (tester) async {
    final container = await _pumpScreen(
      tester,
      // 690：必须同时开 tvMode——分类卡片在 tvMode 下才用 TvFocusable
      //（否则走 PressableScale，页面上没有任何可聚焦项，落焦必然失败）。
      initial: const AppSettings(themeColor: 0xFF86E3D6, tvMode: true),
      remote: true,
    );
    expect(container.read(settingsProvider).themeColor, isNotNull);

    // 第一段：焦点停在页面作用域，OK 落焦到首个分类入口（外观）
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isNot(isA<FocusScopeNode>()));

    // 第二段：OK 激活进入外观子页
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('appearanceSettingsPage')), findsOneWidget);
    expect(container.read(settingsProvider).themeColor, isNotNull,
        reason: '进入子页不改主题色');
  });

  testWidgets('外观子页展示主题色分节（标题+默认块+12色块+预览+三滑块）', (tester) async {
    final container = await _pumpScreen(tester, category: '外观');

    expect(find.text('主题色'), findsOneWidget);
    expect(find.byKey(const ValueKey('themeColorDefault')), findsOneWidget);
    for (var i = 0; i < 12; i++) {
      expect(find.byKey(ValueKey('themeColorBlock_$i')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('themeColorPreview')), findsOneWidget);
    expect(find.byKey(const ValueKey('themeHueSlider')), findsOneWidget);
    expect(find.byKey(const ValueKey('themeSatSlider')), findsOneWidget);
    expect(find.byKey(const ValueKey('themeValSlider')), findsOneWidget);

    expect(container.read(settingsProvider).themeColor, isNull);
    final preview = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('themeColorPreview')),
    );
    final box = preview.decoration as BoxDecoration;
    // N46：预览 = 平色底（织物微织已移除）；未设色时 = 应用基底色。
    expect(box.color, isNotNull, reason: 'N46 平色预览');
    expect(box.gradient, isNull, reason: '织物渐变已移除');
    expect(box.color, ThemeData.light().scaffoldBackgroundColor,
        reason: '未设色 = 基底平色');
  });

  testWidgets('点击预设色块写入 themeColor', (tester) async {
    final container = await _pumpScreen(tester, category: '外观');

    await tester.tap(find.byKey(const ValueKey('themeColorBlock_0')));
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).themeColor, equals(0xFF6366F1));

    final preview = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('themeColorPreview')),
    );
    final box = preview.decoration as BoxDecoration;
    // N46：设色预览 = 基底平色混主题色 22%（背景已走海报色场，
    // 预览仅示意主题色点缀观感）。
    expect(
      box.color,
      Color.lerp(ThemeData.light().scaffoldBackgroundColor,
          const Color(0xFF6366F1), 0.22),
      reason: '平色 = 基底混主题色 22%',
    );
    expect(box.gradient, isNull, reason: '织物渐变已移除');
  });

  testWidgets('初始选中色块后点击默认清空 themeColor', (tester) async {
    final container = await _pumpScreen(
      tester,
      initial: const AppSettings(themeColor: 0xFF22D3EE),
      category: '外观',
    );

    expect(container.read(settingsProvider).themeColor, equals(0xFF22D3EE));

    await tester.tap(find.byKey(const ValueKey('themeColorDefault')));
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).themeColor, isNull);
  });

  testWidgets('拖动色相滑块写入主题色', (tester) async {
    final container = await _pumpScreen(tester, category: '外观');

    final slider = find.byKey(const ValueKey('themeHueSlider'));
    expect(tester.getCenter(slider).dy, greaterThan(56));
    await tester.drag(slider, const Offset(80, 0));
    await tester.pumpAndSettle();

    final color = container.read(settingsProvider).themeColor;
    expect(color, isNotNull);
    expect(color, isNot(equals(0xFF6366F1)));
  });

  testWidgets('MDK 引擎子页：音频后端默认为自动', (tester) async {
    final container = await _pumpMdkSettings(tester);
    await tester.scrollUntilVisible(
      find.text('音频后端'),
      250,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();

    expect(find.text('音频后端'), findsOneWidget);
    expect(find.text('使用系统默认音频后端'), findsOneWidget);
    expect(container.read(settingsProvider).audioRenderer, 'auto');
  });

  testWidgets('MDK：网络流缓冲默认 3000/10000ms，拖动最小缓冲写入设置', (tester) async {
    final container = await _pumpMdkSettings(tester);
    await tester.scrollUntilVisible(
      find.text('最小缓冲'),
      250,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).mdkBufferMinMs, 3000);
    expect(container.read(settingsProvider).mdkBufferMaxMs, 10000);

    final row = find.ancestor(
      of: find.text('最小缓冲'),
      matching: find.byType(SettingsRow),
    );
    final slider = find.descendant(of: row, matching: find.byType(Slider));
    // 【700】scrollUntilVisible 末尾的 ensureVisible 用 explicit 对齐把
    // 目标贴到列表顶部——顶部有玻璃罩吞拖动命中；且行增减会改变懒构建
    // 量化落点。显式把目标行对中再拖，消除对内容高度的脆弱依赖。
    await Scrollable.ensureVisible(
      tester.element(row),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.drag(slider, const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).mdkBufferMinMs, greaterThan(3000));
  });

  testWidgets('MDK：段缓存默认 8 段，可切到关闭', (tester) async {
    final container = await _pumpMdkSettings(tester);
    await tester.scrollUntilVisible(
      find.text('段缓存'),
      250,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).mdkDemuxCacheRanges, 8);

    // 681：MDK 子页只在安卓 TV 存在 → tvMode=true → 控件是 TvFocusable
    // 而非 DropdownButton。直接点「8 段」当前值弹出选项。
    await tester.tap(find.text('段缓存'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关闭').last);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).mdkDemuxCacheRanges, 0);
  });

  testWidgets('681：Windows 平台只有 MPV 一个引擎（无 MDK 子页）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await _pumpMdkSettings(tester, tvMode: false);

      // 681：Windows 收敛为仅 MPV → 没有 MDK 子页
      expect(find.byKey(const ValueKey('engineTab_mpv')), findsOneWidget);
      expect(find.byKey(const ValueKey('engineTab_mdk')), findsNothing);
      // MDK 专属选项不存在
      expect(find.text('音频后端'), findsNothing);
      expect(find.text('立体声降混'), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('681：iOS 平台只有 Erika 一个引擎', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await _pumpMdkSettings(tester, tvMode: false);

      // 681：单引擎 → 不渲染 TabBar，靠 ListView 的 key 判定
      expect(find.byKey(const ValueKey('engineTab_erika')), findsOneWidget);
      expect(find.byKey(const ValueKey('engineTab_mdk')), findsNothing);
      expect(find.byKey(const ValueKey('engineTab_mpv')), findsNothing);
      // MDK 专属选项不存在
      expect(find.text('音频后端'), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  // ---- TV 遥控器 × 主题色滑块（directional 注入回归） ----

  /// 焦点是否位于 [finder] 所指子树内。
  bool focusWithin(Finder finder) {
    final top = finder.evaluate().firstOrNull;
    if (top == null) return false;
    final node = FocusManager.instance.primaryFocus?.context;
    if (node is! Element) return false;
    var found = false;
    node.visitAncestorElements((a) {
      if (a == top) {
        found = true;
        return false;
      }
      return true;
    });
    return found || node == top;
  }

  Future<void> moveToHueSlider(WidgetTester tester) async {
    // OK 两段式：先落焦首个交互项（主题色默认块）
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final hue = find.byKey(const ValueKey('themeHueSlider'));
    var guard = 0;
    while (!focusWithin(hue) && guard < 30) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      guard++;
    }
    expect(focusWithin(hue), isTrue, reason: '方向键应能走到色相滑块');
  }

  testWidgets('TV：滑块上按↓焦点下移且不改主题色（上下键放行）', (tester) async {
    final container = await _pumpScreen(
      tester,
      remote: true,
      initial: const AppSettings(tvMode: true),
      category: '外观',
    );
    await moveToHueSlider(tester);
    expect(container.read(settingsProvider).themeColor, isNull,
        reason: '焦点移动不应触发调值');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(focusWithin(find.byKey(const ValueKey('themeHueSlider'))), isFalse,
        reason: '上/下键不应被滑块吞掉');
    expect(container.read(settingsProvider).themeColor, isNull,
        reason: '上/下键不改变滑块值');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isNot(isA<FocusScopeNode>()));
  });

  testWidgets('TV：滑块上按←→调值（左右键保留滑块交互）', (tester) async {
    final container = await _pumpScreen(
      tester,
      remote: true,
      initial: const AppSettings(tvMode: true),
      category: '外观',
    );
    await moveToHueSlider(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    final color = container.read(settingsProvider).themeColor;
    expect(color, isNotNull, reason: '左右键应调整滑块值写入主题色');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(container.read(settingsProvider).themeColor, isNotNull);
  });

  testWidgets('TV：MDK 最小/最大缓冲滑块按←→调值', (tester) async {
    final container = await _pumpMdkSettings(
      tester,
      remote: true,
      initial: const AppSettings(tvMode: true),
    );
    await tester.scrollUntilVisible(
      find.text('最小缓冲'),
      250,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();

    Finder wrapperOf(Finder child) => find.ancestor(
          of: child,
          matching: find.byWidgetPredicate(
            (w) => w is Focus && w.focusNode?.debugLabel == 'TvFocusable',
          ),
        );

    final minSlider = find.byKey(const ValueKey('mdkBufferMinSlider'));
    tester.widget<Focus>(wrapperOf(minSlider)).focusNode!.requestFocus();
    await tester.pumpAndSettle();

    final beforeMin = container.read(settingsProvider).mdkBufferMinMs;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(
      container.read(settingsProvider).mdkBufferMinMs,
      greaterThan(beforeMin),
      reason: '右键应调大最小缓冲',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).mdkBufferMinMs, beforeMin);

    final maxSlider = find.byKey(const ValueKey('mdkBufferMaxSlider'));
    tester.widget<Focus>(wrapperOf(maxSlider)).focusNode!.requestFocus();
    await tester.pumpAndSettle();

    final beforeMax = container.read(settingsProvider).mdkBufferMaxMs;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(
      container.read(settingsProvider).mdkBufferMaxMs,
      greaterThan(beforeMax),
      reason: '右键应调大最大缓冲',
    );
  });

  testWidgets('非 TV：未挂载 TV 遥控壳（不注入 directional）', (tester) async {
    await _pumpScreen(tester);
    expect(find.byType(TvRemoteShell), findsNothing);
  });

  // ---- TV 模式 × 解码方式/音频后端（DropdownButton 遥控不可选 → 弹窗） ----

// ---- 视频输出通道（Android 黑屏多档取证） ----

  testWidgets('Android 展示视频输出设置，默认 SurfaceView（694）', (tester) async {
    final container = await _pumpMdkSettings(tester);
    await tester.scrollUntilVisible(
      find.text('视频输出'),
      250,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();

    expect(find.text('视频输出'), findsOneWidget);
    expect(
      find.textContaining('独立显示层'),
      findsOneWidget,
      reason: '默认档描述',
    );
    expect(container.read(settingsProvider).videoOutput, 'surfaceView');
  });

  testWidgets('681/694：非 TV 安卓手机只有 MPV 页，视频路径已移除', (tester) async {
    final container = await _pumpMdkSettings(tester, tvMode: false);
    await tester.pumpAndSettle();

    // 694：视频路径整项移除（MPV 全平台恒 Surface）；MDK 专属「视频输出」仍在。
    expect(find.text('视频路径'), findsNothing);
    expect(find.text('视频输出'), findsNothing);
    expect(container.read(settingsProvider).videoOutput, 'surfaceView');
  });

  testWidgets('TV：视频输出行点开居中弹层，选择纹理+直通写入', (tester) async {
    final container = await _pumpMdkSettings(tester,
        initial: const AppSettings(tvMode: true));
    expect(find.byType(DropdownButton<String>), findsNothing,
        reason: 'TV 模式全部走居中弹层');

    await tester.scrollUntilVisible(
      find.text('视频输出'),
      250,
      scrollable: _subScrollable(),
    );
    await tester.pumpAndSettle();
    await tester.drag(_subScrollable(), const Offset(0, 120));
    await tester.pumpAndSettle();

    await tester.tap(find.text('视频输出'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settingOption_texture')), findsOneWidget);
    expect(find.byKey(const Key('settingOption_tunnel')), findsOneWidget);
    expect(find.byKey(const Key('settingOption_surfaceView')), findsOneWidget);

    await tester.tap(find.byKey(const Key('settingOption_tunnel')));
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).videoOutput, 'tunnel');
    expect(find.byKey(const Key('settingOption_tunnel')), findsNothing,
        reason: '选中后弹层应关闭');
  });

  testWidgets('Windows 平台 MDK 引擎子页隐藏视频输出设置项（Android 专属）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await _pumpMdkSettings(tester);

      expect(find.text('视频输出'), findsNothing);
      expect(find.text('渲染兼容模式（实验）'), findsNothing, reason: '实验项不在播放器子页');
      expect(find.text('解码方式'), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('实验性子页：只保留诊断，渲染/A-B 开关已移除（697）', (tester) async {
    await _pumpScreen(tester, category: '实验性');
    await tester.pumpAndSettle();

    // 诊断三项
    expect(find.text('播放调试面板'), findsOneWidget);
    expect(find.text('深度诊断'), findsOneWidget);
    expect(find.byKey(const ValueKey('exportLogsTile')), findsOneWidget);
    expect(find.text('导出运行日志'), findsOneWidget);

    // 697：底层引擎开关全部移除（设备相关，用户自调只会黑屏/卡顿）
    for (final label in const [
      '渲染兼容模式（实验）',
      'HDR image=0（实验）',
      '硬解 low_latency=1（实验）',
      '8-bit 渲染表面（实验）',
      'HDR GL 渲染方案',
      '音频自适应同步（实验）',
    ]) {
      expect(find.text(label), findsNothing, reason: '$label 应已移除');
    }
    // 分组标题也不再出现
    expect(find.textContaining('仅 Android'), findsNothing);
    expect(find.textContaining('A/B 对比'), findsNothing);
  });

  testWidgets('实验性子页：播放调试面板开关写入设置', (tester) async {
    final container = await _pumpScreen(tester, category: '实验性');
    await tester.pumpAndSettle();

    final row = find.ancestor(
      of: find.text('播放调试面板'),
      matching: find.byType(SettingsRow),
    );
    final sw = tester.widget<Switch>(
        find.descendant(of: row, matching: find.byType(Switch)));
    sw.onChanged!(true);
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).showSyncDebug, isTrue);
  });

  testWidgets('实验性子页：深度诊断开关写入设置', (tester) async {
    final container = await _pumpScreen(tester, category: '实验性');
    await tester.pumpAndSettle();

    final row = find.ancestor(
      of: find.text('深度诊断'),
      matching: find.byType(SettingsRow),
    );
    final sw = tester.widget<Switch>(
        find.descendant(of: row, matching: find.byType(Switch)));
    sw.onChanged!(true);
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).deepDiagnostics, isTrue);
  });

testWidgets('TV：音频后端行点开居中弹层，选择 AAudio 写入', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = await _pumpMdkSettings(tester,
        initial: const AppSettings(tvMode: true));
    expect(find.text('音频后端'), findsOneWidget);

    await tester.tap(find.text('音频后端'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settingOption_AAudio')), findsOneWidget);

    await tester.tap(find.byKey(const Key('settingOption_AAudio')));
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).audioRenderer, 'AAudio');
    expect(find.byKey(const Key('settingOption_AAudio')), findsNothing);
  });

// ---- TV 焦点样式统一（"同屏两个焦点框"回归） ----

testWidgets('外观子页：分类页每行海报数滑块默认自动，改值落盘，0 回自动', (tester) async {
    final container = await _pumpScreen(tester, category: '外观');

    final sliderFinder = find.byKey(const ValueKey('categoryColumnsSlider'));
    if (sliderFinder.evaluate().isEmpty) {
      await tester.dragUntilVisible(
        sliderFinder,
        _subScrollable(),
        const Offset(0, -250),
      );
    }
    await tester.pumpAndSettle();
    expect(sliderFinder.evaluate(), isNotEmpty, reason: '滑块应挂载到元素树');

    expect(
      find.byKey(const ValueKey('categoryColumnsSlider')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('categoryColumnsValue')),
      findsOneWidget,
    );
    expect(container.read(settingsProvider).categoryColumns, isNull,
        reason: '默认自动');

    final valueText = find.byKey(const ValueKey('categoryColumnsValue'));
    expect(tester.widget<Text>(valueText).data, '自动');

    // 701 控件玻璃化：滑杆本体是 GlassSlider（内部仍包语义 Slider，
    // 拖动/焦点行为不变），按 GlassSlider 读写回调。
    final slider = tester.widget<GlassSlider>(
      find.byKey(const ValueKey('categoryColumnsSlider')),
    );
    expect(slider.value, 0, reason: '自动对应滑块 0 档');
    expect(slider.max, 14);
    expect(slider.divisions, 14);

    // 701 注：每次 onChanged 后树会重建，须重新取当前 widget 再调，避免持有
    // 已 dispose 的 element 引用（测试健壮性，与产品逻辑无关）。
    tester
        .widget<GlassSlider>(
            find.byKey(const ValueKey('categoryColumnsSlider')))
        .onChanged!(8);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).categoryColumns, 8);
    expect(tester.widget<Text>(valueText).data, '每行 8 个');

    tester
        .widget<GlassSlider>(
            find.byKey(const ValueKey('categoryColumnsSlider')))
        .onChanged!(0);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).categoryColumns, isNull);
    expect(tester.widget<Text>(valueText).data, '自动');
    expect(
      container.read(settingsProvider).toJson().containsKey('categoryColumns'),
      isFalse,
    );
  });

  group('玻璃参数滑杆分组（外观子页）', () {
    testWidgets('Android：展示标题、6 个滑杆与恢复默认（默认态禁用）', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        final container = await _pumpScreen(tester, category: '外观');
        await _scrollToText(tester, '玻璃参数');

        expect(find.text('玻璃参数'), findsOneWidget);
        expect(find.text('实时调节磨砂与折射效果，拖动即生效'), findsOneWidget);
        // 701：edgeZone 滑杆裁剪、refractiveIndex 全平台隐藏 → 6 个滑杆。
        for (final key in const [
          'glassBlur',
          'glassThickness',
          'glassSaturation',
          'glassChromatic',
          'glassLightIntensity',
        ]) {
          expect(find.byKey(ValueKey('${key}Slider')), findsOneWidget,
              reason: '$key 滑杆缺失');
        }
        expect(find.byKey(const ValueKey('glassEdgeZoneSlider')), findsNothing,
            reason: '701：edgeZone 滑杆已裁剪（原厂无此字段）');
        final reset = tester.widget<TextButton>(
            find.byKey(const ValueKey('glassResetDefaults')));
        expect(reset.onPressed, isNull);
        expect(container.read(settingsProvider).glassBlur, isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('拖动磨砂滑杆写入 glassBlur 并落盘', (tester) async {
      final container = await _pumpScreen(tester, category: '外观');
      await _scrollToText(tester, '玻璃参数');

      final persistBefore =
          (container.read(settingsProvider.notifier) as FakeSettingsNotifier)
              .persistCount;
      final slider = find.byKey(const ValueKey('glassBlurSlider'));
      await tester.drag(slider, const Offset(60, 0));
      await tester.pumpAndSettle();

      final v = container.read(settingsProvider).glassBlur;
      expect(v, isNotNull, reason: '拖动后写入');
      expect(v, greaterThan(4), reason: '向右拖增大（应用默认 4）');
      final notifier =
          container.read(settingsProvider.notifier) as FakeSettingsNotifier;
      expect(notifier.persistCount, greaterThan(persistBefore),
          reason: 'update 触发落盘');
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('glassValue_glassBlur')))
            .data,
        isNot(equals('4.0')),
      );
      expect(
        tester
            .widget<TextButton>(
                find.byKey(const ValueKey('glassResetDefaults')))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('拖动玻璃滑杆不抹掉其余已设参数（v1.1.85 回归：清空 bug）', (tester) async {
      final container = await _pumpScreen(
        tester,
        initial: const AppSettings(
          glassThickness: 40,
          glassEdgeZone: 22,
          glassSaturation: 2.2,
          glassChromatic: 0.3,
          glassLightIntensity: 1.6,
        ),
        category: '外观',
      );
      await _scrollToText(tester, '玻璃参数');

      final slider = find.byKey(const ValueKey('glassBlurSlider'));
      await tester.drag(slider, const Offset(60, 0));
      await tester.pumpAndSettle();

      final s = container.read(settingsProvider);
      expect(s.glassBlur, isNotNull, reason: '拖动字段写入');
      expect(s.glassThickness, 40, reason: '其余字段不能被清空');
      expect(s.glassEdgeZone, 22, reason: '折射范围不能被清空');
      expect(s.glassSaturation, 2.2);
      expect(s.glassChromatic, 0.3);
      expect(s.glassLightIntensity, 1.6);
    });

    testWidgets('701：拖动折射范围滑杆已裁，glassEdgeZone 无滑杆入口', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await _pumpScreen(tester, category: '外观');
        await _scrollToText(tester, '玻璃参数');

        // 701：1.25.2 原厂无 edgeZone 字段 → 滑杆裁剪（AppSettings 字段仅兼容持久化）。
        expect(find.byKey(const ValueKey('glassEdgeZoneSlider')), findsNothing,
            reason: 'edgeZone 滑杆已裁剪');
        expect(find.text('折射范围'), findsNothing, reason: '折射范围标签已移除');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('701：edgeZone 滑杆全平台均裁剪（原厂无字段）', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await _pumpScreen(tester, category: '外观');
        await _scrollToText(tester, '玻璃参数');

        expect(find.text('玻璃参数'), findsOneWidget);
        expect(find.byKey(const ValueKey('glassEdgeZoneSlider')), findsNothing,
            reason: '701：edgeZone 滑杆已裁剪');
        expect(find.byKey(const ValueKey('glassRefractiveIndexSlider')),
            findsNothing,
            reason: '折射强度滑杆全平台隐藏');
        for (final key in const [
          'glassBlur',
          'glassThickness',
          'glassSaturation',
          'glassChromatic',
          'glassLightIntensity',
        ]) {
          expect(find.byKey(ValueKey('${key}Slider')), findsOneWidget,
              reason: '$key 滑杆保留');
        }
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('TV 模式隐藏折射范围滑杆，其余 5 个保留', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await _pumpScreen(
          tester,
          initial: const AppSettings(tvMode: true),
          category: '外观',
        );
        await _scrollToText(tester, '玻璃参数');

        expect(find.text('玻璃参数'), findsOneWidget);
        expect(find.byKey(const ValueKey('glassEdgeZoneSlider')), findsNothing,
            reason: 'TV 模式滑杆吞方向键，须隐藏');
        expect(find.text('折射范围'), findsNothing);
        expect(find.byKey(const ValueKey('glassBlurSlider')), findsOneWidget,
            reason: '其余滑杆在 TV 模式保留');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('恢复默认清空全部 6 参数并禁用按钮', (tester) async {
      final container = await _pumpScreen(
        tester,
        initial: const AppSettings(
          glassBlur: 9,
          glassThickness: 40,
          glassEdgeZone: 23,
          glassSaturation: 2.2,
          glassChromatic: 0.06,
          glassLightIntensity: 0.9,
        ),
        category: '外观',
      );
      await _scrollToText(tester, '玻璃参数');

      final reset = find.byKey(const ValueKey('glassResetDefaults'));
      expect(tester.widget<TextButton>(reset).onPressed, isNotNull,
          reason: '非默认态可用');

      await tester.tap(reset);
      await tester.pumpAndSettle();

      final s = container.read(settingsProvider);
      expect(s.glassBlur, isNull);
      expect(s.glassThickness, isNull);
      expect(s.glassEdgeZone, isNull);
      expect(s.glassSaturation, isNull);
      expect(s.glassChromatic, isNull);
      expect(s.glassLightIntensity, isNull);
      expect(tester.widget<TextButton>(reset).onPressed, isNull,
          reason: '已回默认 → 禁用');
    });
  });

  testWidgets('播放器子页：默认播放引擎选择器（694，文案只写当前平台）',
      (tester) async {
    await _pumpScreen(tester, category: '播放器');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('defaultPlayerInfo')), findsOneWidget);
    expect(find.text('默认播放器'), findsOneWidget);
    expect(find.textContaining('当前平台'), findsOneWidget);
    expect(find.byKey(const ValueKey('engineAutoRouteInfo')), findsNothing);
    expect(find.textContaining('自动路由'), findsNothing);
  });

  testWidgets('TV：TMDB 清除配置恢复 Key/代理/区域', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await _pumpScreen(
      tester,
      initial: const AppSettings(
        tvMode: true,
        tmdbApiKey: 'key-old',
        tmdbApiBase: 'https://proxy.example',
        tmdbImageBase: 'https://img.example',
        tmdbWatchRegion: 'JP',
      ),
      remote: true,
      category: '外观',
    );
    await _scrollToText(tester, 'TMDB 聚合');
    await tester.tap(find.byKey(const ValueKey('tmdbSettingsEntry')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('tmdbClearConfigEntry')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tvConfirmOk')));
    await tester.pumpAndSettle();

    final s = container.read(settingsProvider);
    expect(s.tmdbApiKey, isEmpty);
    expect(s.tmdbApiBase, 'https://api.tmdb.org');
    expect(s.tmdbImageBase, 'https://wsrv.nl/?url=https://image.tmdb.org');
    expect(s.tmdbWatchRegion, 'US');
  });

  testWidgets('非 TV：TMDB 设置保留手动输入框且不显示扫码入口', (tester) async {
    await _pumpScreen(tester, category: '外观');
    await _scrollToText(tester, 'TMDB 聚合');
    await tester.tap(find.byKey(const ValueKey('tmdbSettingsEntry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('tmdbQrConfigEntry')), findsNothing);
    expect(find.byKey(const ValueKey('tmdbClearConfigEntry')), findsNothing);
    expect(find.byKey(const ValueKey('tmdbApiKeyField')), findsOneWidget);
    expect(find.byKey(const ValueKey('tmdbApiBaseField')), findsOneWidget);
    expect(find.byKey(const ValueKey('tmdbImageBaseField')), findsOneWidget);
  });

  testWidgets('TV：TMDB 设置扫码入口可达并可向下遍历', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpScreen(
      tester,
      initial: const AppSettings(tvMode: true),
      remote: true,
      category: '外观',
    );
    await _scrollToText(tester, 'TMDB 聚合');
    await tester.tap(find.byKey(const ValueKey('tmdbSettingsEntry')));
    await tester.pumpAndSettle();

    final qr = find.byKey(const ValueKey('tmdbQrConfigFocus'));
    expect(qr, findsOneWidget);
    expect(
      find.byKey(const ValueKey('tmdbApiKeyField')),
      findsNothing,
      reason: 'TV 模式隐藏无输入法的文本框，改走扫码',
    );
    expect(find.byKey(const ValueKey('tmdbClearConfigEntry')), findsOneWidget);
    expect(focusWithin(qr), isTrue, reason: '扫码配置应成为 TMDB 设置的首个焦点');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final clearFocus = find.ancestor(
      of: find.byKey(const ValueKey('tmdbClearConfigEntry')),
      matching: find.byType(TvFocusable),
    );
    expect(
      focusWithin(clearFocus),
      isTrue,
      reason: '方向键应能从扫码配置下移到清除配置',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(
      focusWithin(find.byKey(const ValueKey('tmdbWatchRegionTile'))),
      isTrue,
      reason: '方向键应能继续下移到观看区域',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(
      focusWithin(find.byKey(const ValueKey('ratingsTestConnectionTile'))),
      isTrue,
      reason: '方向键应能继续下移到测试评分数据源（698）',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(
      focusWithin(find.byKey(const ValueKey('tmdbTestConnectionTile'))),
      isTrue,
      reason: '方向键应能继续下移到测试连接',
    );
  });
}
