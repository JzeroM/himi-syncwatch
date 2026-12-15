import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/image_selection.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/services/media_server_service.dart';

/// 790：轮播挑图纯函数 + 接线守卫。
///
/// 规则（用户拍板）：
/// - 桌面/TV：**只取 Backdrop**；`Width ≥ 1024`、横比 `≥1.4`、
///   每像素字节 `bpp ≥ 0.05`（淘汰低质/旧图）；
/// - 手机：取 Primary；`Width ≥ 500`、竖版；bpp 仅同宽排序；
/// - 排序：宽度降序 → 同宽 bpp 降序。
void main() {
  ServerImageInfo img(
    String type, {
    required int w,
    required int h,
    int bytes = 0,
    int index = 0,
  }) =>
      ServerImageInfo(
        imageType: type,
        imageIndex: index,
        width: w,
        height: h,
        sizeBytes: bytes,
      );

  group('790 pickHeroImage · wide（只认 Backdrop）', () {
    test('选最大 Backdrop；Backdrop 缺失时返回 null（不回落 Thumb/竖图）', () {
      final infos = [
        img('Primary', w: 2000, h: 3000, bytes: 900000),
        img('Backdrop', w: 1280, h: 720, bytes: 200000),
        img('Backdrop', w: 1920, h: 1080, bytes: 400000),
        img('Thumb', w: 2666, h: 1500, bytes: 500000),
      ];
      final pick = pickHeroImage(infos, target: HeroImageTarget.wide)!;
      expect(pick.imageType, 'Backdrop');
      expect(pick.width, 1920);

      // 没有 Backdrop → null（即使有超大 Thumb 也不取）。
      final onlyThumb = [img('Thumb', w: 4000, h: 2250, bytes: 900000)];
      expect(pickHeroImage(onlyThumb, target: HeroImageTarget.wide), isNull);
    });

    test('低分辨率（<1024）与竖版淘汰', () {
      expect(
        pickHeroImage([img('Backdrop', w: 800, h: 450, bytes: 200000)],
            target: HeroImageTarget.wide),
        isNull,
      );
      expect(
        pickHeroImage([img('Backdrop', w: 1080, h: 1920, bytes: 400000)],
            target: HeroImageTarget.wide),
        isNull,
        reason: '竖版不是横图',
      );
    });

    test('压缩质量门槛（bpp<0.05 视为旧图/糊图）', () {
      // 1920×1080 只有 80KB → bpp≈0.039 → 淘汰。
      expect(
        pickHeroImage([img('Backdrop', w: 1920, h: 1080, bytes: 80000)],
            target: HeroImageTarget.wide),
        isNull,
      );
      // 同尺寸 400KB → bpp≈0.19 → 合格。
      expect(
        pickHeroImage([img('Backdrop', w: 1920, h: 1080, bytes: 400000)],
            target: HeroImageTarget.wide),
        isNotNull,
      );
    });

    test('同宽时比 bpp（质量更高者优先）', () {
      final low = img('Backdrop', w: 1920, h: 1080, bytes: 100000, index: 0);
      final high = img('Backdrop', w: 1920, h: 1080, bytes: 600000, index: 1);
      final pick =
          pickHeroImage([low, high], target: HeroImageTarget.wide)!;
      expect(pick.imageIndex, 1, reason: '同宽取压缩质量更高');
    });
  });

  group('790 pickHeroImage · portrait（手机封面）', () {
    test('取 Primary；<500 宽或横图淘汰', () {
      final pick = pickHeroImage(
        [
          img('Primary', w: 2000, h: 3000, bytes: 800000),
          img('Backdrop', w: 4000, h: 2250, bytes: 900000),
        ],
        target: HeroImageTarget.portrait,
      )!;
      expect(pick.imageType, 'Primary');
      expect(pick.width, 2000);

      expect(
        pickHeroImage([img('Primary', w: 300, h: 450, bytes: 60000)],
            target: HeroImageTarget.portrait),
        isNull,
      );
      expect(
        pickHeroImage([img('Primary', w: 1920, h: 1080, bytes: 400000)],
            target: HeroImageTarget.portrait),
        isNull,
        reason: '横图不是封面',
      );
    });
  });

  group('790 接线守卫', () {
    String src(String p) => File(p).readAsStringSync();

    test('首页：探测挑图 / 只取 Backdrop 池 / 刷新换组 / 首屏不等元数据', () {
      final s = src('lib/screens/home/home_screen.dart');
      expect(s, contains('getImageInfos('), reason: 'ImageInfo 探测');
      expect(s, contains('pickHeroImage('));
      expect(s, contains('HeroImageTarget.wide'));
      expect(s, contains('HeroImageTarget.portrait'));
      expect(s, contains('_heroWantsWide'));
      expect(s, contains('_pickFromQualified('), reason: '轮换排除当前');
      expect(s, contains('exclude:'));
      expect(s, contains('_persistNextHeroSet('));
      expect(s, contains('if (!_initialized && _heroItems.isEmpty)'),
          reason: '有缓存轮播时先渲染');
      expect(s, contains('_loadMedia(null, true)'), reason: '手动刷新换组');
    });

    test('取图 URL：清理列表档尺寸（maxHeight=400）+ 对齐索引 tag', () {
      final s = src('lib/screens/home/home_screen.dart');
      // 列表档 backdropUrl 是 maxHeight=400 小图——残留会把满屏 hero 压糊。
      expect(s, contains("'maxHeight'"), reason: '显式剔除旧尺寸参数');
      expect(s, contains('item.backdropTags'), reason: '按索引对齐 tag');
      expect(s, contains('tags[pick.imageIndex]'));
    });

    test('探测分批并发（不串行 24×6s 拖住首页）', () {
      final s = src('lib/screens/home/home_screen.dart');
      expect(s, contains('static const int probeBudget = 24'));
      expect(s, contains('static const int maxPick = 12'));
      expect(s, contains('static const int concurrency = 6'));
      expect(s, contains('await Future.wait(batch.map(_probeWideUrl))'));
    });

    test('MediaItem 解析 BackdropImageTags（索引对齐取图 tag）', () {
      final item = MediaItem.fromJson({
        'Id': 'm1',
        'Name': '片',
        'Type': 'Movie',
        'BackdropImageTags': ['t0', 't1', 't2'],
      }, serverUrl: 'https://srv');
      expect(item.backdropTags, ['t0', 't1', 't2']);
      expect(item.backdropUrl, contains('tag=t0'));
      // 无 Backdrop → 空表（不崩）。
      final none = MediaItem.fromJson(
          {'Id': 'm2', 'Name': '无图', 'Type': 'Movie'},
          serverUrl: 'https://srv');
      expect(none.backdropTags, isEmpty);
    });

    test('缓存 v2（旧格式丢弃）', () {
      final s = src('lib/services/home_hero_cache.dart');
      expect(s, contains('schemaVersion = 2'));
      expect(s, contains("data['v']"));
    });

    test('服务层：ImageInfo 接口（Emby 实现 / 飞牛回退 null）', () {
      expect(src('lib/services/media_server_service.dart'),
          contains('getImageInfos'));
      expect(src('lib/services/emby_service.dart'),
          contains("'/Items/\$id/Images'"));
      expect(src('lib/services/fntv/fntv_media_server_service.dart'),
          contains('getImageInfos(String id) async => null'));
    });
  });
}
