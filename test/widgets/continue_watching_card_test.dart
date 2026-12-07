import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/continue_watching_card.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';

import '../helpers/test_fakes.dart';

void main() {
  const backdrop = 'https://e.test/Items/m1/Images/Backdrop?maxHeight=400&tag=b';
  const poster = 'https://e.test/Items/m1/Images/Primary?maxHeight=400&tag=p';

  Widget wrap(MediaItem item) => UncontrolledProviderScope(
        container: ProviderContainer(
          overrides: [
            settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
          ],
        ),
        child: MaterialApp(
          home: Scaffold(
            body: ContinueWatchingCard(item: item, width: 200),
          ),
        ),
      );

  testWidgets('图源 = 背景图优先（698 N8-E）：16:9 横卡满框不裁切', (tester) async {
    await tester.pumpWidget(wrap(MediaItem(
      id: 'm1',
      name: '影片',
      type: 'Movie',
      posterUrl: poster,
      backdropUrl: backdrop,
    )));
    await tester.pump();

    final img = tester.widget<EmbyImage>(find.byType(EmbyImage).first);
    expect(img.url, contains('Backdrop'),
        reason: '继续观看横卡用对应资源的背景图（海报兜底）');
    expect(img.fit, BoxFit.cover);
  });

  testWidgets('无背景图 → 封面兜底', (tester) async {
    await tester.pumpWidget(wrap(MediaItem(
      id: 'm1',
      name: '影片',
      type: 'Movie',
      posterUrl: poster,
    )));
    await tester.pump();

    final img = tester.widget<EmbyImage>(find.byType(EmbyImage).first);
    expect(img.url, contains('Primary'), reason: '无背景图用封面兜底');
  });

  testWidgets('card 槽位取图（w540 档同宽解码，698 N8-E）', (tester) async {
    await tester.pumpWidget(wrap(MediaItem(
      id: 'm1',
      name: '影片',
      type: 'Movie',
      backdropUrl: backdrop,
    )));
    await tester.pump();

    final img = tester.widget<EmbyImage>(find.byType(EmbyImage).first);
    expect(img.cacheWidth, isNotNull);
    expect(img.cacheWidth, lessThanOrEqualTo(540), reason: 'card 档上限 540');
  });

  // 703e A1/A2：SenPlayer 式进度呈现守卫。
  testWidgets('时间徽章「当前位置 / 总时长」+ 贴底进度条', (tester) async {
    await tester.pumpWidget(wrap(MediaItem(
      id: 'm9',
      name: '测试片',
      type: 'Movie',
      posterUrl: poster,
      playedPercentage: 50,
      playbackPositionMs: 175000, // 02:55
      runTimeTicks: 12770000000, // 21:17
    )));
    await tester.pumpAndSettle();

    expect(find.text('02:55 / 21:17'), findsOneWidget, reason: '右下时间徽章');
    expect(find.byType(FractionallySizedBox), findsWidgets, reason: '贴底进度条');
  });

  testWidgets('无进度不显示徽章/条', (tester) async {
    await tester.pumpWidget(wrap(MediaItem(
      id: 'm9',
      name: '测试片',
      type: 'Movie',
      posterUrl: poster,
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('/'), findsNothing);
  });

  testWidgets('704：playedPercentage=0 但有位置/时长 → 条+徽章仍显示（自算）',
      (tester) async {
    await tester.pumpWidget(wrap(MediaItem(
      id: 'm10',
      name: '测试片2',
      type: 'Movie',
      posterUrl: poster,
      playbackPositionMs: 60000, // 01:00
      runTimeTicks: 12000000000, // 20:00
    )));
    await tester.pumpAndSettle();
    expect(find.text('01:00 / 20:00'), findsOneWidget, reason: '时间徽章');
    expect(find.byType(FractionallySizedBox), findsWidgets, reason: '进度条');
  });

  testWidgets('704：仅有位置无时长 → 徽章显示「01:00」（无斜杠）', (tester) async {
    await tester.pumpWidget(wrap(MediaItem(
      id: 'm11',
      name: '测试片3',
      type: 'Movie',
      posterUrl: poster,
      playbackPositionMs: 60000,
    )));
    await tester.pumpAndSettle();
    expect(find.text('01:00'), findsOneWidget);
    expect(find.textContaining('/'), findsNothing);
  });
}


