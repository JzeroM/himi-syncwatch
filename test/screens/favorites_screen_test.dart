import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/favorites_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/favorites/favorites_screen.dart';
import 'package:himi_syncwatch/widgets/favorite_episode_card.dart';
import 'package:himi_syncwatch/widgets/favorites_search_bar.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/hover_scroll_row.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';

import '../helpers/test_fakes.dart';

Future<void> _pump(WidgetTester tester, FavoriteGroups groups,
    {AppSettings settings = const AppSettings(),
    Size size = const Size(1000, 1400)}) async {
  // 722：顶栏瘦身/避让调整后，三个分区在 800×600 默认视口下可能被
  // ListView 懒加载裁掉（「集」分区未构建）——测试视口拉高消除此脆弱性。
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => FakeSettingsNotifier(settings)),
        favoriteItemsProvider.overrideWith((ref) async => groups),
      ],
      child: const MaterialApp(home: FavoritesScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('顶栏使用玻璃遮挡板，关闭液态玻璃后仍保留磨砂模糊', (tester) async {
    await _pump(
      tester,
      const FavoriteGroups(),
      settings: const AppSettings(glassUi: false),
    );

    expect(find.byType(GlassBackdrop), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(BackdropFilter),
      ),
      findsOneWidget,
    );
  });

  testWidgets('764 每分区单行横滑（HoverScrollRow），不再 Wrap 全铺',
      (tester) async {
    await _pump(
      tester,
      FavoriteGroups.fromItems([
        for (var i = 0; i < 8; i++)
          MediaItem(
              id: 'm$i', name: '电影$i', type: 'Movie', posterUrl: null),
      ]),
    );
    expect(find.byType(HoverScrollRow), findsOneWidget,
        reason: '分区 = 单行横滑（首页分类同款）');
    expect(
        find.descendant(
            of: find.byType(HoverScrollRow),
            matching: find.byType(PosterCard)),
        findsWidgets,
        reason: '卡片进横滑行');
    expect(find.byType(Wrap), findsNothing, reason: '不再 Wrap 多行铺开');
  });

  testWidgets('三分区：电影 / 电视剧 / 集，各自「查看所有」入口', (tester) async {
    await _pump(
      tester,
      FavoriteGroups.fromItems([
        MediaItem(id: 'm1', name: '电影A', type: 'Movie', posterUrl: null),
        MediaItem(id: 's1', name: '剧集A', type: 'Series', posterUrl: null),
        MediaItem(
            id: 'e1',
            name: '热狗',
            type: 'Episode',
            seriesName: '某剧',
            indexNumber: 1),
      ]),
    );

    expect(find.text('电影'), findsOneWidget);
    expect(find.text('电视剧'), findsOneWidget);
    expect(find.text('集'), findsOneWidget);

    expect(find.byKey(const Key('favoritesViewAll_movie')), findsOneWidget);
    expect(find.byKey(const Key('favoritesViewAll_series')), findsOneWidget);
    expect(find.byKey(const Key('favoritesViewAll_episode')), findsOneWidget);

    // 电影/电视剧用海报卡，集用横版卡
    expect(find.byType(PosterCard), findsNWidgets(2));
    expect(find.byType(FavoriteEpisodeCard), findsOneWidget);
    expect(find.text('热狗'), findsOneWidget);
  });

  testWidgets('空收藏 → 空态，无分区', (tester) async {
    await _pump(tester, const FavoriteGroups());

    expect(find.textContaining('所有服务器都没有收藏'), findsOneWidget);
    expect(find.text('电影'), findsNothing);
    expect(find.byKey(const Key('favoritesViewAll_movie')), findsNothing);
  });

  testWidgets('只有电影时仅渲染电影分区', (tester) async {
    await _pump(
      tester,
      FavoriteGroups.fromItems([
        MediaItem(id: 'm1', name: '电影A', type: 'Movie'),
      ]),
    );

    expect(find.text('电影'), findsOneWidget);
    expect(find.text('电视剧'), findsNothing);
    expect(find.text('集'), findsNothing);
  });

  testWidgets('726：宽窗口下票券搜索条居中封顶 560（Windows 不拉太长）',
      (tester) async {
    await _pump(tester, const FavoriteGroups(),
        size: const Size(1600, 1000));
    await tester.pumpAndSettle();

    final bar = find.byType(FavoritesSearchBar);
    expect(bar, findsOneWidget);
    expect(tester.getSize(bar).width, lessThanOrEqualTo(561),
        reason: '宽窗口下搜索条应封顶 560，居中不铺满整行');
  });
}
