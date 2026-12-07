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

  testWidgets('704+：进度条真实铺满（轨道高 4、两端留距 6；填充≈宽×pct）',
      (tester) async {
    await tester.pumpWidget(wrap(MediaItem(
      id: 'm12',
      name: '测试片4',
      type: 'Movie',
      posterUrl: poster,
      playedPercentage: 50,
      playbackPositionMs: 175000,
      runTimeTicks: 12770000000,
    )));
    await tester.pumpAndSettle();

    // 回归守卫：Stack 默认 loose 下 ColoredBox 会塌成 0×0（700–704 条
    // 一直「存在但不渲染」的真因）——必须断言真实渲染尺寸。
    final cardWidth =
        tester.getSize(find.byType(ContinueWatchingCard)).width;
    expect(cardWidth, greaterThan(0));

    // 705：上移 + 两端留距（贴边到头观感糙）——锚点 = 图区（条贴图区底）。
    final imageRect = tester.getRect(find.byType(EmbyImage).first);
    final trackRect =
        tester.getRect(find.byKey(const ValueKey('watchProgressTrack')));
    expect(trackRect.height, 4, reason: '轨道高 4px');
    expect(trackRect.width, moreOrLessEquals(cardWidth - 12, epsilon: 0.5),
        reason: '轨道两端各留 6');
    expect(imageRect.bottom - trackRect.bottom, moreOrLessEquals(6, epsilon: 0.5),
        reason: '距图区底 6（上移）');
    expect(trackRect.left - imageRect.left, moreOrLessEquals(6, epsilon: 0.5),
        reason: '左端留距 6');

    final fill = tester.getSize(find.byKey(const ValueKey('watchProgressFill')));
    expect(fill.height, 4, reason: '填充同高');
    expect(fill.width, moreOrLessEquals((cardWidth - 12) * 0.5, epsilon: 1.0),
        reason: '填充宽度 = 轨道宽 × 百分比');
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


