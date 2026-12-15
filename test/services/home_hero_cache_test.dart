import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/home_hero_cache.dart';
import 'package:himi_syncwatch/widgets/home_hero_carousel.dart';
import 'package:himi_syncwatch/models/media_item.dart';

/// 789：轮播集持久化 round-trip / 坏文件容错 / HomeHeroItem JSON。
void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('himi_hero_cache_test');
    HomeHeroCache.dirOverride = dir.path;
  });

  tearDown(() async {
    HomeHeroCache.dirOverride = null;
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  group('789 HomeHeroCache', () {
    test('round-trip：保存后读回字段不变', () async {
      await HomeHeroCache.save([
        {'id': 'm1', 'title': '影片1', 'thumbUrl': 'https://x/thumb1.jpg'},
        {'id': 'm2', 'title': '影片2', 'thumbUrl': 'https://x/thumb2.jpg'},
      ]);
      final items = await HomeHeroCache.load();
      expect(items, hasLength(2));
      expect(items.first['id'], 'm1');
      expect(items.first['title'], '影片1');
      expect(items.first['thumbUrl'], 'https://x/thumb1.jpg');
    });

    test('文件缺失 → 空列表', () async {
      expect(await HomeHeroCache.load(), isEmpty);
    });

    test('坏文件容错 → 空列表', () async {
      final f = File('${dir.path}${Platform.pathSeparator}${HomeHeroCache.fileName}');
      await f.writeAsString('{not valid json');
      expect(await HomeHeroCache.load(), isEmpty);
    });
  });

  group('789 HomeHeroItem 持久化 JSON', () {
    test('toCacheJson / fromCacheJson 往返（含 payload 最小 MediaItem）', () {
      final item = HomeHeroItem(
        title: '影片',
        id: 'm9',
        imageUrl: 'https://x/poster.jpg',
        thumbUrl: 'https://x/thumb.jpg',
        backdropUrl: 'https://x/bd.jpg',
        year: '2026',
        rating: 8.2,
        genres: const ['剧情'],
        overview: '简介',
        payload: MediaItem(id: 'm9', name: '影片', type: 'Series'),
      );
      final back = HomeHeroItem.fromCacheJson(item.toCacheJson())!;
      expect(back.id, 'm9');
      expect(back.title, '影片');
      expect(back.thumbUrl, 'https://x/thumb.jpg');
      expect(back.imageUrl, 'https://x/poster.jpg');
      expect(back.year, '2026');
      expect(back.rating, 8.2);
      expect(back.genres, ['剧情']);
      // payload 供点击跳详情（id/type 保留）。
      final p = back.payload;
      expect(p, isA<MediaItem>());
      expect((p as MediaItem).id, 'm9');
      expect(p.type, 'Series');
    });

    test('缺 id/title → null（容错）', () {
      expect(HomeHeroItem.fromCacheJson({'title': 't'}), isNull);
      expect(HomeHeroItem.fromCacheJson({'id': 'm1'}), isNull);
    });
  });
}
