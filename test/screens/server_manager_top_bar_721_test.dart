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

  group('721 圆钮行（图标沿用现有的：视图切换/刷新/添加）', () {
    testWidgets('三钮齐备，「添加」为主题色实心', (tester) async {
      await _pump(tester, servers: twoTypes);

      // 图标沿用：视图切换（view_module/view_list）+ 刷新。
      expect(
        find.byWidgetPredicate((w) =>
            w is RoundIconButton &&
            (w.icon == Icons.view_module || w.icon == Icons.view_list)),
        findsOneWidget,
        reason: '视图切换按钮（沿用现有图标）缺失',
      );
      expect(
        find.byWidgetPredicate(
            (w) => w is RoundIconButton && w.icon == Icons.refresh),
        findsOneWidget,
      );
      // 「添加」= 主题色实心圆（主操作）。
      final add = tester.widget<RoundIconButton>(find.byWidgetPredicate(
          (w) => w is RoundIconButton && w.icon == Icons.add));
      expect(add.solid, isTrue, reason: '添加钮应为主题色实心圆');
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

  group('721 类型 Tab 行（全部/Emby/飞牛影视）', () {
    testWidgets('按已配置类型出 Tab（含「全部」）', (tester) async {
      await _pump(tester, servers: twoTypes);

      expect(find.byKey(const ValueKey('serverTypeTab_all')), findsOneWidget);
      expect(find.byKey(const ValueKey('serverTypeTab_emby')), findsOneWidget);
      expect(find.byKey(const ValueKey('serverTypeTab_fnos')), findsOneWidget);
    });

    testWidgets('只配 Emby 时不出飞牛 Tab', (tester) async {
      await _pump(tester, servers: [_server('e1', 'Emby服', ServerTypes.emby)]);

      expect(find.byKey(const ValueKey('serverTypeTab_emby')), findsOneWidget);
      expect(find.byKey(const ValueKey('serverTypeTab_fnos')), findsNothing);
    });

    testWidgets('点「Emby」筛选：飞牛分组消失，再点「全部」恢复', (tester) async {
      await _pump(tester, servers: twoTypes);

      expect(find.text('Emby服'), findsOneWidget);
      expect(find.text('飞牛服'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('serverTypeTab_emby')));
      await tester.pumpAndSettle();
      expect(find.text('Emby服'), findsOneWidget);
      expect(find.text('飞牛服'), findsNothing, reason: 'Emby 筛选后飞牛组应隐藏');

      await tester.tap(find.byKey(const ValueKey('serverTypeTab_all')));
      await tester.pumpAndSettle();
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
