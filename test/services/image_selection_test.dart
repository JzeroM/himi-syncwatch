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

  group('791 pickHeroImage · wide（只取 1920×1080 / 3840×2160）', () {
    test('分档：4K 优于 FHD，且只认 Backdrop', () {
      final infos = [
        img('Primary', w: 2000, h: 3000, bytes: 900000),
        img('Thumb', w: 1920, h: 1080, bytes: 300000),
        img('Backdrop', w: 1920, h: 1080, bytes: 200000),
        img('Backdrop', w: 3840, h: 2160, bytes: 400000),
      ];
      final pick = pickHeroImage(infos, target: HeroImageTarget.wide)!;
      expect(pick.imageType, 'Backdrop');
      expect(pick.width, 3840);
      expect(pick.tier, HeroWideTier.uhd);

      // 只有 FHD Backdrop → 取 FHD。
      final fhd = pickHeroImage(
        [img('Backdrop', w: 1920, h: 1080, bytes: 200000)],
        target: HeroImageTarget.wide,
      )!;
      expect(fhd.tier, HeroWideTier.fhd);
    });

    test('Size=0（本库实测）不再误杀——bpp 不参与淘汰', () {
      // 3840×2160 但 Size=0：790 会因 bpp=0 全淘汰（轮播消失的真因）。
      final pick = pickHeroImage(
        [img('Backdrop', w: 3840, h: 2160, bytes: 0)],
        target: HeroImageTarget.wide,
      );
      expect(pick, isNotNull);
      expect(pick!.tier, HeroWideTier.uhd);
    });

    test('非目标分辨率淘汰（1280×720 / 2560×1440 / 1600×900）', () {
      for (final w in [1280, 1600, 2560, 1366]) {
        expect(
          pickHeroImage([img('Backdrop', w: w, h: (w * 9 / 16).round())],
              target: HeroImageTarget.wide),
          isNull,
          reason: '${w} 宽不在 1920/3840 档内',
        );
      }
    });

    test('尺寸未知（Width=0）→ 保留为最低优先档', () {
      final unknown = pickHeroImage(
        [img('Backdrop', w: 0, h: 0, bytes: 0)],
        target: HeroImageTarget.wide,
      );
      expect(unknown, isNotNull);
      expect(unknown!.tier, HeroWideTier.unknown);

      // 与 FHD 同场时 FHD 优先。
      final pick = pickHeroImage(
        [
          img('Backdrop', w: 0, h: 0, bytes: 0, index: 1),
          img('Backdrop', w: 1920, h: 1080, bytes: 300000, index: 0),
        ],
        target: HeroImageTarget.wide,
      )!;
      expect(pick.tier, HeroWideTier.fhd);
      expect(pick.imageIndex, 0);
    });

    test('真的没有 Backdrop → null（该条目不进轮播）', () {
      expect(
        pickHeroImage([img('Primary', w: 2000, h: 3000, bytes: 900000)],
            target: HeroImageTarget.wide),
        isNull,
      );
      expect(pickHeroImage(const [], target: HeroImageTarget.wide), isNull);
    });

    test('同档同宽：Size 更大者优先（仅 tie-break）', () {
      final pick = pickHeroImage(
        [
          img('Backdrop', w: 1920, h: 1080, bytes: 100000, index: 0),
          img('Backdrop', w: 1920, h: 1080, bytes: 600000, index: 1),
        ],
        target: HeroImageTarget.wide,
      )!;
      expect(pick.imageIndex, 1);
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

    test('791：年份硬门槛 1970 + 近 20 年软偏好', () {
      final s = src('lib/screens/home/home_screen.dart');
      expect(s, contains('static const int heroMinYear = 1970'));
      expect(s, contains('static int get heroRecentFloor'));
      expect(s, contains('_passesHeroYear('));
      expect(s, contains('_isRecentHeroYear('));
      // 抽 6 条时档位升序 + 近 20 年优先。
      expect(s, contains('final tiers = byTier.keys.toList()..sort();'));
      expect(s, contains('final recent = ['));
    });

    test('791：探测空数组也回退（不能把「无结果」当「无图」）', () {
      final s = src('lib/screens/home/home_screen.dart');
      expect(s, contains('infos == null || infos.isEmpty'),
          reason: 'null 与空数组都要回退');
      expect(s, contains('_HeroWidePick(fb, HeroWideTier.unknown.rank)'),
          reason: '回退按尺寸未知档保留');
    });

    test('791：封面兜底（宽图不足 → 竖版顶上，且清掉不合格 Backdrop）', () {
      final s = src('lib/screens/home/home_screen.dart');
      expect(s, contains('static const int heroMinWidePool = 3'));
      expect(s, contains('stripBackdrop: true'));
      expect(s, contains('heroTier: 9'), reason: '兜底排在宽图之后');
      final hero = src('lib/widgets/home_hero_carousel.dart');
      expect(hero, contains('stripBackdrop ? null : item.backdropUrl'));
    });

    test('791：宽图候选池不再只收有 Backdrop 的条目（防池空）', () {
      final s = src('lib/screens/home/home_screen.dart');
      expect(s, contains('if (wide ? (hasWide || hasPoster) : hasPoster)'),
          reason: '无 Backdrop 但可封面兜底的条目也进池');
    });

    test('缓存 v3（791 语义变更旧格式丢弃）', () {
      final s = src('lib/services/home_hero_cache.dart');
      expect(s, contains('schemaVersion = 3'));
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
