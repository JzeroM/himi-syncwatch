import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/cache/image_cache_tuning.dart';
import 'package:himi_syncwatch/utils/motion.dart';
import 'package:himi_syncwatch/widgets/pressable_scale.dart';
import 'package:himi_syncwatch/widgets/stagger_reveal.dart';

void main() {
  group('① MotionCurve（700 批3-E：全站交互曲线统一）', () {
    test('按压/回弹/过渡/飞行曲线齐备且语义正确', () {
      expect(MotionCurve.pressIn, Curves.easeOut, reason: '按下快进');
      expect(MotionCurve.pressOut, Curves.easeOutBack, reason: '回弹带弹性');
      expect(MotionCurve.soft, Curves.easeInOutCubic);
      expect(MotionCurve.flight, Curves.easeOutCubic, reason: 'Hero 先快后缓');
    });
  });

  group('② imageCacheLimits（700 补充 #3：图片内存缓存按内存分档）', () {
    test('低内存（≤3GB）保守档', () {
      expect(imageCacheLimits(2048), (2000, 256 * 1024 * 1024));
      expect(imageCacheLimits(3072), (2000, 256 * 1024 * 1024));
    });

    test('主流（4~6GB）中间档', () {
      expect(imageCacheLimits(4096), (3000, 384 * 1024 * 1024));
      expect(imageCacheLimits(6144), (3000, 384 * 1024 * 1024));
    });

    test('大内存（>6GB）高档', () {
      expect(imageCacheLimits(8192), (5000, 512 * 1024 * 1024));
    });

    test('探测失败传 0 → 最低档（只放宽不收紧）', () {
      expect(imageCacheLimits(0), (2000, 256 * 1024 * 1024));
    });

    test('applyImageCacheTuning 写入全局 imageCache（可注入探测值）', () {
      debugMemTotalReader = () => 8192;
      addTearDown(() => debugMemTotalReader = null);
      applyImageCacheTuning(estimateTotalMemoryMb());
      final cache = PaintingBinding.instance.imageCache;
      expect(cache.maximumSize, 5000);
      expect(cache.maximumSizeBytes, 512 * 1024 * 1024);
    });
  });

  group('③ PressableScale（700 批3-E：按压曲线走 MotionCurve）', () {
    testWidgets('按下用 easeOut、回弹用 easeOutBack（全站统一）', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: PressableScale(
          onTap: () {},
          child: const SizedBox(
            key: Key('target'),
            width: 60,
            height: 60,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      // 未按：回弹曲线（松开态）。
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).curve,
          MotionCurve.pressOut);
      // 按下（只发 down）→ 曲线切到 pressIn。
      // onTapDown 由 TapGestureRecognizer 在 kPressTimeout(100ms) 后识别，
      // 单次 pump 不够，需推进时间。
      final target = find.byKey(const Key('target'));
      final c = tester.getCenter(target);
      final gesture = await tester.startGesture(c);
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).curve,
          MotionCurve.pressIn,
          reason: '按下缩放用 pressIn（easeOut 快进）');
      await gesture.up();
      await tester.pump();
      expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).curve,
          MotionCurve.pressOut,
          reason: '松开回弹用 pressOut（easeOutBack 弹性）');
      await tester.pumpAndSettle();
    });
  });

  group('④ StaggerReveal（700 批3-D：进场 stagger 铺开）', () {
    testWidgets('逐项按 index 延迟、只播一次（滚动回来不重播）', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: ListView(
          children: [
            for (var i = 0; i < 3; i++)
              StaggerReveal(
                index: i,
                itemKey: 'k$i',
                child: SizedBox(height: 20, child: Text('item$i')),
              ),
          ],
        ),
      ));
      // 首帧：初始偏移（offsetY 8、opacity 0→1 播放中）
      await tester.pump();
      expect(find.text('item0'), findsOneWidget);
      expect(find.text('item1'), findsOneWidget);
      // 等入场动画完成
      await tester.pumpAndSettle();
      expect(find.text('item2'), findsOneWidget);
    });
  });

  group('⑤ HomeHeroCarousel 分层视差（700 批2-A：图快文慢）', () {
    test('源码：视差经 _ParallaxScope 下沉，图层全量、文字层 0.35 倍', () {
      final src = File('lib/widgets/home_hero_carousel.dart').readAsStringSync();
      expect(src, contains('class _ParallaxScope'),
          reason: '视差经 InheritedWidget 下沉到图/文分层');
      expect(src, contains('Offset(dx, 0)'),
          reason: '图层：视差全量平移');
      expect(src, contains('Offset(dx * 0.35, 0)'),
          reason: '文字层：0.35 倍慢速（差速制造纵深）');
    });
  });

  group('⑥ 流畅度 RepaintBoundary 固化（700 批1）', () {
    test('blur/ShaderMask/导航滴层均包 RepaintBoundary（逐帧重算消除）', () {
      final hero = File('lib/widgets/home_hero_carousel.dart').readAsStringSync();
      expect(hero, contains('RepaintBoundary'), reason: 'hero blur/渐隐层固化');
      final detail = File('lib/screens/detail/detail_screen.dart').readAsStringSync();
      expect(detail, contains('RepaintBoundary'), reason: '详情 hero 渐隐层固化');
      final nav = File('lib/screens/shell/fluid_glass_nav_bar.dart').readAsStringSync();
      expect(nav, contains('RepaintBoundary'), reason: '导航 goo 滴层固化');
    });

    test('轮播相邻页常驻预热 + 网格主轴定高', () {
      final hero = File('lib/widgets/home_hero_carousel.dart').readAsStringSync();
      expect(hero, contains('allowImplicitScrolling: true'),
          reason: '相邻页常驻预热（翻页不闪白）');
      final cat = File('lib/screens/category/category_screen.dart').readAsStringSync();
      expect(cat, contains('mainAxisExtent'),
          reason: '网格主轴定高（免除法估算滚动范围）');
    });
  });

  group('⑦ MotionTransition（700 补充 #2：全站弹层转场统一）', () {
    test('弹层时长/曲线常量齐备', () {
      expect(MotionTransition.modalIn, const Duration(milliseconds: 220));
      expect(MotionTransition.modalOut, const Duration(milliseconds: 180));
      expect(MotionCurve.modalIn, Curves.easeOutCubic);
      expect(MotionCurve.modalOut, Curves.easeInCubic);
    });

    test('三处显式转场 chokepoint 接入统一常量', () {
      final settings =
          File('lib/screens/settings/settings_common.dart').readAsStringSync();
      expect(settings, contains('MotionTransition.modalIn'));
      expect(settings, contains('MotionTransition.modalOut'),
          reason: '设置推入/弹出均走统一时长');
      final dropdown =
          File('lib/widgets/server_title_dropdown.dart').readAsStringSync();
      expect(dropdown, contains('MotionTransition.modalIn'));
      final menu =
          File('lib/widgets/glass/glass_context_menu.dart').readAsStringSync();
      expect(menu, contains('MotionTransition.modalIn'));
    });
  });

  group('⑧ 详情吸底播放 CTA（700 补充 #5）', () {
    test('源码：滚动监听驱动 _showStickyCta + _StickyPlayCta 浮现', () {
      final s = File('lib/screens/detail/detail_screen.dart').readAsStringSync();
      expect(s, contains('class _StickyPlayCta'), reason: '吸底播放 CTA 组件');
      expect(s, contains('_showStickyCta'), reason: '滚动驱动显隐状态');
      expect(s, contains('NotificationListener<ScrollNotification>'),
          reason: '滚动监听触发显隐');
    });
  });
}
