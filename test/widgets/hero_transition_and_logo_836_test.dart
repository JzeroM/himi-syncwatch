import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/home_hero_carousel.dart';

/// 836：轮播方案 D（三层叠化）+ 手机 MPV 标识图居中（对齐 MDK）。
void main() {
  final carousel = File('lib/widgets/home_hero_carousel.dart').readAsStringSync();
  final ambient = File('lib/widgets/artwork_ambient_background.dart').readAsStringSync();
  final kotlin = File(
    'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/'
    'NativePlayerScreenView.kt',
  ).readAsStringSync();
  final ohos = File(
    'plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/'
    'HimiNativePlayerView.ets',
  ).readAsStringSync();

  group('836 轮播方案 D：电影级三层叠化', () {
    test('自动切换 duration 800ms（lean 600ms）+ easeInOutCubic', () {
      expect(HomeHeroCarousel.transitionDuration,
          const Duration(milliseconds: 800));
      expect(HomeHeroCarousel.leanTransitionDuration,
          const Duration(milliseconds: 600));
      expect(carousel, contains('transitionDuration = Duration(milliseconds: 800)'));
      expect(carousel, contains('leanTransitionDuration = Duration(milliseconds: 600)'));
      expect(carousel, contains('Curves.easeInOutCubic'));
      // 自动切换不再走 420ms 整页横推。
      expect(carousel, isNot(contains('animateToPage')));
    });

    test('叠化层：旧页渐隐 + 新图原位渐显/轻缩放 + 文字错峰', () {
      expect(carousel, contains('_crossfade'));
      expect(carousel, contains('_transitionTarget'));
      expect(carousel, contains('opacity: t.clamp(0.0, 1.0)'));
      expect(carousel, contains('1.05 - 0.05 * t'));
      expect(carousel, contains('_RevealIn'));
      expect(carousel, contains('delayMs: 0'));
      expect(carousel, contains('delayMs: 90'));
      expect(carousel, contains('delayMs: 160'));
      expect(carousel, contains('delayMs: 230'));
      // 旧黑罩 150ms 淡入 hack 必须移除。
      expect(carousel, isNot(contains('AnimatedOpacity')));
    });

    test('Ken Burns 只在激活页启动；手动滑动也有淡入/轻缩放', () {
      expect(carousel, contains('active ? 1.04 : 1.0'));
      expect(carousel, contains('scale = delta >= 0'));
      expect(carousel, contains('1.0 - delta.abs() * 0.45'));
      expect(carousel, contains('dx: delta * 60'));
      expect(carousel, contains('offset: Offset(dx * 0.35, 0)'));
    });

    test('氛围背景过渡同步到 800ms', () {
      expect(ambient, contains('Duration(milliseconds: 800)'));
      expect(ambient, contains('Curves.easeInOutCubic'));
    });
  });

  group('836 手机 MPV 标识图居中（对齐 MDK EmbyImage 默认 center）', () {
    test('安卓 Logo 用 FIT_CENTER（不再 FIT_START 贴左）', () {
      expect(kotlin,
          contains('logoImage.scaleType = ImageView.ScaleType.FIT_CENTER'));
      expect(kotlin, isNot(contains('logoImage.scaleType = ImageView.ScaleType.FIT_START')));
    });

    test('鸿蒙 UaImage Logo 用 Alignment.Center（不再 TopStart）', () {
      expect(ohos, contains('imageAlign: Alignment.Center'));
      expect(ohos, isNot(contains('imageAlign: Alignment.TopStart')));
    });
  });
}
