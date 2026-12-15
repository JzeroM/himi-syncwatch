import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/tintable_finder.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/core/router.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/cache_provider.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/tv_sync_provider.dart';
import 'package:himi_syncwatch/screens/agora/agora_config_screen.dart';
import 'package:himi_syncwatch/screens/category/category_screen.dart';
import 'package:himi_syncwatch/screens/detail/detail_screen.dart';
import 'package:himi_syncwatch/screens/home/home_screen.dart';
import 'package:himi_syncwatch/screens/room/qr_scanner_screen.dart';
import 'package:himi_syncwatch/screens/servers/server_manager_screen.dart';
import 'package:himi_syncwatch/screens/settings/settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/tmdb_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/trakt_settings_screen.dart';
import 'package:himi_syncwatch/screens/shell/main_shell.dart';
import 'package:himi_syncwatch/widgets/slide_hide.dart';
import 'package:himi_syncwatch/screens/shell/shell_nav_bar.dart';
import 'package:himi_syncwatch/screens/tmdb/tmdb_grid_screen.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/services/global_search_service.dart';
import 'package:himi_syncwatch/services/poster_palette.dart';
import 'package:himi_syncwatch/widgets/artwork_ambient_background.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

import '../helpers/cache_fakes.dart';
import '../helpers/test_fakes.dart';

EmbyServerConfig _serverConfig(String id, {String? name}) {
  return EmbyServerConfig(
    id: id,
    serverUrl: 'https://$id.example.com',
    serverName: name ?? '服务器$id',
    serverId: 'srv-$id',
    username: 'user',
    accessToken: 'token',
    userId: 'uid',
  );
}

