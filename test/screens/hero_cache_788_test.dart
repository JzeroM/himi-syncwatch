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
    test('候选池优先有 Backdrop 的条目（无则回退有封面的）', () {
      final s = src('lib/screens/home/home_screen.dart');
      expect(s, contains('static List<MediaItem> _heroPool('));
      expect(s, contains('hasBackdrop'));
      expect(s, contains('withBackdrop.isNotEmpty ? withBackdrop : withPoster'));
    });

    test('hero 槽位上限 3840（4K 满幅）', () {
      expect(src('lib/utils/emby_image_url.dart'),
          contains('maxWidth: 3840, quality: 100'));
    });
  });

  group('788 下次启动预热缓存', () {
    test('首帧后延迟预热本次 6 张 + 随机 12 张，带鉴权/超时/去重', () {
      final s = src('lib/screens/home/home_screen.dart');
      expect(s, contains('_warmHeroCache('));
      expect(s, contains('precacheImage('));
      expect(s, contains('CachedNetworkImageProvider('),
          reason: '走 cached_network_image 的磁盘缓存');
      expect(s, contains('mediaAuthHeaders('), reason: '带鉴权头');
      expect(s, contains('Duration(seconds: 8)'), reason: '单张超时');
      expect(s, contains('Duration(seconds: 2)'), reason: '首帧后延迟，不抢带宽');
      expect(s, contains('take(12)'), reason: '预热池随机 12 条');
      expect(s, contains('urls.add('), reason: '去重');
    });
  });
}
