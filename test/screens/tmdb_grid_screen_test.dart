import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/flow_border_header.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/models/tmdb_item.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/tmdb_provider.dart';
import 'package:himi_syncwatch/screens/tmdb/tmdb_grid_screen.dart';
import 'package:himi_syncwatch/services/tmdb_aggregate_service.dart';
import 'package:himi_syncwatch/services/tmdb_service.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/tmdb_availability_image.dart';
import 'package:himi_syncwatch/widgets/tmdb_poster_card.dart';

import '../helpers/test_fakes.dart';

final _server = EmbyServerConfig(
  id: 's1',
  serverUrl: 'https://s1',
  serverName: '服务器A',
  serverId: 'srv-s1',
  username: 'user',
  accessToken: 'token',
  userId: 'u1',
);

class _FakeAggregate extends TmdbAggregateService {
  _FakeAggregate(this.entries)
      : super(
          tmdb: TmdbService(
            apiBase: 'https://example.invalid/3',
            credential: 'token',
          ),
          serviceFactory: (_) => throw UnimplementedError(),
        );

  final List<TmdbAvailability> entries;

  @override
  Future<TmdbSectionPage> fetchSectionPage(
    String sectionKey,
    List<EmbyServerConfig> servers, {
    String? activeServerId,
    int page = 1,
  }) async {
    return TmdbSectionPage(
      items: page == 1 ? entries : const [],
      hasMore: false,
    );
  }

  @override
  Future<TmdbAvailabilityResult> fetchSection(
    String sectionKey,
    List<EmbyServerConfig> servers, {
    String? activeServerId,
    int pages = 5,
    bool allowCache = true,
  }) async {
    return TmdbAvailabilityResult(items: entries);
  }

  @override
  Future<TmdbPlatformPage> fetchPlatformPage({
    required int providerId,
    required String region,
    required int page,
    required List<EmbyServerConfig> servers,
    TmdbMediaType? type,
    String? activeServerId,
  }) async {
    return const TmdbPlatformPage(items: [], hasMore: false);
  }
}

class _PagedFakeAggregate extends TmdbAggregateService {
  _PagedFakeAggregate(this.pages)
      : super(
          tmdb: TmdbService(
            apiBase: 'https://example.invalid/3',
            credential: 'token',
          ),
          serviceFactory: (_) => throw UnimplementedError(),
        );

  final Map<int, List<TmdbAvailability>> pages;
  final List<int> requestedPages = [];

  @override
  Future<TmdbSectionPage> fetchSectionPage(
    String sectionKey,
    List<EmbyServerConfig> servers, {
    String? activeServerId,
    int page = 1,
  }) async {
    requestedPages.add(page);
    return TmdbSectionPage(
      items: pages[page] ?? const [],
      hasMore: pages.containsKey(page + 1),
    );
  }
}

List<TmdbAvailability> _entries(int count) => [
      for (var i = 1; i <= count; i++)
        TmdbAvailability(
          tmdb: TmdbItem(
            id: i,
            type: TmdbMediaType.movie,
            title: '影片$i',
          ),
          item: MediaItem(id: '$i', name: '影片$i', type: 'Movie'),
          server: _server,
        ),
    ];

void main() {
  testWidgets('顶栏使用玻璃遮挡板，关闭液态玻璃后仍保留磨砂模糊', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => FakeSettingsNotifier(
              const AppSettings(glassUi: false),
            ),
          ),
          tmdbAggregateServiceProvider.overrideWithValue(
            _FakeAggregate(const []),
          ),
        ],
        child: const MaterialApp(
          home: TmdbGridScreen(sectionKey: 'trending_day'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 707：顶栏换成流光玻璃卡头（不再用通栏 GlassBackdrop）。
    expect(find.byType(FlowBorderAppBar), findsOneWidget);
    expect(find.byType(FlowBorderHeaderCard), findsOneWidget);
  });

  testWidgets('TMDB 网格跟随分类页每行海报数，并保留服务器角标', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => FakeSettingsNotifier(
              const AppSettings(categoryColumns: 6),
            ),
          ),
          tmdbAggregateServiceProvider.overrideWithValue(
            _FakeAggregate(_entries(12)),
          ),
        ],
        child: const MaterialApp(
          home: TmdbGridScreen(sectionKey: 'trending_day'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
    final delegate =
        grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.crossAxisCount, 6);
    expect(find.byKey(const ValueKey('tmdbGrid_s1_1')), findsOneWidget);
    expect(find.text('服务器A'), findsWidgets);

    final card = tester.widget<TmdbPosterCard>(
      find.byType(TmdbPosterCard).first,
    );
    final poster = card.poster! as TmdbAvailabilityImage;
    expect(poster.posterSize, 'w154');
    expect(poster.showTmdbWhileLoading, isFalse);
  });

  testWidgets('栏目全部页首屏一页并自动加载下一页', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final aggregate = _PagedFakeAggregate({
      1: _entries(1),
      2: [
        TmdbAvailability(
          tmdb: const TmdbItem(
            id: 2,
            type: TmdbMediaType.movie,
            title: '影片2',
          ),
          item: MediaItem(id: '2', name: '影片2', type: 'Movie'),
          server: _server,
        ),
      ],
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => FakeSettingsNotifier(const AppSettings()),
          ),
          tmdbAggregateServiceProvider.overrideWithValue(aggregate),
        ],
        child: const MaterialApp(
          home: TmdbGridScreen(sectionKey: 'trending_day'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(aggregate.requestedPages, [1, 2]);
    expect(find.byKey(const ValueKey('tmdbGrid_s1_1')), findsOneWidget);
    expect(find.byKey(const ValueKey('tmdbGrid_s1_2')), findsOneWidget);
  });

  testWidgets('平台全部页标题使用本地 Logo', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            (ref) => FakeSettingsNotifier(const AppSettings()),
          ),
          tmdbAggregateServiceProvider.overrideWithValue(
            _FakeAggregate(const []),
          ),
        ],
        child: const MaterialApp(
          home: TmdbGridScreen(providerId: 9),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final logo = tester.widget<Image>(
      find.byKey(const ValueKey('tmdbPlatformTitleLogo_9')),
    );
    // 681：加了 cacheWidth 后 provider 变成 ResizeImage（内层才是 AssetImage）
    final provider = logo.image;
    final asset = provider is ResizeImage
        ? (provider.imageProvider as AssetImage)
        : provider as AssetImage;
    expect(asset.assetName, endsWith('prime_video.png'));
    expect(logo.height, 26);
    // 681：按显示尺寸解码（高度 26 → 宽约 2 倍，再乘 dpr）
    expect(provider, isA<ResizeImage>());
    expect(find.text('Prime Video'), findsNothing);
  });
}
