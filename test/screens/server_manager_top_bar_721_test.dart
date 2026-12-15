import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/tv_device.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/tv_sync_provider.dart';
import 'package:himi_syncwatch/screens/servers/server_manager_screen.dart';
import 'package:himi_syncwatch/services/tv_sync/paired_tv_store.dart';
import 'package:himi_syncwatch/widgets/round_icon_button.dart';
import 'package:himi_syncwatch/widgets/tv/tv_remote_shell.dart';

import '../helpers/test_fakes.dart';

/// 721：资源页顶栏守卫——圆钮行（图标沿用现有的）+ 主题色实心「添加」+
/// 类型 Tab 筛选（全部/Emby/飞牛影视）；TV 版不改（拍板）。

EmbyServerConfig _server(String id, String name, String type) =>
    EmbyServerConfig(
      id: id,
      serverUrl: 'https://$id',
      serverName: name,
      serverId: id,
      username: 'u',
      accessToken: 'tok',
      userId: 'uid',
      serverType: type,
    );

class _NoStore extends PairedTvStore {
  @override
  Future<PairedTv?> load() async => null;

  @override
  Future<void> save(PairedTv tv) async {}

  @override
  Future<void> clear() async {}
}

Future<void> _pump(
  WidgetTester tester, {
  List<EmbyServerConfig> servers = const [],
  bool tvMode = false,
  bool tvSyncEnabled = false,
}) async {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith((ref) => FakeSettingsNotifier(
          AppSettings(tvMode: tvMode, tvSyncEnabled: tvSyncEnabled))),
      embyAuthServiceProvider.overrideWith((ref) => FakeEmbyAuthService()),
      embyServerListProvider
          .overrideWith((ref) => EmbyServerListNotifier()..setList(servers)),
      tvDiscoveryProvider
          .overrideWith((ref) => FakeTvDiscoveryNotifier(<String, TvDeviceInfo>{})),
      pairedTvProvider
          .overrideWith((ref) => PairedTvNotifier(store: _NoStore())),
    ],
  );
  addTearDown(container.dispose);

  final router = GoRouter(
    initialLocation: '/servers',
    routes: [
      GoRoute(path: '/servers', builder: (_, __) => const ServerManagerScreen()),
      GoRoute(
        path: '/',
        builder: (_, __) =>
            const Scaffold(body: Center(child: Text('首页替身'))),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      theme: ThemeData(brightness: Brightness.dark),
      routerConfig: router,
      builder: (context, child) =>
          TvRemoteShell(child: child ?? const SizedBox.shrink()),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  final twoTypes = [
    _server('e1', 'Emby服', ServerTypes.emby),
    _server('f1', '飞牛服', ServerTypes.fnos),
  ];

  group('723 顶栏裸图标（图标沿用现有的，＋白色去圆）', () {
    testWidgets('四钮为裸 IconButton（白色图标，无圆形包裹），＋白色',
        (tester) async {
      await _pump(tester, servers: twoTypes);

      final btns = tester.widgetList<IconButton>(find.byType(IconButton));
      // 顶栏裸图标：视图切换/刷新/添加（tvSync 关无 TV 钮）。
      final topBtns = btns
          .where((b) => b.tooltip == '网格视图' ||
              b.tooltip == '列表视图' ||
              b.tooltip == '刷新延迟与计数' ||
              b.tooltip == '添加服务器')
          .toList();
      expect(topBtns.length, greaterThanOrEqualTo(3));

      for (final b in topBtns) {
        // IconButton.icon 直接就是 Icon widget（723 裸图标实现）。
        expect(b.icon, isA<Icon>(), reason: '顶栏应为裸图标');
        expect((b.icon as Icon).color, Colors.white,
            reason: '顶栏图标应为白色裸图标');
      }
      // 723：不再有圆形包裹——顶栏裸 IconButton 内无 BoxDecoration 圆底。
      expect(topBtns.every((b) => b.icon != null), isTrue);
    });

    testWidgets('「TV 设备」钮在同步到 TV 开启时出现', (tester) async {
      await _pump(tester, servers: twoTypes, tvSyncEnabled: true);
      expect(
        find.byWidgetPredicate(
            (w) => w is RoundIconButton && w.icon == Icons.tv),
        findsOneWidget,
      );
    });

    testWidgets('「TV 设备」钮在同步到 TV 关闭时不出现', (tester) async {
      await _pump(tester, servers: twoTypes);
      expect(
        find.byWidgetPredicate(
            (w) => w is RoundIconButton && w.icon == Icons.tv),
        findsNothing,
      );
    });
  });

  group('721 类型 Tab 行（全部/Emby/飞牛影视）——位于顶栏下方内容区', () {
    testWidgets('按已配置类型出 Tab（含「全部」），位于顶栏下方', (tester) async {
      await _pump(tester, servers: twoTypes);

      expect(find.byKey(const ValueKey('serverTypeTab_all')), findsOneWidget);
      expect(find.byKey(const ValueKey('serverTypeTab_emby')), findsOneWidget);
      expect(find.byKey(const ValueKey('serverTypeTab_fnos')), findsOneWidget);

      // 722：Tab 行在顶栏**下方**（内容区），不再属于 AppBar。
      final tabTop = tester
          .getTopLeft(find.byKey(const ValueKey('serverTypeTab_all')))
          .dy;
      final appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
      expect(tabTop, greaterThanOrEqualTo(appBarBottom - 1),
          reason: '分类行必须在顶栏下方，不能再占顶栏高度');
    });

    testWidgets('只配 Emby 时不出飞牛 Tab', (tester) async {
      await _pump(tester, servers: [_server('e1', 'Emby服', ServerTypes.emby)]);

      expect(find.byKey(const ValueKey('serverTypeTab_emby')), findsOneWidget);
      expect(find.byKey(const ValueKey('serverTypeTab_fnos')), findsNothing);
    });

    testWidgets('点「Emby」只显示 Emby 分区，飞牛分区整段消失（分类隔离）',
        (tester) async {
      await _pump(tester, servers: twoTypes);

      expect(find.text('Emby服'), findsOneWidget);
      expect(find.text('飞牛服'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('serverTypeTab_emby')));
      await tester.pumpAndSettle();
      expect(find.text('Emby服'), findsOneWidget);
      expect(find.text('飞牛服'), findsNothing, reason: 'Emby 分类不应有飞牛条目');
      expect(
          find.image(const AssetImage('assets/brand/fnos.png')),
          findsNothing,
          reason: '722 空分区整段隐藏——「Emby 分类里出现飞牛相关」回潮');
      expect(find.text('暂无飞牛影视 FnNas'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('serverTypeTab_fnos')));
      await tester.pumpAndSettle();
      expect(find.text('飞牛服'), findsOneWidget);
      expect(find.text('Emby服'), findsNothing, reason: '飞牛分类不应有 Emby 条目');
      // 分区标题带类型 logo（Image.asset）——空分区整段隐藏后 logo 也应消失。
      expect(
          find.image(const AssetImage('assets/brand/emby.png')),
          findsNothing,
          reason: '722 飞牛分类里不应再出现 Emby 分区标题（含其 logo）');

      await tester.tap(find.byKey(const ValueKey('serverTypeTab_all')));
      await tester.pumpAndSettle();
      expect(find.text('Emby服'), findsOneWidget);
      expect(find.text('飞牛服'), findsOneWidget);
    });
  });

  group('721 TV 版不改', () {
    testWidgets('TV 模式无类型 Tab 行（旧顶栏）', (tester) async {
      await _pump(tester, servers: twoTypes, tvMode: true);

      expect(find.byKey(const ValueKey('serverTypeTab_all')), findsNothing);
    });
  });
}
