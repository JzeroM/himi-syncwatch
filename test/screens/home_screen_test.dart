import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_counts.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/hero_ratings_provider.dart';
import 'package:himi_syncwatch/providers/playback_report_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/home/home_screen.dart';
import 'package:himi_syncwatch/screens/home/tmdb_home_view.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/utils/gallery_picker.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/home_hero_carousel.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';

import '../helpers/test_fakes.dart';
import '../helpers/tintable_finder.dart';

Map<String, dynamic> _sessionJson({
  required String id,
  required String serverId,
  required String serverUrl,
  String name = '家庭NAS',
}) {
  return {
    'id': id,
    'serverId': serverId,
    'serverUrl': serverUrl,
    'serverName': name,
    'userId': 'uid',
    'username': 'user',
    'accessToken': 'token',
  };
}

Future<ProviderContainer> _pumpScreen(
  WidgetTester tester, {
  FakeEmbyAuthService? auth,
  FakeEmbyService? emby,
  EmbyService Function(EmbyServerConfig server)? serviceFactory,
  AppSettings settings = const AppSettings(homeCarousel: false),
  Future<String?> Function()? qrScan,
  Future<String?> Function()? imageScan,
}) async {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith((ref) => FakeSettingsNotifier(settings)),
      embyAuthServiceProvider
          .overrideWith((ref) => auth ?? FakeEmbyAuthService()),
      embyServiceProvider.overrideWith((ref) => emby ?? FakeEmbyService()),
      heroRatingsServiceProvider.overrideWithValue(fakeHeroRatingsService()),
      if (serviceFactory != null)
        embyServiceFactoryProvider.overrideWithValue(serviceFactory),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: HomeScreen(qrScan: qrScan, imageScan: imageScan),
      ),
    ),
  );
    await tester.pumpAndSettle();
  // 698 N43：统一消化 hero tone 提取的 2.5s 超时 Timer（fakeAsync pending
  // 断言防护）。
  await tester.pump(const Duration(milliseconds: 2600)); return container;
}

BoxDecoration _bgDecoration(WidgetTester tester) {
  final container =
      tester.widget<AnimatedContainer>(find.byKey(const Key('homeBackground')));
  return container.decoration! as BoxDecoration;
}

/// 包裹指定图标的玻璃容器（椭圆胶囊）。
/// 705：图标换自绘 PNG 后 Material Icon / TintableIcon 双模定位。
Finder _capsuleOf(IconData icon) {
  final target = find.byIcon(icon).evaluate().isNotEmpty
      ? find.byIcon(icon)
      : findTintableIcon(icon);
  return find.ancestor(
    of: target,
    matching: find.byType(GlassContainer),
  );
}

/// 手工构造可被 `RoomCode.decode` 解析的合法房间码（不依赖 token 生成）。
String _validRoomCode() => 'HIMI:${base64Url.encode(utf8.encode(jsonEncode({
          'v': 1,
          'appId': 'a' * 32,
          'channel': 'himi_test',
          't': <dynamic>[],
        })))}';

