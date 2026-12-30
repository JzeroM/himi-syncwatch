import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/shell/shell_push_observer.dart';
import 'package:himi_syncwatch/widgets/home_hero_carousel.dart';

/// 786：轮播观感 + 壳层修正守卫。
///
/// 用户拍板：
/// - 轮播取**横版背景图（Backdrop）**、画质拉满；
/// - 观感增强：Ken Burns 停留微缩放、翻页淡入、去色带噪点、采样 high；
/// - 首页轮播**顶到窗口最沿**（系统三钮浮在图上）；
/// - push 页覆盖时壳层胶囊收起（防透明 push 页串出胶囊）；
/// - 详情页 hero 与轮播共用 hero 槽位（q100 + high 采样）。
void main() {
  String src(String p) => File(p).readAsStringSync();
  final carousel = src('lib/widgets/home_hero_carousel.dart');
  final shell = src('lib/screens/shell/desktop_shell.dart');
  final detail = src('lib/screens/detail/detail_screen.dart');
  final search = src('lib/screens/search/global_search_screen.dart');
  final router = src('lib/core/router.dart');
  final model = src('lib/models/media_item.dart');
  final urlUtil = src('lib/utils/emby_image_url.dart');

  group('786 轮播取图与画质', () {
    const item = HomeHeroItem(
      title: 't',
      imageUrl: 'poster.jpg',
      backdropUrl: 'backdrop.jpg',
    );

    test('桌面/TV 优先横版背景图；手机仍用封面图', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(HomeHeroCarousel.heroImageUrl(item), 'backdrop.jpg');
      expect(HomeHeroCarousel.heroImageUrl(item, wide: true), 'backdrop.jpg');
      // 缺 Backdrop 回退封面。
      const noBackdrop = HomeHeroItem(title: 't', imageUrl: 'poster.jpg');
      expect(HomeHeroCarousel.heroImageUrl(noBackdrop), 'poster.jpg');
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(HomeHeroCarousel.heroImageUrl(item), 'poster.jpg');
      debugDefaultTargetPlatformOverride = null;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
    });

    test('hero 槽位画质 = q100（详情页 + 轮播共用）', () {
      expect(urlUtil, contains('maxWidth: 3840, quality: 100'));
    });

    test('Backdrop 宽幅 URL 与缩略档同画质', () {
      expect(model, contains('Images/Backdrop?maxWidth=1600'));
      expect(model, contains('Images/Backdrop?maxHeight=400&quality=100'));
    });
  });

  group('786 轮播观感增强', () {
    test('Ken Burns + 翻页淡入 + 去色带噪点（836 方案 D 叠化）', () {
      expect(carousel, contains('_KenBurnsFade'));
      expect(carousel, contains('active ? 1.04 : 1.0'),
          reason: '停留期缓慢放大 4%，且只在激活页启动');
      expect(carousel, contains('_RevealIn'),
          reason: '叠化层文字错峰淡入（替代旧黑罩 150ms）');
      expect(carousel, contains('transitionDuration = Duration(milliseconds: 800)'),
          reason: '自动切换叠化 800ms');
      expect(carousel, contains('easeInOutCubic'));
      expect(carousel, contains('_HeroGrain'), reason: '噪点去色带');
    });

    test('图片采样 high（轮播 + 详情 hero）', () {
      expect(carousel, contains('filterQuality: FilterQuality.high'));
      expect(detail, contains('filterQuality: FilterQuality.high'));
      expect(src('lib/widgets/emby_image.dart'),
          contains('FilterQuality filterQuality'));
    });

    test('仅缺 Backdrop 回退封面时才上部裁切', () {
      expect(carousel, contains('item.backdropUrl == null'));
    });
  });

  group('786 壳层修正', () {
    test('首页内容顶部内缩 0（轮播顶到窗口最沿）', () {
      expect(shell, contains('isHome ? 0.0 : DesktopShellLayout.topRowHeight'));
      expect(shell, isNot(contains('Duration(milliseconds: 120)')),
          reason: '胶囊不再随滚动收起');
    });

    test('安全轨道恢复（胶囊常驻，内容行避让）', () {
      // 792：胶囊瘦身 44 → 轨道 84 → 76。
      expect(shell, contains('static const double railWidth = 76'));
      expect(src('lib/screens/home/home_screen.dart'),
          contains('DesktopShellLayout.railWidth'));
    });

    test('push 覆盖观察者接线（go_router observers）', () {
      // 832：observers 增挂 PageOpenTraceObserver（PagePerf 首开打点），
      // ShellPushObserver 仍在（覆盖收起逻辑不许被挤掉）。
      expect(router, contains('shellPushObserver, PageOpenTraceObserver()'));
      expect(shell, contains('ShellPushObserver.visibility'));
    });

    test('搜索结果页桌面顶部让出 44（不再压在三钮上）', () {
      expect(search, contains('chromeInset'));
      expect(search, contains('WindowControls.frameless.value'));
    });
  });

  group('786 ShellPushObserver', () {
    testWidgets('push 页 → 覆盖；pop → 恢复', (tester) async {
      ShellPushObserver.resetForTest();
      final obs = ShellPushObserver();
      final child = MaterialPageRoute<void>(
        builder: (_) => const SizedBox.shrink(),
      );
      obs.didPush(child, null);
      await tester.pump(); // notify 走 microtask（787 防 build 期间 setState）
      expect(ShellPushObserver.visibility.value, isTrue,
          reason: 'push 页覆盖 shell → 胶囊收起');
      obs.didPop(child, null);
      await tester.pump();
      expect(ShellPushObserver.visibility.value, isFalse,
          reason: 'pop 回来恢复');
      ShellPushObserver.resetForTest();
    });
  });
}