Future<GoRouter> _pumpApp(
  WidgetTester tester, {
  FakeEmbyAuthService? auth,
  FakeEmbyService? emby,
  EdgeInsets viewPadding = EdgeInsets.zero,
  AppSettings settings = const AppSettings(),
  List<EmbyServerConfig> serverList = const [],
  EmbyServerConfig? currentServer,
  GlobalSearchService? globalSearch,
}) async {
  late GoRouter router;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => FakeSettingsNotifier(settings)),
        appCacheServiceProvider.overrideWithValue(
          FakeAppCacheService(cacheSnapshot()),
        ),
        embyAuthServiceProvider
            .overrideWith((ref) => auth ?? FakeEmbyAuthService()),
        embyServiceProvider.overrideWith((ref) => emby ?? FakeEmbyService()),
        tvDiscoveryProvider.overrideWith((ref) => FakeTvDiscoveryNotifier()),
        if (serverList.isNotEmpty)
          embyServerListProvider.overrideWith(
            (ref) => EmbyServerListNotifier()..setList(serverList),
          ),
        if (currentServer != null)
          embyConfigProvider.overrideWith(
            (ref) => EmbyConfigNotifier()..setConfig(currentServer),
          ),
        if (globalSearch != null)
          globalSearchProvider.overrideWithValue(globalSearch),
      ],
      child: Consumer(
        builder: (context, ref, _) {
          router = ref.watch(appRouterProvider);
          // 与生产（core/app.dart）一致：提供 GlassBackgroundSource 所需的采样键
          return lg.LiquidGlassScope(
            child: MaterialApp.router(
              theme: ThemeData(brightness: Brightness.dark),
              routerConfig: router,
              // 模拟真机系统栏（edge-to-edge 下 padding 已被消费，仅 viewPadding 保留）
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(viewPadding: viewPadding),
                // 698 N47：与生产（core/app.dart）一致——全局背景四合一
                // 层（色场+明暗保色+暗角聚光）覆盖所有路由。
                child: Stack(
                  fit: StackFit.passthrough,
                  children: [
                    Positioned.fill(
                      child: KeyedSubtree(
                        key: const ValueKey('shellBackground'),
                        // 700（背景方案换代）：沉浸式氛围背景（无色源 = 纯底）。
                        child: const ArtworkAmbientBackground(),
                      ),
                    ),
                    child ?? const SizedBox.shrink(),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Map<String, dynamic> _sessionJson({String id = 's1'}) => {
      'id': id,
      'serverId': id,
      'serverUrl': 'https://$id.example',
      'serverName': '家庭NAS',
      'userId': 'uid',
      'username': 'user',
      'accessToken': 'token',
    };

/// 首页有 4 个媒体库可滚动（posterUrl 为 null，不触发图片加载动画）。
FakeEmbyService _scrollableEmby() => FakeEmbyService(
      libraries: List.generate(
        4,
        (i) => LibraryFolder(
          id: 'lib$i',
          name: '媒体库$i',
          collectionType: 'movies',
          posterUrl: '',
        ),
      ),
      items: List.generate(
        12,
        (i) => MediaItem(id: 'm$i', name: '影片$i', type: 'Movie'),
      ),
    );

double _navOpacity(WidgetTester tester) {
  // 703e A3：滑入滑出显隐（SlideHide）——1 = 显示，0 = 隐藏。
  final slide = tester.widget<SlideHide>(
    find.descendant(
      of: find.byType(MainShell),
      matching: find.byKey(const ValueKey('shellNavVisibility')),
    ),
  );
  return slide.visible ? 1.0 : 0.0;
}

int _shellIndex(WidgetTester tester) {
  final stack = tester.widget<IndexedStack>(
    find
        .descendant(
          of: find.byType(MainShell),
          matching: find.byType(IndexedStack),
        )
        .first,
  );
  return stack.index!;
}

void main() {
  testWidgets('默认进入首页，壳提供五个标签且无侧边栏', (tester) async {
    await _pumpApp(tester);

    expect(find.byType(MainShell), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(Drawer), findsNothing);

    // 701 换核：GlassTabBar 双层渲染 label（选中/未选各一层）→ findsWidgets。
    expect(find.text('首页'), findsWidgets);
    expect(find.text('收藏'), findsWidgets);
    expect(find.text('资源'), findsWidgets);
    expect(find.text('声网'), findsWidgets);
    expect(find.text('设置'), findsWidgets);
    expect(_shellIndex(tester), 0);
  });

  testWidgets('点击标签切换到资源页', (tester) async {
    await _pumpApp(tester);

    await tester.tap(find.text('资源').first);
    await tester.pumpAndSettle();

    expect(_shellIndex(tester), 2);
    expect(find.byType(ServerManagerScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
  });

  testWidgets('点击标签切换到声网配置页', (tester) async {
    await _pumpApp(tester);

    await tester.tap(find.text('声网').first);
    await tester.pumpAndSettle();

    expect(_shellIndex(tester), 3);
    expect(find.byType(AgoraConfigScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
  });

  testWidgets('点击标签切换到设置页', (tester) async {
    await _pumpApp(tester);

    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();

    expect(_shellIndex(tester), 4);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
  });

  testWidgets('设置子路由：/settings/appearance 进外观子页', (tester) async {
    final router = await _pumpApp(tester);

    router.go('/settings/appearance');
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('appearanceSettingsPage')), findsOneWidget);
  });

  testWidgets('设置子路由：/settings/player 进播放器子页', (tester) async {
    final router = await _pumpApp(tester);

    router.go('/settings/player');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('playerSettingsPage')), findsOneWidget);
  });

  testWidgets('设置子路由：/settings/player/intro-outro 进片头片尾配置', (tester) async {
    final router = await _pumpApp(tester);

    router.go('/settings/player/intro-outro');
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('introOutroSettingsPage')),
      findsOneWidget,
    );
  });

  testWidgets('设置子路由：/settings/general 进通用子页', (tester) async {
    final router = await _pumpApp(tester);

    router.go('/settings/general');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('generalSettingsPage')), findsOneWidget);
  });

  testWidgets('设置子路由：/settings/general/cache 进缓存管理页', (tester) async {
    final router = await _pumpApp(tester);

    router.go('/settings/general/cache');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('cacheSettingsPage')), findsOneWidget);
  });

  testWidgets('设置子路由：/settings/general/tmdb 进 TMDB 设置页', (tester) async {
    final router = await _pumpApp(tester);

    router.go('/settings/general/tmdb');
    await tester.pumpAndSettle();

    expect(find.byType(TmdbSettingsScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('tmdbSettingsPage')), findsOneWidget);
  });

  testWidgets('TMDB 栏目/平台网格路由可解析并注入参数', (tester) async {
    final router = await _pumpApp(tester);

    router.go('/tmdb/section/trending_day');
    await tester.pumpAndSettle();
    var grid = tester.widget<TmdbGridScreen>(find.byType(TmdbGridScreen));
    expect(grid.sectionKey, 'trending_day');

    router.go('/tmdb/platform/8');
    await tester.pumpAndSettle();
    grid = tester.widget<TmdbGridScreen>(find.byType(TmdbGridScreen));
    expect(grid.providerId, 8);
  });

  testWidgets('设置子路由：/settings/general/trakt 进 Trakt 设置页', (tester) async {
    final router = await _pumpApp(tester);
    router.go('/settings/general/trakt');
    await tester.pumpAndSettle();
    expect(find.byType(TraktSettingsScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('traktSettingsPage')), findsOneWidget);
  });

  testWidgets('设置子路由：/settings/experimental 进实验性子页', (tester) async {
    final router = await _pumpApp(tester);

    router.go('/settings/experimental');
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('experimentalSettingsPage')), findsOneWidget);
  });

  testWidgets('设置子路由：设置主页点分类 → 进对应子页', (tester) async {
    final router = await _pumpApp(tester);

    router.go('/settings');
    await tester.pumpAndSettle();

    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('appearanceSettingsPage')), findsOneWidget);
  });

  testWidgets('详情页为顶层路由，覆盖底部导航', (tester) async {
    final router = await _pumpApp(tester);

    router.push('/detail/1');
    await tester.pumpAndSettle();

    expect(find.byType(DetailScreen), findsOneWidget);
    expect(find.byType(ShellNavBar), findsNothing);

    router.pop();
    await tester.pumpAndSettle();

    expect(find.byType(DetailScreen), findsNothing);
    expect(find.byType(ShellNavBar), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('扫码页为顶层路由，覆盖底部导航', (tester) async {
    final router = await _pumpApp(tester);

    // 权限流程在测试环境挂起（页面停在加载态），不能 pumpAndSettle，
    // 用固定步长推进转场动画
    router.push('/scan');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(QrScannerScreen), findsOneWidget);
    expect(find.byType(ShellNavBar), findsNothing);

    router.pop();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(find.byType(QrScannerScreen), findsNothing);
    expect(find.byType(ShellNavBar), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('①款整宽 + 只垫安全区（702 照搬 example：留白由 bar 自带）',
      (tester) async {
    await _pumpApp(tester);

    final padding = tester.widget<Padding>(
      find.byKey(const ValueKey('shellNavBarPadding')),
    );
    final insets = padding.padding as EdgeInsets;
    expect(insets.left, 0, reason: '702：①款整宽（bar 自带 21 水平留白）');
    expect(insets.right, 0);
    expect(insets.bottom, 0,
        reason: '702：bar 自带 20 悬浮留白（platter 距屏底 20 不贴边）');
  });

  testWidgets('三键虚拟按键(48)时①款垫安全区 48（platter 距系统栏 20）',
      (tester) async {
    await _pumpApp(tester, viewPadding: const EdgeInsets.only(bottom: 48));

    final padding = tester.widget<Padding>(
      find.byKey(const ValueKey('shellNavBarPadding')),
    );
    expect((padding.padding as EdgeInsets).bottom, 48,
        reason: '702：①款只垫安全区本体，bar 自带 20 留白继续上移');
  });

  testWidgets('手势导航条(34)时①款垫安全区 34（bar 自带留白）', (tester) async {
    await _pumpApp(tester, viewPadding: const EdgeInsets.only(bottom: 34));

    final padding = tester.widget<Padding>(
      find.byKey(const ValueKey('shellNavBarPadding')),
    );
    expect((padding.padding as EdgeInsets).bottom, 34,
        reason: '702：①款只垫安全区本体');
  });

  testWidgets('首页滚动时导航瞬时隐藏，停止滚动恢复显示（703d 无淡化）',
      (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {'s1': _sessionJson()},
    );
    await _pumpApp(tester, auth: auth, emby: _scrollableEmby());

    expect(_navOpacity(tester), 1.0);

    // 滚动中 → 瞬时隐藏（无淡化动画，703d）
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pump();
    expect(_navOpacity(tester), 0.0, reason: '703d：滚动中瞬时隐藏');

    // 停止滚动 → 120ms 后瞬时恢复
    await tester.pump(const Duration(milliseconds: 400));
    expect(_navOpacity(tester), 1.0, reason: '703d：停止滚动恢复显示');
  });

  testWidgets('非首页标签滚动同样隐藏导航栏（703d 滚动即藏）', (tester) async {
    // 用「收藏」标签（长列表可纵向滚动）验证非首页也生效。
    // U5 后「资源」页改为上下固定分区 + 横向滑动（取消纵向下滑），
    // 原用例的滚动场景迁移到收藏页。
    final emby = FakeEmbyService(
      favoriteItems: List.generate(
        20,
        (i) => MediaItem(id: 'f$i', name: '收藏$i', type: 'Movie'),
      ),
    );
    await _pumpApp(tester, emby: emby);

    await tester.tap(find.descendant(
      of: find.byType(ShellNavBar),
      matching: find.text('收藏').first,
    ));
    await tester.pumpAndSettle();
    expect(_shellIndex(tester), 1);

    // 拖纵向主滚动区到底（机制「仅竖向滚动响应显隐」）。
    final vertical = find.byType(Scrollable).evaluate().where((e) {
      final w = e.widget as Scrollable;
      return w.axis == Axis.vertical;
    }).toList();
    expect(vertical, isNotEmpty, reason: '收藏页应有纵向滚动区');
    await tester.drag(
      find.byElementPredicate((e) => e == vertical.first),
      const Offset(0, -300),
    );
    await tester.pump();
    expect(_navOpacity(tester), 0.0, reason: '703d：非首页滚动同样瞬时隐藏');
    await tester.pump(const Duration(milliseconds: 400));
    expect(_navOpacity(tester), 1.0, reason: '停止滚动恢复显示');
  });

  testWidgets('长按导航拖动，松手落点切换标签', (tester) async {
    await _pumpApp(tester);

    final navRect = tester.getRect(find.byType(ShellNavBar));
    final gesture = await tester.startGesture(
      Offset(navRect.left + 100, navRect.center.dy),
    );
    await tester.pump(const Duration(milliseconds: 600));

    // 拖到第四格中部松手
    await gesture.moveTo(
      Offset(navRect.left + navRect.width * 0.62, navRect.center.dy),
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(_shellIndex(tester), 3);
    expect(find.byType(AgoraConfigScreen), findsOneWidget);
  });

  testWidgets('顶层路由表包含分类 / 详情 / 播放 / 房间 / 扫码', (tester) async {
    final router = await _pumpApp(tester);

    final paths = <String>[
      '/category/lib1?name=%E7%94%B5%E5%BD%B1&type=movies',
      '/detail/99',
      '/player/99?isHost=true',
      '/room?code=abc&name=tom',
      '/scan',
    ];
    for (final path in paths) {
      expect(
        router.configuration.findMatch(Uri.parse(path)).isNotEmpty,
        isTrue,
        reason: '路由 $path 应可解析',
      );
    }
  });

  testWidgets('点击首页媒体库卡片进入对应分类海报墙', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {'s1': _sessionJson()},
    );
    await _pumpApp(tester, auth: auth, emby: _scrollableEmby());

    // 媒体库栏按服务端顺序展示 4 张卡片
    expect(find.byKey(const ValueKey('libraryCard_lib0')), findsOneWidget);
    expect(find.byKey(const ValueKey('libraryCard_lib3')), findsOneWidget);
    expect(find.text('媒体库'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('libraryCard_lib2')));
    await tester.pumpAndSettle();

    expect(find.byType(CategoryScreen), findsOneWidget);
    expect(find.byType(ShellNavBar), findsNothing); // 顶层路由覆盖导航
  });

  testWidgets('壳层背景回退带色渐变（N50 极简，无暗角聚光）', (
      tester,
    ) async {
      await _pumpApp(tester);

      // 700（背景方案换代）：无色源 → 渐变走默认画布 kAmbientBase；
      // 702 a′：对角三停靠 + 底部微光（明度 +0.05/色相 +12°），只有
      // Linear 渐变（无暗角聚光）。
      final layers = tester
          .widgetList<DecoratedBox>(find.descendant(
            of: find.byKey(const ValueKey('shellBackground')),
            matching: find.byType(DecoratedBox),
          ))
          .toList();
      expect(layers, isNotEmpty, reason: '回退态渲染');

      final base = layers.first.decoration! as BoxDecoration;
      expect(base.gradient, isA<LinearGradient>(), reason: '线性渐变容器（无径向暗角）');
      final g = base.gradient! as LinearGradient;
      expect(g.colors[0], ambientBoost(kAmbientBase), reason: '顶部加强区（带色提亮）');
      expect(g.colors[1], kAmbientBase);
      expect(g.colors[2], ambientGlow(kAmbientBase), reason: '底部微光（702 a′）');
      expect(g.stops, const [0.0, 0.45, 1.0], reason: 'a′ stop（45% 处回画布色）');
    });

  testWidgets('主题色写入后壳层背景保持中性平色（N41 主题色退出背景）',
      (tester) async {
    await _pumpApp(
      tester,
      settings: const AppSettings(themeColor: 0xFF22D3EE),
    );

    Color shellCanvasColor() {
      // 700：回退态画布色 = 渐变第 2 色（无色源 = 默认画布）。
      final layer = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(const ValueKey('shellBackground')),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      return ((layer.decoration! as BoxDecoration).gradient! as LinearGradient)
          .colors[1];
    }

    // N41/N46：主题色退出背景——回退画布不含主题色。
    expect(shellCanvasColor(), isNot(const Color(0xFF22D3EE)),
        reason: '无强主题色染');

    // 切到设置页，壳层背景仍存在
    await tester.tap(find.text('设置').first);
    await tester.pumpAndSettle();
    expect(shellCanvasColor(), kAmbientBase);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('TV 模式无色源时保持纯底（700 拍板换代：TV 有氛围渐变）',
      (tester) async {
    await _pumpApp(tester, settings: const AppSettings(tvMode: true));

    final layers = tester
        .widgetList<DecoratedBox>(find.descendant(
          of: find.byKey(const ValueKey('shellBackground')),
          matching: find.byType(DecoratedBox),
        ))
        .toList();
    expect(layers, isNotEmpty, reason: '全局背景层在');
    final base = layers.first.decoration! as BoxDecoration;
    final g = base.gradient! as LinearGradient;
    expect(g.colors[1], kAmbientBase,
        reason: 'TV 无色源 → 默认画布（背景方案换代：有色源时 TV 同样氛围渐变）');
  });

  testWidgets('N47 背景全局统一：push 独立路由下色场仍在（与首页同款）',
      (tester) async {
    final router = await _pumpApp(tester);

    // push 独立路由（不在 shell 内）——全局层背景须覆盖。
    router.push('/detail/42?server=srv-b');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('shellBackground')), findsOneWidget,
        reason: 'N47 全局背景层覆盖 push 路由');
    expect(find.byType(ArtworkAmbientBackground), findsOneWidget,
        reason: '700 同款沉浸式氛围背景（色场/回退语义全路由一致）');
  });

  testWidgets('detail 路由解析 server 参数注入 DetailScreen', (tester) async {
    final router = await _pumpApp(tester);

    router.push('/detail/42?server=srv-b');
    await tester.pumpAndSettle();
    final detail = tester.widget<DetailScreen>(find.byType(DetailScreen));
    expect(detail.itemId, '42');
    expect(detail.serverId, 'srv-b');
    expect(detail.aggregate, isFalse);
    router.pop();
    await tester.pumpAndSettle();

    router.push('/detail/42?server=srv-b&aggregate=true');
    await tester.pumpAndSettle();
    final aggregateDetail =
        tester.widget<DetailScreen>(find.byType(DetailScreen));
    expect(aggregateDetail.aggregate, isTrue);
    router.pop();
    await tester.pumpAndSettle();

    // player 依赖 libmdk FFI 无法在测试环境挂载，仅断言路由可解析
    // （builder 以 queryParameters['server'] 注入 PlayerScreen.serverId）
    expect(
      router.configuration
          .findMatch(Uri.parse('/player/42?server=srv-b'))
          .isNotEmpty,
      isTrue,
    );
  });

  testWidgets('首页聚合搜索：结果带服务器名，点击不切换激活服务器进详情', (tester) async {
    final serverA = _serverConfig('a', name: '服务器甲');
    final serverB = _serverConfig('b', name: '服务器乙');
    final globalSearch = GlobalSearchService(
      serviceFactory: (cfg) => FakeEmbyService(
        searchResults: [
          MediaItem(
            id: '${cfg.id}-1',
            name: '${cfg.serverName}的影片',
            type: 'Movie',
          ),
        ],
      ),
    );
    final router = await _pumpApp(
      tester,
      serverList: [serverA, serverB],
      currentServer: serverA,
      globalSearch: globalSearch,
    );

    // 首页搜索入口（需要已认证的当前服务器）
    await tester.tap(findTintableIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '影片');
    await tester.pump(const Duration(milliseconds: 320)); // 搜索防抖到期
    await tester.pumpAndSettle();

    // 两台服务器的结果都出现；服务器名在左栏筛选片与卡片角标
    expect(find.text('服务器甲的影片'), findsOneWidget);
    expect(find.text('服务器乙的影片'), findsOneWidget);
    expect(find.text('服务器乙'), findsWidgets, reason: '左栏筛选片 + 卡片角标');
    expect(find.text('全部'), findsOneWidget, reason: '左栏顶部全部筛选片');

    // 点击另一台服务器的结果：携带 server 参数进详情，激活服务器不切换
    await tester.tap(find.text('服务器乙的影片'));
    await tester.pumpAndSettle();

    final detail = tester.widget<DetailScreen>(find.byType(DetailScreen));
    expect(detail.serverId, 'b');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DetailScreen)),
    );
    expect(container.read(embyConfigProvider)?.id, 'a',
        reason: 'Q1=B：搜索不切换激活服务器');

    router.pop();
    await tester.pumpAndSettle();
  });
}