/// 等 SnackBar 的 5 秒自动消失计时器走完，避免挂起 timer。
Future<void> _settleSnackbars(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

/// getLibraries 挂起在 [gate] 上的 Fake：模拟慢服务器（迟到结果竞态用）。
class _GatedFakeService extends FakeEmbyService {
  _GatedFakeService({
    required super.libraries,
    required super.items,
    required this.gate,
  });

  final Future<void> gate;

  @override
  Future<List<LibraryFolder>> getLibraries() async {
    await gate;
    return libraries;
  }
}

/// getItemCounts 永不返回的 Fake：验证首页首屏不被统计计数阻塞。
class _PendingCountsFakeService extends FakeEmbyService {
  _PendingCountsFakeService({
    required super.libraries,
    required super.items,
  });

  @override
  Future<MediaCounts?> getItemCounts() => Completer<MediaCounts?>().future;
}

/// 可变续播列表 Fake：验证 revision 变化后首页重取「继续观看」。
class _MutableResumeFakeService extends FakeEmbyService {
  _MutableResumeFakeService({
    required super.libraries,
    required super.items,
    required this.resume,
  });

  List<MediaItem> resume;
  int resumeCalls = 0;

  @override
  Future<List<MediaItem>> getResumeItems({int limit = 12}) async {
    resumeCalls++;
    return resume;
  }
}

LibraryFolder _lib(String id, String name) => LibraryFolder(
      id: id,
      name: name,
      collectionType: 'movies',
      posterUrl: '',
    );

void main() {
  testWidgets('无服务器时显示引导到资源标签的空态', (tester) async {
    await _pumpScreen(tester);

    expect(find.text('暂无服务器'), findsOneWidget);
    expect(
      find.text('请到「资源」标签添加服务器'),
      findsOneWidget,
    );
  });

  testWidgets('不再使用侧边栏与菜单按钮', (tester) async {
    await _pumpScreen(tester);

    expect(find.byType(Drawer), findsNothing);
    expect(find.byIcon(Icons.menu), findsNothing);
  });

  FakeEmbyAuthService _oneServerAuth() => FakeEmbyAuthService(
        serverIds: ['s1'],
        sessions: {
          's1':
              _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
        },
      );

  testWidgets('首页加载失败：显示「加载失败」+ 重试（v1.2.19 不再是空白）', (tester) async {
    final emby = FakeEmbyService()..failLibraries = true;
    await _pumpScreen(tester, auth: _oneServerAuth(), emby: emby);

    expect(find.text('加载失败'), findsOneWidget);
    expect(find.byKey(const Key('homeRetryButton')), findsOneWidget);
    expect(find.text('暂无内容'), findsNothing);
    // 首次 + 自动重试一次
    expect(emby.librariesCalls, 2);
  });

  testWidgets('首页首次失败自动重试一次，成功即正常显示（v1.2.19）', (tester) async {
    final emby = FakeEmbyService(
      libraries: [_lib('lib1', '电影')],
      items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
    )..librariesFailTimes = 1;
    await _pumpScreen(tester, auth: _oneServerAuth(), emby: emby);

    expect(find.text('加载失败'), findsNothing);
    expect(find.text('影片1'), findsWidgets);
    expect(emby.librariesCalls, 2);
  });

  testWidgets('首页服务器正常但无媒体库：显示「暂无内容」空态（v1.2.19）', (tester) async {
    await _pumpScreen(tester, auth: _oneServerAuth(), emby: FakeEmbyService());

    expect(find.text('暂无内容'), findsOneWidget);
    expect(find.text('加载失败'), findsNothing);
    expect(find.byKey(const Key('homeEmptyRefreshButton')), findsOneWidget);
  });

  testWidgets('首页 _init 异常（安全存储）：错误态而非永久转圈（v1.2.19）', (tester) async {
    final auth = FakeEmbyAuthService()..failListServerIds = true;
    await _pumpScreen(tester, auth: auth);

    expect(find.text('加载失败'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('首页错误态点「重试」恢复内容（v1.2.19）', (tester) async {
    final emby = FakeEmbyService(
      libraries: [_lib('lib1', '电影')],
      items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
    )..failLibraries = true;
    await _pumpScreen(tester, auth: _oneServerAuth(), emby: emby);
    expect(find.text('加载失败'), findsOneWidget);

    emby.failLibraries = false;
    await tester.tap(find.byKey(const Key('homeRetryButton')));
    await tester.pumpAndSettle();

    expect(find.text('加载失败'), findsNothing);
    expect(find.text('影片1'), findsWidgets);
  });

  testWidgets('TV 模式首页不渲染顶栏（标题/搜索/房间上移壳层顶栏）', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    await _pumpScreen(
      tester,
      auth: auth,
      settings: const AppSettings(tvMode: true),
      emby: FakeEmbyService(
        libraries: [_lib('lib1', '电影')],
        items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
      ),
    );

    // 顶栏职责全部由壳层 TvTopNavBar 承担，首页自身无 AppBar 与入口按钮
    expect(find.byType(AppBar), findsNothing);
    expect(find.byIcon(Icons.search), findsNothing);
    expect(find.byIcon(Icons.meeting_room_outlined), findsNothing);
    expect(find.text('家庭NAS'), findsNothing);
    // 正常加载内容
    expect(find.byType(RefreshIndicator), findsOneWidget);
  });

  testWidgets('顶栏无通栏玻璃条，仅标题与操作两个玻璃椭圆', (tester) async {
    await _pumpScreen(tester);

    expect(find.byType(GlassBackdrop), findsNothing);
    expect(find.byType(GlassContainer), findsNWidgets(2));
    expect(find.text('HIMI'), findsOneWidget);
    // 空态标题同样被玻璃椭圆包裹
    expect(_capsuleOf(Icons.dns_outlined), findsOneWidget);
    // 顶栏两个椭圆都不绘制黑色悬浮投影
    for (final capsule
        in tester.widgetList<GlassContainer>(find.byType(GlassContainer))) {
      expect(capsule.showShadow, isFalse);
    }
  });

  testWidgets('已有服务器时顶栏两个玻璃椭圆同样无悬浮投影', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    await _pumpScreen(tester, auth: auth);

    final capsules = tester.widgetList<GlassContainer>(
      find.byType(GlassContainer),
    );
    expect(capsules.length, 2);
    for (final capsule in capsules) {
      expect(capsule.showShadow, isFalse);
    }
  });

  testWidgets('已有服务器时加载媒体库且不报错', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final container = await _pumpScreen(
      tester,
      auth: auth,
      emby: FakeEmbyService(
        libraries: [_lib('lib1', '电影')],
        items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
      ),
    );

    expect(container.read(embyConfigProvider)?.serverName, '家庭NAS');
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(find.text('重试'), findsNothing);
    expect(findTintableIcon(Icons.search), findsOneWidget);
  });

  testWidgets('TMDB 首页启动时不预加载 Emby 媒体', (tester) async {
    final emby = FakeEmbyService();
    await _pumpScreen(
      tester,
      auth: _oneServerAuth(),
      emby: emby,
      settings: const AppSettings(
        homeCarousel: false,
        homeSourceMode: 'tmdb',
      ),
    );

    expect(find.byType(TmdbHomeView), findsOneWidget);
    expect(emby.librariesCalls, 0, reason: 'TMDB 模式不应同时请求 Emby 首页数据');
  });

  testWidgets('计数挂起时分类已渲染（首屏不被统计阻塞）', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = _PendingCountsFakeService(
      libraries: [_lib('lib1', '电影库')],
      items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
    );
    await _pumpScreen(tester, auth: auth, emby: emby);

    // 分类已出：内容不被 getItemCounts 阻塞
    expect(find.text('电影库'), findsWidgets);
    // 计数仍挂起 → 统计面板尚未渲染
    expect(find.byKey(const ValueKey('statsPanel')), findsNothing);
  });

  testWidgets('有续播条目时渲染「继续观看」栏，无则不渲染', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: [_lib('lib1', '电影库')],
      items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
      resumeItems: [
        MediaItem(
          id: 'r1',
          name: '续播电影',
          type: 'Movie',
          year: '2026',
          playbackPositionMs: 169000,
          playedPercentage: 20,
        ),
      ],
    );
    await _pumpScreen(tester, auth: auth, emby: emby);

    expect(find.text('继续观看'), findsOneWidget);
    expect(find.byKey(const ValueKey('continueCard_r1')), findsOneWidget);
  });

  testWidgets('无续播条目时不渲染「继续观看」栏', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: [_lib('lib1', '电影库')],
      items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
    );
    await _pumpScreen(tester, auth: auth, emby: emby);

    expect(find.text('继续观看'), findsNothing);
  });

  testWidgets('续播修订号变化后「继续观看」栏即时重取', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = _MutableResumeFakeService(
      libraries: [_lib('lib1', '电影库')],
      items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
      resume: [
        MediaItem(
          id: 'r1',
          name: '续播电影',
          type: 'Movie',
          playbackPositionMs: 1000,
          playedPercentage: 20,
        ),
      ],
    );
    final container = await _pumpScreen(tester, auth: auth, emby: emby);
    expect(find.byKey(const ValueKey('continueCard_r1')), findsOneWidget);

    // 模拟播放停止上报：服务器续播清空 + bump revision
    emby.resume = [];
    container.read(resumeRevisionProvider.notifier).state++;
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('continueCard_r1')), findsNothing);
    expect(find.text('继续观看'), findsNothing);
    expect(emby.resumeCalls, greaterThanOrEqualTo(2), reason: 'revision 变化应重取');
  });

  testWidgets('乐观隐藏集合中的续播条目立即从栏中移除', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = _MutableResumeFakeService(
      libraries: [_lib('lib1', '电影库')],
      items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
      resume: [
        MediaItem(
          id: 'r1',
          name: '续播电影',
          type: 'Movie',
          playbackPositionMs: 1000,
          playedPercentage: 20,
        ),
      ],
    );
    final container = await _pumpScreen(tester, auth: auth, emby: emby);
    expect(find.byKey(const ValueKey('continueCard_r1')), findsOneWidget);

    // 点「重播」→ 乐观隐藏该条 → 首页立即移除（无需等上报/刷新）
    container.read(resumeOptimisticHiddenProvider.notifier).state = {'r1'};
    await tester.pump();

    expect(find.byKey(const ValueKey('continueCard_r1')), findsNothing);
    expect(find.text('继续观看'), findsNothing);
  });

  testWidgets('标题显示当前服务器名并可下拉切换', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1', 's2'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
        's2': _sessionJson(
          id: 'srv_b',
          serverId: 's2',
          serverUrl: 'https://b',
          name: '备用服务器',
        ),
      },
    );
    final container = await _pumpScreen(tester, auth: auth);

    // 标题为当前服务器名
    expect(find.text('家庭NAS'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_drop_down), findsOneWidget);

    // 点击标题弹出服务器下拉
    await tester.tap(find.text('家庭NAS'));
    await tester.pumpAndSettle();
    expect(find.text('备用服务器'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsWidgets);

    // 选择另一台服务器完成切换
    await tester.tap(find.text('备用服务器'));
    await tester.pumpAndSettle();

    expect(container.read(embyConfigProvider)?.id, 'srv_b');
    expect(auth.selectedServerId, 'srv_b');
    expect(find.text('备用服务器'), findsOneWidget);
  });

  testWidgets('按 server_order 加载服务器顺序，不在序的排尾部（v1.1.236）', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1', 's2'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
        's2': _sessionJson(
          id: 'srv_b',
          serverId: 's2',
          serverUrl: 'https://b',
          name: '备用服务器',
        ),
      },
    )..serverOrder = ['srv_b', 'srv_a'];
    final container = await _pumpScreen(tester, auth: auth);

    final ids =
        container.read(embyServerListProvider).map((s) => s.id).toList();
    expect(ids, ['srv_b', 'srv_a']);
  });

  testWidgets('server_order 里不存在的新服务器排尾部（v1.1.236）', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1', 's2'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
        's2': _sessionJson(
          id: 'srv_b',
          serverId: 's2',
          serverUrl: 'https://b',
          name: '备用服务器',
        ),
      },
    )..serverOrder = ['srv_b']; // srv_a 不在序里 → 排尾部
    final container = await _pumpScreen(tester, auth: auth);

    final ids =
        container.read(embyServerListProvider).map((s) => s.id).toList();
    expect(ids, ['srv_b', 'srv_a']);
  });

  testWidgets('无 server_order 时保持存储顺序（v1.1.236）', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1', 's2'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
        's2': _sessionJson(
          id: 'srv_b',
          serverId: 's2',
          serverUrl: 'https://b',
          name: '备用服务器',
        ),
      },
    );
    final container = await _pumpScreen(tester, auth: auth);

    final ids =
        container.read(embyServerListProvider).map((s) => s.id).toList();
    expect(ids, ['srv_a', 'srv_b']);
  });

  testWidgets('切换服务器后首页内容跟随切换到新服务器数据', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1', 's2'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
        's2': _sessionJson(
          id: 'srv_b',
          serverId: 's2',
          serverUrl: 'https://b',
          name: '备用服务器',
        ),
      },
    );
    final fakeA = FakeEmbyService(
      libraries: [_lib('lbA', 'A库')],
      items: [MediaItem(id: 'ma', name: '影片A', type: 'Movie')],
    );
    final fakeB = FakeEmbyService(
      libraries: [_lib('lbB', 'B库')],
      items: [MediaItem(id: 'mb', name: '影片B', type: 'Movie')],
    );
    final container = await _pumpScreen(
      tester,
      auth: auth,
      emby: fakeA,
      serviceFactory: (server) => server.id == 'srv_b' ? fakeB : fakeA,
    );

    expect(find.text('A库'), findsWidgets);
    expect(find.text('B库'), findsNothing);

    // 顶栏下拉切到备用服务器
    await tester.tap(find.text('家庭NAS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('备用服务器'));
    await tester.pumpAndSettle();

    expect(container.read(embyConfigProvider)?.id, 'srv_b');
    // 内容必须跟随切换（竞态修复守护：不能仍是旧服务器数据）
    expect(find.text('B库'), findsWidgets);
    expect(find.text('A库'), findsNothing);
  });

  testWidgets('快速切换时迟到的旧服务器结果不覆盖新内容', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1', 's2'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
        's2': _sessionJson(
          id: 'srv_b',
          serverId: 's2',
          serverUrl: 'https://b',
          name: '备用服务器',
        ),
      },
    );
    final fakeA = FakeEmbyService(
      libraries: [_lib('lbA', 'A库')],
      items: [MediaItem(id: 'ma', name: '影片A', type: 'Movie')],
    );
    final gateB = Completer<void>();
    final fakeB = _GatedFakeService(
      libraries: [_lib('lbB', 'B库')],
      items: [MediaItem(id: 'mb', name: '影片B', type: 'Movie')],
      gate: gateB.future,
    );
    final container = await _pumpScreen(
      tester,
      auth: auth,
      emby: fakeA,
      serviceFactory: (server) => server.id == 'srv_b' ? fakeB : fakeA,
    );

    expect(find.text('A库'), findsWidgets);

    // 切到 B（慢服务器，请求挂起，spinner 转动中不能 pumpAndSettle）
    await tester.tap(find.text('家庭NAS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('备用服务器'));
    // 下拉关闭动画需两帧推进走完（spinner 转动中不能 pumpAndSettle）
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));

    // 趁 B 加载中切回 A（A 立即返回）
    await tester.tap(find.text('备用服务器'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('家庭NAS'));
    await tester.pumpAndSettle();

    expect(container.read(embyConfigProvider)?.id, 'srv_a');
    expect(find.text('A库'), findsWidgets);

    // B 的迟到结果此刻返回，必须被丢弃
    gateB.complete();
    await tester.pumpAndSettle();

    expect(find.text('A库'), findsWidgets);
    expect(find.text('B库'), findsNothing);
  });

  testWidgets('服务器标题与顶部操作按钮各包进玻璃椭圆', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    await _pumpScreen(tester, auth: auth);

    // 标题（服务器名）被玻璃椭圆包裹
    expect(_capsuleOf(Icons.dns_outlined), findsOneWidget);
    expect(_capsuleOf(Icons.arrow_drop_down), findsOneWidget);

    // 房间（合并后）/ 搜索两个按钮同属一个玻璃椭圆
    final search = tester.widgetList(_capsuleOf(Icons.search)).first;
    final room =
        tester.widgetList(_capsuleOf(Icons.meeting_room_outlined)).first;
    expect(identical(search, room), isTrue);
  });

  testWidgets('服务器下拉为锚定标题的玻璃弹出层', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1', 's2'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
        's2': _sessionJson(
          id: 'srv_b',
          serverId: 's2',
          serverUrl: 'https://b',
          name: '备用服务器',
        ),
      },
    );
    await _pumpScreen(tester, auth: auth);

    expect(find.byType(GlassContainer), findsNWidgets(2));

    await tester.tap(find.text('家庭NAS'));
    await tester.pumpAndSettle();

    // 弹出层本身也是玻璃容器（标题胶囊 + 操作胶囊 + 下拉层 = 3）
    expect(find.byType(GlassContainer), findsNWidgets(3));
    expect(find.text('备用服务器'), findsOneWidget);

    // 点击遮罩关闭
    await tester.tapAt(const Offset(400, 560));
    await tester.pumpAndSettle();
    expect(find.byType(GlassContainer), findsNWidgets(2));
  });

  testWidgets('房间按钮弹出玻璃卡片，加入房间分流到房间码弹窗', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    await _pumpScreen(tester, auth: auth);

    await tester.tap(find.byIcon(Icons.meeting_room_outlined));
    await tester.pumpAndSettle();

    // 玻璃卡片含创建/加入两行
    expect(find.byType(Dialog), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(GlassContainer),
      ),
      findsOneWidget,
    );
    expect(find.text('创建房间'), findsOneWidget);
    expect(find.text('加入房间'), findsOneWidget);
    expect(find.text('开一局同步观影'), findsOneWidget);
    expect(find.text('粘贴或扫码加入'), findsOneWidget);

    // 选择加入房间 → 打开房间码弹窗
    await tester.tap(find.text('加入房间'));
    await tester.pumpAndSettle();
    expect(find.text('粘贴房间码'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
  });

  testWidgets('扫码返回后房间码写回输入框，昵称为空时留在弹窗提示', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final code = _validRoomCode();
    await _pumpScreen(tester, auth: auth, qrScan: () async => code);

    await tester.tap(find.byIcon(Icons.meeting_room_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入房间'));
    await tester.pumpAndSettle();
    expect(find.text('粘贴房间码'), findsOneWidget);

    await tester.tap(find.text('扫码加入'));
    await tester.pumpAndSettle();

    // 扫码码写回输入框，弹窗保持打开并提示补昵称（不再丢失房间码）
    final codeField = tester.widget<TextField>(find.byType(TextField).at(0));
    expect(codeField.controller!.text, code);
    expect(find.text('粘贴房间码'), findsOneWidget);
    expect(find.text('已扫描到房间码，请填写昵称后加入'), findsOneWidget);
    await _settleSnackbars(tester);
  });

  testWidgets('Windows 无相机：扫码加入直接使用图片解码结果（不进相机页）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final auth = FakeEmbyAuthService(
        serverIds: ['s1'],
        sessions: {
          's1':
              _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
        },
      );
      final code = _validRoomCode();
      var cameraScans = 0;
      await _pumpScreen(
        tester,
        auth: auth,
        qrScan: () async {
          cameraScans++;
          return null;
        },
        imageScan: () async => code,
      );

      await tester.tap(find.byIcon(Icons.meeting_room_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('加入房间'));
      await tester.pumpAndSettle();
      // 631：Windows/鸿蒙 无相机扫码实现，按钮文案改为「从相册选图」。
      await tester.tap(find.text('从相册选图'));
      await tester.pumpAndSettle();

      final codeField = tester.widget<TextField>(find.byType(TextField).at(0));
      expect(codeField.controller!.text, code);
      expect(find.text('已扫描到房间码，请填写昵称后加入'), findsOneWidget);
      expect(cameraScans, 0, reason: 'Windows 不应再走相机扫码');
      expect(find.text('将二维码放入框内自动扫描'), findsNothing);
      await _settleSnackbars(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('631 鸿蒙：与 Windows 同走相册选图（不进相机页）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    GalleryPicker.debugIsOhosOverride = true;
    try {
      final auth = FakeEmbyAuthService(
        serverIds: ['s1'],
        sessions: {
          's1':
              _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
        },
      );
      final code = _validRoomCode();
      var cameraScans = 0;
      await _pumpScreen(
        tester,
        auth: auth,
        qrScan: () async {
          cameraScans++;
          return null;
        },
        imageScan: () async => code,
      );

      await tester.tap(find.byIcon(Icons.meeting_room_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('加入房间'));
      await tester.pumpAndSettle();

      // 鸿蒙没有 image_picker / mobile_scanner 实现，文案应为「从相册选图」。
      expect(find.text('从相册选图'), findsOneWidget);
      expect(find.text('扫码加入'), findsNothing);

      await tester.tap(find.text('从相册选图'));
      await tester.pumpAndSettle();

      final codeField = tester.widget<TextField>(find.byType(TextField).at(0));
      expect(codeField.controller!.text, code);
      expect(cameraScans, 0, reason: '鸿蒙不应走相机扫码');
      await _settleSnackbars(tester);
    } finally {
      GalleryPicker.debugIsOhosOverride = null;
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('码与昵称齐全时点加入关闭弹窗并发起进房路由', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    await _pumpScreen(tester, auth: auth);

    await tester.tap(find.byIcon(Icons.meeting_room_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入房间'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), _validRoomCode());
    await tester.enterText(find.byType(TextField).at(1), '小明');
    await tester.tap(find.text('加入'));
    await tester.pump();

    // 成功分支先关弹窗再 push /player/_（测试环境无 GoRouter/无法挂载
    // PlayerScreen，此处以 takeException 证明进房调用已发生）
    final exception = tester.takeException();
    expect(exception, isNotNull);
    expect(exception.toString(), contains('GoRouter'));
    await tester.pumpAndSettle();
    expect(find.text('粘贴房间码'), findsNothing);
  });

  testWidgets('房间卡片中创建房间，声网未配置时给出提示', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    await _pumpScreen(tester, auth: auth);

    await tester.tap(find.byIcon(Icons.meeting_room_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建房间'));
    await tester.pumpAndSettle();

    expect(
      find.text('请先在「声网配置」页填写 App ID 和 App Certificate'),
      findsOneWidget,
    );
  });

  testWidgets('无服务器时房间卡片创建行禁用、加入行可用', (tester) async {
    await _pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.meeting_room_outlined));
    await tester.pumpAndSettle();

    final create = tester.widget<InkWell>(
      find
          .ancestor(
            of: find.text('创建房间'),
            matching: find.byType(InkWell),
          )
          .first,
    );
    expect(create.onTap, isNull);

    final join = tester.widget<InkWell>(
      find
          .ancestor(
            of: find.text('加入房间'),
            matching: find.byType(InkWell),
          )
          .first,
    );
    expect(join.onTap, isNotNull);
  });

  testWidgets('首页媒体库栏：按服务端排序展示且过滤空库', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: const [
        LibraryFolder(
          id: 'lb2',
          name: '华语电影',
          collectionType: 'movies',
          posterUrl: '',
        ),
        LibraryFolder(
          id: 'lbEmpty',
          name: '空库',
          collectionType: 'movies',
          posterUrl: '',
        ),
        LibraryFolder(
          id: 'lb1',
          name: '动画电影',
          collectionType: 'movies',
          posterUrl: '',
        ),
      ],
      itemsByParent: {'lbEmpty': <MediaItem>[]},
      items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
    );
    await _pumpScreen(tester, auth: auth, emby: emby);

    expect(find.text('媒体库'), findsOneWidget);

    // 空库不显示，其余按服务端下发顺序（华语 → 动画）
    expect(find.byKey(const ValueKey('libraryCard_lb2')), findsOneWidget);
    expect(find.byKey(const ValueKey('libraryCard_lb1')), findsOneWidget);
    expect(find.byKey(const ValueKey('libraryCard_lbEmpty')), findsNothing);

    final first =
        tester.getTopLeft(find.byKey(const ValueKey('libraryCard_lb2')));
    final second =
        tester.getTopLeft(find.byKey(const ValueKey('libraryCard_lb1')));
    expect(first.dx, lessThan(second.dx));

    // 标题移到封面下方，不再用黑渐变盖在封面上
    final card = find.byKey(const ValueKey('libraryCard_lb2'));
    final cover = tester.getRect(
      find.descendant(of: card, matching: find.byType(EmbyImage)),
    );
    final title = tester.getRect(
      find.descendant(of: card, matching: find.text('华语电影')),
    );
    expect(title.top, greaterThanOrEqualTo(cover.bottom));

    // 卡片不包玻璃容器，顶部玻璃椭圆计数保持 2
    expect(find.byType(GlassContainer), findsNWidgets(2));
    // 下方媒体库分区与栏同时存在
    expect(find.text('华语电影'), findsWidgets);
    expect(find.text('动画电影'), findsWidgets);
  });

  testWidgets('栏序（698）：「继续观看」在「媒体库」上方', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: const [
        LibraryFolder(
          id: 'lb1',
          name: '动画电影',
          collectionType: 'movies',
          posterUrl: '',
        ),
      ],
      items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
      resumeItems: [
        MediaItem(
          id: 'r1',
          name: '续播电影',
          type: 'Movie',
          playbackPositionMs: 169000,
          playedPercentage: 20,
        ),
      ],
    );
    await _pumpScreen(tester, auth: auth, emby: emby);

    expect(find.text('继续观看'), findsOneWidget);
    expect(find.text('媒体库'), findsOneWidget);

    final resumeTop = tester.getTopLeft(find.text('继续观看'));
    final libraryTop = tester.getTopLeft(find.text('媒体库'));
    expect(
      resumeTop.dy,
      lessThan(libraryTop.dy),
      reason: '698 用户拍板：继续观看栏移到媒体库行上面',
    );
  });

  testWidgets('TV 焦点框不被裁：首页横条列表全部 Clip.none', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: const [
        LibraryFolder(
          id: 'lb1',
          name: '动画电影',
          collectionType: 'movies',
          posterUrl: '',
        ),
      ],
      items: [
        MediaItem(id: 'm1', name: '影片1', type: 'Movie'),
      ],
    );
    await _pumpScreen(tester, auth: auth, emby: emby);

    final horizontals = tester
        .widgetList<ListView>(find.byType(ListView))
        .where((w) => w.scrollDirection == Axis.horizontal)
        .toList();
    expect(horizontals, isNotEmpty, reason: '首页存在横条列表');
    for (final lv in horizontals) {
      expect(lv.clipBehavior, Clip.none,
          reason: 'TV 焦点框 1.06 放大溢出内容盒，clip 会裁掉上下边');
    }
  });

  testWidgets('分类标题行焦点环只包标题文字（不撑满整行）', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: const [
        LibraryFolder(
          id: 'lb1',
          name: '动画电影',
          collectionType: 'movies',
          posterUrl: '',
        ),
      ],
      items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
    );
    await _pumpScreen(tester, auth: auth, emby: emby);

    // 分类标题行 = TvFocusable → Row(标题 + chevron)
    final header = find.ancestor(
      of: find.byIcon(Icons.chevron_right),
      matching: find.byType(TvFocusable),
    );
    expect(header, findsOneWidget);

    // 焦点环只包住「动画电影 ›」：宽度远小于屏宽（修复前 Row 撑满整行）
    final w = tester.getSize(header).width;
    expect(w, lessThan(tester.view.physicalSize.width * 0.5));
    // 标题确实在焦点块内
    expect(
      find.descendant(of: header, matching: find.text('动画电影')),
      findsOneWidget,
    );
  });

  testWidgets('首页分类行：最近添加按 DateLastContentAdded（有新集的剧排前）', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: const [
        LibraryFolder(
          id: 'lb1',
          name: '国产剧',
          collectionType: 'tvshows',
          posterUrl: '',
        ),
      ],
      items: [
        MediaItem(
          id: 'sv1',
          name: '更新了的剧',
          type: 'Series',
          posterUrl: '',
        ),
      ],
    );
    await _pumpScreen(tester, auth: auth, emby: emby);

    expect(
      emby.lastGetItemsSortBy,
      'DateLastContentAdded',
      reason: 'DateCreated 是系列首次入库时间、有新集也不变——更新过的'
          '剧集排不到最前；DateLastContentAdded 随子集入库更新',
    );
    expect(emby.lastGetItemsSortOrder, 'Descending');
    expect(find.byKey(const ValueKey('posterCard_sv1')), findsOneWidget);
  });

  testWidgets('首页分类卡片：海报完整 2:3、标题在海报下方、带评分与集数角标', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: const [
        LibraryFolder(
          id: 'lb2',
          name: '华语电影',
          collectionType: 'movies',
          posterUrl: '',
        ),
      ],
      items: [
        MediaItem(
          id: 'm1',
          name: '测试影片',
          type: 'Movie',
          posterUrl: '',
          year: '2026',
          communityRating: 8.5,
          indexNumber: 12,
        ),
      ],
    );
    await _pumpScreen(tester, auth: auth, emby: emby);

    // 不再套黑底 Card
    expect(find.byType(Card), findsNothing);

    final card = find.byKey(const ValueKey('posterCard_m1'));
    expect(card, findsOneWidget);

    final poster = tester.getRect(
      find.descendant(of: card, matching: find.byType(EmbyImage)),
    );
    final title = tester.getRect(
      find.descendant(of: card, matching: find.text('测试影片')),
    );
    final year = tester.getRect(
      find.descendant(of: card, matching: find.text('2026')),
    );

    // 海报完整 2:3，标题与年份依次排在海报下方
    expect(poster.height, closeTo(poster.width * 1.5, 0.5));
    expect(title.top, greaterThanOrEqualTo(poster.bottom));
    expect(year.top, greaterThanOrEqualTo(title.bottom));

    // 评分在海报右下、集数在左上
    expect(
      find.descendant(of: card, matching: find.text('8.5')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('12')),
      findsOneWidget,
    );
  });

  testWidgets('首页背景透明（N44：海报氛围 wash 透出，同源零分割）', (tester) async {
    final container = await _pumpScreen(tester);

    final bg = find.byKey(const Key('homeBackground'));
    expect(bg, findsOneWidget);
    expect(container.read(settingsProvider).themeColor, isNull);

    final deco = _bgDecoration(tester);
    // N44：页面背景透明——main_shell PosterBackdrop 全屏海报 wash 透出
    //（首页与轮播同源，交界零分割）。
    expect(deco.color, Colors.transparent, reason: 'N44 页面背景透明透出 wash');
    expect(deco.gradient, isNull, reason: 'N44 页面不再自渲染渐变');
  });

  testWidgets('主题色写入后首页背景透明无强染（N44）', (
      tester,
    ) async {
      await _pumpScreen(
        tester,
        settings: const AppSettings(
            homeCarousel: false, themeColor: 0xFF6750A4),
      );
      await tester.pump();
      final container = tester.widget<AnimatedContainer>(
          find.byKey(const Key('homeBackground')));
      final deco = container.decoration as BoxDecoration;
      // N44：页面背景透明（海报 wash 透出）；主题色不染背景。
      expect(deco.color, Colors.transparent, reason: 'N44 透明透出 wash');
      expect(deco.gradient, isNull, reason: '主题色不染背景（无自渲染渐变）');
    });

  testWidgets('首页轮播开启：渲染英雄轮播 + 虚化海报背景，fields 请求 BackdropImageTags',
      (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: [_lib('lib1', '电影库')],
      items: [
        MediaItem(
          id: 'm1',
          name: '影片1',
          type: 'Movie',
          posterUrl: 'https://a/Items/m1/Images/Primary?maxHeight=400&tag=p',
          backdropUrl: 'https://a/1s.jpg',
        ),
        MediaItem(
          id: 'm2',
          name: '影片2',
          type: 'Movie',
          posterUrl: 'https://a/Items/m2/Images/Primary?maxHeight=400&tag=p',
          backdropUrl: 'https://a/2s.jpg',
        ),
      ],
    );
    await _pumpScreen(
      tester,
      auth: auth,
      emby: emby,
      settings: const AppSettings(homeCarousel: true),
    );

    final carousel = tester.widget<HomeHeroCarousel>(
      find.byType(HomeHeroCarousel),
    );
    expect(carousel.items, isNotEmpty);
    expect(
      carousel.items.every(
        (item) =>
            item.imageUrl!.contains('maxHeight=400') &&
            item.imageUrl!.contains('Primary'),
      ),
      isTrue,
      reason: '698 N1：顶部轮播使用电影封面（Primary 海报）',
    );
    // 698 N70：blur 氛围层删（黑块根治）——超大光域云雾光场接管。
    expect(find.byKey(const Key('homeAmbientImage')), findsNothing,
        reason: 'N70 blur 层删（云雾光场接管）');
    expect(find.byKey(const Key('homeAmbientSeamLayer')), findsNothing);
    expect(emby.lastGetItemsFields, contains('BackdropImageTags'));

    // 698 N43：消化 hero tone 提取的 2.5s 超时 Timer（fakeAsync pending
    // 断言）——真实网络/解码在测试环境不返回，timeout 驱动后自然完成。
    // 698 N48：轮播切页/预取链各挂 2.5s timeout——大泵一次消化所有
    // pending timer（任何已创建的 timeout 在 10s 内必到期）。
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
  });

  testWidgets('729：TV 模式首页也渲染轮播（宽屏 wide）', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: [_lib('lib1', '电影库')],
      items: [
        MediaItem(
          id: 'm1',
          name: '影片1',
          type: 'Movie',
          posterUrl: 'https://a/Items/m1/Images/Primary?maxHeight=400&tag=p',
          backdropUrl: 'https://a/1s.jpg',
        ),
        MediaItem(
          id: 'm2',
          name: '影片2',
          type: 'Movie',
          posterUrl: 'https://a/Items/m2/Images/Primary?maxHeight=400&tag=p',
          backdropUrl: 'https://a/2s.jpg',
        ),
      ],
    );
    await _pumpScreen(
      tester,
      auth: auth,
      emby: emby,
      settings: const AppSettings(tvMode: true, homeCarousel: true),
    );

    final carousel =
        tester.widget<HomeHeroCarousel>(find.byType(HomeHeroCarousel));
    expect(carousel.items, isNotEmpty, reason: '729：TV 首页应有轮播候选');
    expect(carousel.wide, isTrue, reason: '729：TV 走宽屏 16:9 分支');
    expect(carousel.lean, isTrue, reason: '729：TV 稳妥轻量（无逐帧视差）');
    expect(carousel.interval, const Duration(seconds: 8),
        reason: '729：TV 轮播 8s 切换');

    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
  });

  testWidgets('首页轮播关闭：无英雄轮播，背景透明透 wash', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: [_lib('lib1', '电影库')],
      items: [
        MediaItem(
          id: 'm1',
          name: '影片1',
          type: 'Movie',
          posterUrl: 'https://a/Items/m1/Images/Primary?maxHeight=400&tag=p',
        ),
      ],
    );
    await _pumpScreen(tester, auth: auth, emby: emby);

    expect(find.byType(HomeHeroCarousel), findsNothing);
    expect(find.byKey(const Key('homeAmbientImage')), findsNothing);
    expect(find.byKey(const Key('homeAmbientSeamLayer')), findsNothing);
    expect(find.byKey(const Key('homeBackground')), findsOneWidget);

    // 698 N43：消化 hero tone 提取的 2.5s 超时 Timer（fakeAsync pending
    // 断言）——真实网络/解码在测试环境不返回，timeout 驱动后自然完成。
    await tester.pump(const Duration(milliseconds: 2600));
  });

  test('轮播接缝对齐层渐隐：接缝(0.5)前全不透明，镜像段渐隐到透明', () {
    const g = HomeScreen.ambientSeamFadeGradient;
    expect(g.stops, orderedEquals(<double>[0.0, 0.5, 0.73, 1.0]));
    expect(g.colors[0], Colors.white);
    expect(g.colors[1], Colors.white, reason: '接缝处保持不透明（同源内容）');
    expect(g.colors[2], Colors.transparent);
    expect(g.colors[3], Colors.transparent);
  });

  testWidgets('首页轮播满 8 秒自动切到下一页（792 全平台 8s）', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: [_lib('lib1', '电影库')],
      items: [
        MediaItem(
          id: 'm1',
          name: '影片1',
          type: 'Movie',
          posterUrl: 'https://a/Items/m1/Images/Primary?maxHeight=400&tag=p',
        ),
        MediaItem(
          id: 'm2',
          name: '影片2',
          type: 'Movie',
          posterUrl: 'https://a/Items/m2/Images/Primary?maxHeight=400&tag=p',
        ),
        MediaItem(
          id: 'm3',
          name: '影片3',
          type: 'Movie',
          posterUrl: 'https://a/Items/m3/Images/Primary?maxHeight=400&tag=p',
        ),
      ],
    );
    await _pumpScreen(
      tester,
      auth: auth,
      emby: emby,
      settings: const AppSettings(homeCarousel: true),
    );

    // 792：非 TV（默认手机/桌面）也是 8s——全平台统一，不再 5s。
    final carousel =
        tester.widget<HomeHeroCarousel>(find.byType(HomeHeroCarousel));
    expect(carousel.interval, const Duration(seconds: 8),
        reason: '792：非 TV 轮播也统一 8s');

    PageController controller() =>
        tester.widget<PageView>(find.byType(PageView)).controller!;
    // 786：_pumpScreen 会推进 2.6s（tone 提取消化），这里以「再等 8s 后
    // 页码前进」为断言（切页定时器按间隔递增，起点不固定为 0）。
    // 792：间隔 5s → 8s（全平台统一），泵时长同步放大。
    final before = controller().page!.round();

    await tester.pump(const Duration(seconds: 8));
    // 836（方案 D）：自动切换走 800ms 叠化，结束才 jump 到下一页。
    await tester.pump(const Duration(milliseconds: 900));
    expect(controller().page, isNot(before.toDouble()),
        reason: '满间隔应自动切到下一页');

    // 收尾：等下一轮定时器走完并停掉（widget 销毁时 cancel）
    await tester.pump(const Duration(seconds: 8));
    await tester.pump(const Duration(milliseconds: 900));

    // 698 N43：切页触发 tone 提取 → 消化其超时 Timer。
    await tester.pump(const Duration(milliseconds: 2600));
  });

  testWidgets('底部统计面板：计数成功时渲染在分类行之后', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: const [
        LibraryFolder(
          id: 'lb1',
          name: '影库',
          collectionType: 'movies',
          posterUrl: '',
        ),
      ],
      items: [
        MediaItem(id: 'm1', name: '测试影片', type: 'Movie', posterUrl: ''),
      ],
      itemCounts: const MediaCounts(
        movies: 2565,
        series: 2415,
        episodes: 73462,
      ),
    );
    await _pumpScreen(tester, auth: auth, emby: emby);

    final panel = find.byKey(const ValueKey('statsPanel'));
    expect(panel, findsOneWidget);
    expect(find.text('2565'), findsOneWidget);
    expect(find.text('2415'), findsOneWidget);
    expect(find.text('73462'), findsOneWidget);
    expect(find.text('电影'), findsOneWidget);
    expect(find.text('电视剧'), findsOneWidget);
    expect(find.text('集'), findsOneWidget);

    // 面板排在分类海报卡之后（列表收尾）
    final poster = find.byKey(const ValueKey('posterCard_m1'));
    expect(
      tester.getTopLeft(panel).dy,
      greaterThanOrEqualTo(tester.getBottomRight(poster).dy),
    );
  });

  testWidgets('统计失败（getItemCounts 返 null）时隐藏底部面板', (tester) async {
    final auth = FakeEmbyAuthService(
      serverIds: ['s1'],
      sessions: {
        's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
      },
    );
    final emby = FakeEmbyService(
      libraries: const [
        LibraryFolder(
          id: 'lb1',
          name: '影库',
          collectionType: 'movies',
          posterUrl: '',
        ),
      ],
      items: [
        MediaItem(id: 'm1', name: '测试影片', type: 'Movie', posterUrl: ''),
      ],
      itemCounts: null,
    );
    await _pumpScreen(tester, auth: auth, emby: emby);

    expect(find.byKey(const ValueKey('statsPanel')), findsNothing);
    expect(find.text('电影'), findsNothing);
    // 内容不受统计失败影响
    expect(find.byKey(const ValueKey('posterCard_m1')), findsOneWidget);
  });

  group('751 P7′：飞牛库封面横条拼贴（官方 TB 语义）', () {
    FakeEmbyAuthService _auth() => FakeEmbyAuthService(
          serverIds: ['s1'],
          sessions: {
            's1': _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
          },
        );

    LibraryFolder _libWith(List<String> urls) => LibraryFolder(
          id: 'lib1',
          name: '动画电影',
          collectionType: 'movie',
          posterUrl: urls.isNotEmpty ? urls.first : '',
          posterUrls: urls,
        );

    Future<void> _pumpLib(WidgetTester tester, List<String> urls) async {
      await _pumpScreen(
        tester,
        auth: _auth(),
        emby: FakeEmbyService(
          libraries: [_libWith(urls)],
          items: [MediaItem(id: 'm1', name: '影片1', type: 'Movie')],
        ),
      );
    }

    testWidgets('3 张 → 3 条横拼（卡片内 3 个图元）', (tester) async {
      await _pumpLib(tester, ['u0', 'u1', 'u2']);

      final card = find.byKey(const ValueKey('libraryCard_lib1'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.byType(EmbyImage)),
        findsNWidgets(3),
      );
    });

    testWidgets('2 张 → 2 条均分（不再 2×2 补位）', (tester) async {
      await _pumpLib(tester, ['u0', 'u1']);

      final card = find.byKey(const ValueKey('libraryCard_lib1'));
      expect(
        find.descendant(of: card, matching: find.byType(EmbyImage)),
        findsNWidgets(2),
      );
    });

    testWidgets('1 张（Single/去重后单图）→ 单图铺满', (tester) async {
      await _pumpLib(tester, ['u0']);

      final card = find.byKey(const ValueKey('libraryCard_lib1'));
      expect(
        find.descendant(of: card, matching: find.byType(EmbyImage)),
        findsOneWidget,
      );
    });

    testWidgets('752 长按库卡片 →「自定义封面」菜单入口', (tester) async {
      await _pumpLib(tester, ['u0', 'u1', 'u2']);

      await tester.longPress(find.byKey(const ValueKey('libraryCard_lib1')));
      await tester.pumpAndSettle();

      expect(find.text('自定义封面'), findsOneWidget);
    });
  });

  group('755 TV 轮播焦点（可达 / 换页 / 回正）', () {
    testWidgets('TV：轮播可聚焦，左右键换页，聚焦页面回正', (tester) async {
      await _pumpScreen(
        tester,
        auth: FakeEmbyAuthService(
          serverIds: ['s1'],
          sessions: {
            's1':
                _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
          },
        ),
        settings: const AppSettings(tvMode: true),
        emby: FakeEmbyService(
          libraries: [_lib('lib1', '电影')],
          items: [
            for (var i = 0; i < 5; i++)
              // 790：TV/桌面宽图池只认 Backdrop（测试环境跳过探测）。
              MediaItem(
                id: 'h$i',
                name: '片$i',
                type: 'Movie',
                posterUrl: 'http://127.0.0.1:1/Items/h$i/Images/Primary?tag=t',
                backdropUrl:
                    'http://127.0.0.1:1/Items/h$i/Images/Backdrop?tag=b',
              ),
          ],
        ),
      );

      final heroFinder = find.byKey(const ValueKey('heroCarouselFocus'));
      expect(heroFinder, findsOneWidget, reason: 'TV 轮播可聚焦');
      expect(find.byType(HomeHeroCarousel), findsOneWidget);

      // 模拟页面滚到下方（取竖向 ListView 的 Scrollable）。
      final states = find
          .descendant(
              of: find.byType(Scaffold), matching: find.byType(Scrollable))
          .evaluate()
          .map((e) => e.widget is Scrollable
              ? (e as StatefulElement).state as ScrollableState
              : null)
          .whereType<ScrollableState>()
          .where((st) => st.position.axis == Axis.vertical)
          .toList();
      final pos = states.first.position;
      pos.jumpTo(200.0);
      await tester.pump();
      expect(pos.pixels, greaterThan(50), reason: '先滚离顶部');

      // 聚焦轮播 → 页面回正（P3）。
      final focusNode = tester
          .widget<Focus>(find
              .descendant(of: heroFinder, matching: find.byType(Focus))
              .first)
          .focusNode!;
      focusNode.requestFocus();
      await tester.pump();
      // Ticker 首帧 elapsed=0：分两帧推进 300ms 回正动画。
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 250));
      expect(pos.pixels, lessThan(2), reason: '聚焦后回到顶部，完整轮播可见');

      // 左右键换页（P2）。
      final ctrl =
          tester.widget<HomeHeroCarousel>(find.byType(HomeHeroCarousel)).controller;
      final before = ctrl.page ?? 0;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 250));
      final after = ctrl.page ?? 0;
      expect(after, greaterThan(before + 0.5), reason: '右键切下一张');
    });

    testWidgets('非 TV：轮播不加焦点包裹（触屏原交互）', (tester) async {
      await _pumpScreen(
        tester,
        settings: const AppSettings(homeCarousel: true),
        auth: FakeEmbyAuthService(
          serverIds: ['s1'],
          sessions: {
            's1':
                _sessionJson(id: 'srv_a', serverId: 's1', serverUrl: 'https://a'),
          },
        ),
        emby: FakeEmbyService(
          libraries: [_lib('lib1', '电影')],
          items: [
            MediaItem(
              id: 'h0',
              name: '片',
              type: 'Movie',
              posterUrl: 'http://127.0.0.1:1/Items/h0/Images/Primary?tag=t',
            ),
          ],
        ),
      );
      expect(find.byKey(const ValueKey('heroCarouselFocus')), findsNothing);
      expect(find.byType(HomeHeroCarousel), findsOneWidget);
    });
  });
}
