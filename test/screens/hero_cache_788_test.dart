import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 788：轮播噪点弱化 + 高质量选图 + 下次启动预热缓存守卫。
void main() {
  String src(String p) => File(p).readAsStringSync();

  group('788 噪点弱化（不再看到纹理）', () {
    test('2px 细粒度、命中率 ~20%、透明度 ≤1.6%', () {
      final s = src('lib/widgets/home_hero_carousel.dart');
      expect(s, contains('const step = 2.0'));
      expect(s, contains('alpha: 0.012'), reason: '白噪点 ≤1.2%');
      expect(s, contains('alpha: 0.016'), reason: '黑噪点 ≤1.6%');
      expect(s, contains('v > 230'), reason: '命中率收紧到 ~10%');
      expect(s, contains('v < 25'));
    });
  });

  group('788 轮播选高质量图', () {
    test('790：候选池按平台分支（桌面/TV=Backdrop；手机=封面）', () {
      final s = src('lib/screens/home/home_screen.dart');
      expect(s, contains('List<MediaItem> _heroPool('));
      expect(s, contains('final wide = _heroWantsWide;'));
      expect(s, contains('item.backdropUrl != null && item.backdropUrl!.isNotEmpty'));
      expect(s, contains('item.posterUrl != null && item.posterUrl!.isNotEmpty'));
    });

    test('hero 槽位上限 3840（4K 满幅）', () {
      expect(src('lib/utils/emby_image_url.dart'),
          contains('maxWidth: 3840, quality: 100'));
    });
  });

  group('789 下次启动秒开（持久化 + 预热）', () {
    test('启动先读盘渲染，不等媒体元数据', () {
      final s = src('lib/screens/home/home_screen.dart');
      expect(s, contains('_restoreHeroFromCache()'));
      expect(s, contains('HomeHeroCache.load()'));
      expect(s, contains('_heroRestored = true'));
      // 读盘在 initState（媒体加载之前）。
      final i1 = s.indexOf('unawaited(_restoreHeroFromCache());');
      final i2 = s.indexOf('HomeHeroCache.load()');
      expect(i1, greaterThan(0));
      expect(i2, greaterThan(i1));
    });

    test('媒体加载完成：缓存集合有效则保持；后台为下次抽新集合并持久化', () {
      final s = src('lib/screens/home/home_screen.dart');
      expect(s, contains('cachedValid'), reason: '缓存集合有效性合并');
      expect(s, contains('_persistNextHeroSet('));
      expect(s, contains('HomeHeroCache.save('), reason: '持久化下次集合');
      // 790：先保存后预热（save 在 Timer 调度前）。
      final iSave = s.indexOf('HomeHeroCache.save(payload)');
      final iTimer = s.indexOf('_heroWarmTimer = Timer', iSave);
      expect(iSave, greaterThan(0));
      expect(iTimer, greaterThan(iSave), reason: '先写盘再后台预热');
      expect(s, contains('precacheImage('));
      expect(s, contains('CachedNetworkImageProvider('), reason: '落磁盘缓存');
      expect(s, contains('mediaAuthHeaders('));
      expect(s, contains('Duration(seconds: 8)'), reason: '单张超时');
      expect(s, contains('Duration(seconds: 2)'), reason: '首帧后延迟');
    });
  });

  group('789 详情页 hero 不改', () {
    test('详情仍 Backdrop → 封面（不含 Thumb 优先）', () {
      final s = src('lib/screens/detail/detail_screen.dart');
      expect(s, contains('item.backdropUrl ?? item.posterUrl'));
      expect(s, isNot(contains('item.thumbUrl ??')), reason: '详情 hero 不改');
    });
  });
}
