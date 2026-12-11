import 'dart:io';

import 'package:flutter/foundation.dart' show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/window_bounds_store.dart';
import 'package:himi_syncwatch/utils/poster_grid.dart';
import 'package:himi_syncwatch/widgets/home_hero_carousel.dart';

/// 708：桌面比例 / logo / 网格 / 窗口记忆守卫。
void main() {
  group('背景图比例（按参考图 min(宽×0.5625, 屏高×0.70)）', () {
    test('常量：视口上限 0.70、钳制 240~720', () {
      expect(HomeHeroCarousel.desktopViewportCapRatio, 0.70);
      expect(HomeHeroCarousel.desktopHeroHeightMax, 720);
      expect(HomeHeroCarousel.desktopHeroHeightMin, 240);
      expect(HomeHeroCarousel.desktopCarouselHeightRatio, 0.5625);
    });

    // flutter test 默认模拟 Android → 强制 Windows 走桌面分支。
    test('1920×1080 → 720 高（旧版只有 480）', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final h = HomeHeroCarousel.carouselHeightFor(1920, 1080);
      expect(h, greaterThanOrEqualTo(700),
          reason: '1920 宽下 0.5625×1920=1080 被屏高×0.7=756 再钳 720');
      expect(h, lessThanOrEqualTo(720));
    });

    test('1366×768 → ≥500（旧版 384 被 0.5 屏高卡死）', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final h = HomeHeroCarousel.carouselHeightFor(1366, 768);
      expect(h, greaterThanOrEqualTo(500), reason: '768×0.7=537');
    });

    test('矮窗仍被钳制不破视口', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final h = HomeHeroCarousel.carouselHeightFor(1920, 500);
      expect(h, lessThanOrEqualTo(350), reason: '500×0.7=350');
    });
  });

  group('Windows logo 放大（360，其余 180）', () {
    test('常量成对', () {
      expect(HomeHeroCarousel.windowsLogoWidth, 360);
      expect(HomeHeroCarousel.logoWidth, 180);
    });

    test('logoWidthOf 按平台返回（源码守卫：仅 windows 分支放大）', () {
      final src =
          File('lib/widgets/home_hero_carousel.dart').readAsStringSync();
      expect(src, contains('defaultTargetPlatform == TargetPlatform.windows'),
          reason: '仅 Windows 放大（macOS/Linux 保持 180）');
      expect(src, contains('_isWindowsLogo ? windowsLogoWidth : logoWidth'));
    });
  });

  group('桌面网格大卡（÷200）', () {
    test('1920 桌面 → 9 列（现状 ÷153 是 12 列）', () {
      expect(
          posterGridColumns(width: 1920, tvMode: false, desktop: true), 9);
    });
    test('1200 桌面 → 6 列', () {
      expect(posterGridColumns(width: 1200, tvMode: false, desktop: true), 6);
    });
    test('非桌面行为不变（÷153）', () {
      expect(posterGridColumns(width: 1920, tvMode: false, desktop: false),
          12);
    });
  });

  group('窗口几何记忆', () {
    test('save → load 往返（711 普通 JSON 文件）', () async {
      final dir = await Directory.systemTemp.createTemp('wb_test');
      addTearDown(() => dir.delete(recursive: true));
      final store = WindowBoundsStore(file: File('${dir.path}/wb.json'));
      await store.save(const WindowBounds(
          x: 10, y: 20, width: 1440, height: 900));
      final b = await store.load();
      expect(b, isNotNull);
      expect(b!.width, 1440);
      expect(b.height, 900);
      expect(b.x, 10);
      expect(b.maximized, isFalse);
    });

    test('小于最小尺寸不恢复 / 损坏 JSON 容错', () async {
      final dir = await Directory.systemTemp.createTemp('wb_test2');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/wb.json');
      final store = WindowBoundsStore(file: f);
      await store.save(
          const WindowBounds(x: 0, y: 0, width: 800, height: 500));
      expect(await store.load(), isNull, reason: '800<960 不恢复');

      f.writeAsStringSync('broken{');
      expect(await store.load(), isNull, reason: '损坏容错');
    });

    test('saveSync 同步原子写（tmp+rename，关闭链零 await）', () async {
      final dir = await Directory.systemTemp.createTemp('wb_test3');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/wb.json');
      final store = WindowBoundsStore(file: f);
      // 同步写：不 await 也已落盘（关闭链语义）。
      store.saveSync(
          const WindowBounds(x: 1, y: 2, width: 1280, height: 800));
      expect(f.existsSync(), isTrue);
      expect(f.readAsStringSync(), contains('"w":1280'));
      // 原子写不留 tmp 残留
      expect(File('${dir.path}/wb.json.tmp').existsSync(), isFalse);
    });

    test('711 关闭链零异步（onWindowClose 只 saveSync）', () {
      final src = File('lib/main.dart').readAsStringSync();
      final i = src.indexOf('void onWindowClose() {\n    // 711');
      expect(i, greaterThan(0),
          reason: '关闭回调必须是同步版（零 await）');
      final body = src.substring(i, i + 400);
      expect(body, contains('saveSync(b)'));
      expect(body, isNot(contains('await ')),
          reason: '关闭回调里不得出现 await（引擎拆除竞态根因）');
      expect(body, isNot(contains('getBounds')),
          reason: '关闭时不得调通道 getBounds（应答打到已释放引擎）');
    });

    test('运行期事件节流缓存（onWindowMoved/Resized 更新）', () {
      final src = File('lib/main.dart').readAsStringSync();
      expect(src, contains('void onWindowMoved()'));
      expect(src, contains('void onWindowResized()'));
      expect(src, contains('_refreshCache()'));
    });

    test('main.dart 挂了最小尺寸与恢复（源码守卫）', () {
      final src = File('lib/main.dart').readAsStringSync();
      expect(src, contains('setMinimumSize(const Size(960, 600))'));
      expect(src, contains('WindowBoundsStore().load()'));
      expect(src, contains('_WindowBoundsListener'));
    });
  });

  group('桌面详情页重排（源码守卫）', () {
    final src =
        File('lib/screens/detail/detail_screen.dart').readAsStringSync();

    test('lead：右三下拉框 + IntrinsicHeight 等高', () {
      expect(src, contains('_buildDesktopLead'));
      expect(src, contains('_buildDesktopSelectColumn'));
      expect(src, contains('IntrinsicHeight'));
      expect(src, contains('DesktopSelectBox'));
    });

    test('操作行不拉伸（桌面分支无 Expanded）+ 播放钮限宽 260', () {
      expect(src, contains('ConstrainedBox(\n                constraints: const BoxConstraints(maxWidth: 260)'));
      // 桌面分支 Row(mainAxisSize.min)
      expect(src, contains('if (isDesk)'));
    });

    test('正文去版本区块（showMovieVersions 含 !isDesk）', () {
      expect(src, contains('&& !isDesk'));
    });

    test('徽章+类型合一行 / 评分行下移 / 简介复用方法', () {
      expect(src, contains('_buildOverviewLine'));
      // 712：桌面 lead 简介必须左对齐（末行跟随）——真机 221 第二行居中。
      expect(src, contains('_buildOverviewLine(item, tv: tv, alignStart: true)'));
      expect(src, contains('textAlign: alignStart ? TextAlign.start : TextAlign.center'));
      expect(src, contains('_buildRatingsLine'));
      expect(src, contains('item.genres.join'));
    });

    test('字幕/音轨图标钮桌面隐藏（下拉框接管）', () {
      expect(src, contains('hideTrackSelectors: isDesk'));
      final ts = File('lib/screens/detail/track_selectors.dart')
          .readAsStringSync();
      expect(ts, contains('this.hideTrackSelectors = false'));
      expect(ts,
          contains('subtitleStreams.isNotEmpty && !hideTrackSelectors'));
    });
  });

  group('主题色 ColorScheme（源码守卫）', () {
    test('seed 接 themeColor、primary 保原色、onPrimary 亮度适配', () {
      final src = File('lib/core/app.dart').readAsStringSync();
      expect(src, contains('_accentColorScheme(brightness, themeColor)'));
      expect(src, contains('primary: accent'));
      expect(src, contains('accent.computeLuminance() > 0.55'));
      expect(
          src,
          contains(
              "themeColor != null ? Color(themeColor) : UiTokens.defaultThemeColor"),
          reason: '755：默认主题色改紫色——回退走 UiTokens.defaultThemeColor 单一来源');
    });

    test('导航选中标签文字跟随主题（四处）', () {
      expect(
          File('lib/screens/shell/shell_nav_bar.dart').readAsStringSync(),
          contains('selectedLabelColor: accent'));
      expect(
          File('lib/screens/shell/fluid_glass_nav_bar.dart').readAsStringSync(),
          contains('UiTokens.navAccent(ref.watch('));
      expect(
          File('lib/screens/shell/squircle_nav_bar.dart').readAsStringSync(),
          contains('708：选中标签文字跟随主题色'));
      expect(
          File('lib/screens/shell/shell_side_drawer.dart').readAsStringSync(),
          contains('708：选中态文字跟随主题色'));
      expect(
          File('lib/widgets/glass/glass_refresh_indicator.dart')
              .readAsStringSync(),
          contains('708：下拉刷新主色弧跟随主题色'));
    });
  });

  group('播放器不动（反向守卫）', () {
    test('播放器内无 themeColor 跟随（保持固定靛蓝）', () {
      final src =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(src.contains('UiTokens.navAccent'), isFalse,
          reason: '用户拍板：播放器不跟随主题色');
    });
  });
}
