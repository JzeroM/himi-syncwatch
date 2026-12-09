import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/favorites_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/favorites/favorites_screen.dart';
import 'package:himi_syncwatch/widgets/favorite_episode_card.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';

import '../helpers/test_fakes.dart';

/// 729：收藏页（含"集"）不再有长按弹出面板（收藏/取消收藏 + 标记/取消已观看）。
Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1000, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final groups = FavoriteGroups.fromEntries([
    FavoriteEntry(
      item: MediaItem(
          id: 'm1', name: '电影一', type: 'Movie', posterUrl: '/m.jpg'),
    ),
    FavoriteEntry(
      item: MediaItem(
          id: 't1', name: '剧集一', type: 'Series', posterUrl: '/t.jpg'),
    ),
    FavoriteEntry(
      item: MediaItem(
        id: 'e1',
        name: '第1集',
        type: 'Episode',
        seriesName: '某剧',
        parentIndexNumber: 1,
        indexNumber: 1,
        posterUrl: '/e.jpg',
      ),
    ),
  ]);

  final container = ProviderContainer(overrides: [
    settingsProvider
        .overrideWith((ref) => FakeSettingsNotifier(const AppSettings())),
    favoriteItemsProvider.overrideWith((ref) async => groups),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: const MaterialApp(home: FavoritesScreen()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('长按电影/剧集/集卡片都不弹出「收藏/标记已观看」面板', (tester) async {
    await _pump(tester);

    // 电影卡
    await tester.longPress(find.byType(PosterCard).first);
    await tester.pumpAndSettle();
    expect(find.text('取消收藏'), findsNothing);
    expect(find.text('标记已观看'), findsNothing);

    // 集卡
    await tester.longPress(find.byType(FavoriteEpisodeCard).first);
    await tester.pumpAndSettle();
    expect(find.text('取消收藏'), findsNothing);
    expect(find.text('标记已观看'), findsNothing);
  });

  testWidgets('点击卡片仍能正常（分区存在）', (tester) async {
    await _pump(tester);
    expect(find.text('电影'), findsOneWidget);
    expect(find.text('集'), findsOneWidget);
  });
}
