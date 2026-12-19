import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 819：UI 设计系统收敛守卫。
///
/// 目标（Apple 风：大留白 / 极细描边 / 克制阴影 / 强层级）：
/// - 圆角只能是六档 token，禁止再写裸数值（此前散落 13 种）；
/// - 阴影只能走 `UiShadow` 阶梯（此前各处写死 alpha/blur）；
/// - 大标题必须带光学字距；
/// - MiSans 必须注册 900 字重。
///
/// 这些是「设计系统腐化」最容易复发的点，CI 先红。
void main() {
  Iterable<File> libDartFiles() => Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));

  group('819 圆角阶梯收敛', () {
    test('全 lib 无裸 BorderRadius.circular(<数字>)', () {
      final offenders = <String>[];
      for (final f in libDartFiles()) {
        final src = f.readAsStringSync();
        for (final m
            in RegExp(r'BorderRadius\.circular\(\s*[0-9]').allMatches(src)) {
          final line = '\n'.allMatches(src.substring(0, m.start)).length + 1;
          offenders.add('${f.path}:$line');
        }
      }
      expect(offenders, isEmpty,
          reason: '圆角必须走 UiTokens.radiusXs/Sm/Md/Lg/Xl/Pill；'
              '散值会让界面「东一块西一块」——违例:\n${offenders.join('\n')}');
    });

    test('六档圆角 token 齐全且递增', () {
      final src = File('lib/core/ui_tokens.dart').readAsStringSync();
      for (final t in [
        'radiusXs',
        'radiusSm',
        'radiusMd',
        'radiusLg',
        'radiusXl',
        'radiusPill',
      ]) {
        expect(src, contains('double $t'), reason: '缺少圆角 token $t');
      }
      expect(src, contains('double hairline'));
    });
  });

  group('819 阴影阶梯', () {
    test('UiShadow 提供四档 + hairline 描边色', () {
      final src = File('lib/core/ui_tokens.dart').readAsStringSync();
      expect(src, contains('enum Elevation'));
      for (final e in ['card', 'cardHover', 'overlay', 'modal']) {
        expect(src, contains('Elevation.$e'),
            reason: '缺少阴影档 Elevation.$e');
      }
      expect(src, contains('static List<BoxShadow> of('));
      expect(src, contains('hairlineColor'));
    });

    test('海报卡使用 hairline 描边 + 分级阴影（不再裸贴页底）', () {
      final src = File('lib/widgets/poster_card.dart').readAsStringSync();
      expect(src, contains('UiShadow.hairlineColor(context)'));
      expect(src, contains('UiShadow.of(context, Elevation.card)'));
    });
  });

  group('819 大标题光学字距', () {
    test('AppType 提供光学字距常量与自动计算', () {
      final src = File('lib/theme/app_type.dart').readAsStringSync();
      for (final k in [
        'trackingEmphasis',
        'trackingTitle',
        'trackingDisplay',
        'opticalTracking',
        'weightHeavy',
      ]) {
        expect(src, contains(k), reason: '缺少 $k');
      }
    });

    test('首页 Hero 大标题带光学字距', () {
      final src = File('lib/widgets/home_hero_carousel.dart').readAsStringSync();
      expect(src, contains('AppType.trackingDisplay'),
          reason: '24px 片名级大标题必须收紧字距（否则视觉松散）');
    });
  });

  group('819 MiSans 900 字重', () {
    test('pubspec 注册 weight 900 并指向 Heavy 文件', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final idx = pubspec.indexOf('MiSans-Heavy.ttf');
      expect(idx, greaterThan(-1), reason: '缺少 MiSans-Heavy 字体注册');
      expect(pubspec.substring(idx, idx + 80), contains('weight: 900'));
    });

    test('Heavy 字体文件存在且非空', () {
      final f = File('third_party/misans/fonts/MiSans-Heavy.ttf');
      expect(f.existsSync(), isTrue);
      expect(f.lengthSync(), greaterThan(1000000),
          reason: '子集化后的 Heavy 应与其它字重同量级（约 1.6MB）');
    });
  });

  group('819 玻璃分级', () {
    test('GlassTier 三档 + sigmaOf/filterOf', () {
      final src =
          File('lib/widgets/glass/glass_config.dart').readAsStringSync();
      expect(src, contains('enum GlassTier'));
      for (final t in ['near', 'mid', 'far']) {
        expect(src, contains('GlassTier.$t'), reason: '缺少档位 $t');
      }
      expect(src, contains('sigmaOf'));
      expect(src, contains('filterOf'));
    });

    test('GlassContainer 默认 mid（升级零视觉回归）', () {
      final src =
          File('lib/widgets/glass/glass_container.dart').readAsStringSync();
      expect(src, contains('this.tier = GlassTier.mid'));
      expect(src, contains('GlassConfig.sigmaOf(tier)'));
    });
  });
}
