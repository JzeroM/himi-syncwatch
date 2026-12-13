import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/ui/liquid_spring.dart';

/// 773：全站「液态揭开」转场统一 + 卡片展开全入口 + 房间标题带守卫。
///
/// 用户拍板（Option A）：
/// - 层级跳转 = 右向帘幕揭开 + 淡入浮现（返回逆播）；
/// - tab 同级切换 = 同曲线淡化（无方向）；
/// - 设置子页并入帘幕（`_fadePage` 退役）；
/// - 详情卡片展开全入口（763 退役的 Hero 落点反转）；
/// - 播放器淡入 / CRT 退出**保留**（transitions_762_test 已钉）；
/// - 房间/常规播放器路由 opaque 化（透明 Scaffold 透下层 = 标题带乱象真因）。
void main() {
  String src(String p) => File(p).readAsStringSync();

  group('C：LiquidSpring 弹簧曲线', () {
    double peak(List<double> samples) => samples.reduce(math.max);

    test('端点恒 0→1（三档）', () {
      for (final s in [LiquidSpring.gentle, LiquidSpring.bouncy, LiquidSpring.snappy]) {
        expect(s.transform(0), 0, reason: s.name);
        expect(s.transform(1), moreOrLessEquals(1, epsilon: 0.002),
            reason: s.name);
      }
    });

    test('过冲界：gentle ≈4% / bouncy ≈10% / snappy 0（勿随手改数）', () {
      double overshoot(Curve c) {
        final samples = <double>[];
        for (var i = 0; i <= 200; i++) {
          samples.add(c.transform(i / 200));
        }
        return peak(samples) - 1;
      }

      final g = overshoot(LiquidSpring.gentle);
      final b = overshoot(LiquidSpring.bouncy);
      final s = overshoot(LiquidSpring.snappy);
      expect(g, inInclusiveRange(0.02, 0.06), reason: 'gentle 过冲 ≈4%');
      expect(b, inInclusiveRange(0.07, 0.13), reason: 'bouncy 过冲 ≈10%');
      expect(s, moreOrLessEquals(0, epsilon: 0.002), reason: 'snappy 无过冲');
    });

    test('中段单调上行（无振荡回跌）', () {
      for (final sp in [LiquidSpring.gentle, LiquidSpring.bouncy]) {
        var prev = 0.0;
        var peakSeen = 0.0;
        for (var i = 1; i <= 100; i++) {
          final v = sp.transform(i / 100);
          if (v >= peakSeen) {
            peakSeen = v;
          } else {
            // 过峰后的衰减尾巴允许；峰前不允许回跌。
            expect(peakSeen, greaterThan(0.95),
                reason: '${sp.name} 峰前不得回跌（i=$i）');
          }
          prev = v;
        }
        expect(prev, greaterThan(0.99));
      }
    });
  });

  group('转场统一（Option A）源码守卫', () {
    test('设置子页并入主题帘幕（_fadePage 退役）', () {
      final router = src('lib/core/router.dart');
      expect(router, isNot(contains('_fadePage(')),
          reason: '773：淡入淡出专用页不得再被调用');
      expect(router, contains('_themePage('),
          reason: '设置子页统一入口（走主题帘幕）');
    });

    test('房间/常规播放器 opaque 化；单人 Qt 透出保留', () {
      final router = src('lib/core/router.dart');
      // 单人 Qt 分支（NoBarrierPage）必须保持 opaque: false（698 N85 拍板）。
      expect(
          RegExp(r'NoBarrierPage<void>\([\s\S]{0,200}opaque: false')
              .hasMatch(router),
          isTrue,
          reason: '单人 Qt 零尺寸透出详情页功能不得丢');
      // 房间/常规分支 CustomTransitionPage 必须 opaque: true（773 标题带
      // 乱象真因 = 透明 Scaffold 透下层首页）。
      expect(
          RegExp(r'CustomTransitionPage<void>\([\s\S]{0,400}opaque: true')
              .hasMatch(router),
          isTrue,
          reason: '房间双窗/常规全屏播放器不得透下层');
    });

    test('tab 切换淡化（_FadeInOnKeyChange，无方向语义）', () {
      final shell = src('lib/screens/shell/shell_side_drawer.dart');
      expect(shell, contains('_FadeInOnKeyChange('),
          reason: 'tab 同级切换 = 同曲线淡化');
      expect(shell, contains('LiquidSpring.snappy'),
          reason: '淡化曲线同源（snappy 无过冲，透明度不过冲）');
    });

    test('抽屉曲线统一走 LiquidSpring（773 C 单源）', () {
      final shell = src('lib/screens/shell/shell_side_drawer.dart');
      expect(shell, contains('LiquidSpring.gentle.transform(_controller.value)'),
          reason: '抽屉液态回弹 = 全站弹簧语义单源');
    });

    test('播放器转场不动（淡入/CRT 保留——额外钉）', () {
      final router = src('lib/core/router.dart');
      // 进场 150ms 纯淡入（766 拍板）。
      expect(
          router,
          contains(
              'transitionDuration: const Duration(milliseconds: 150)'),
          reason: '播放器进场淡入不得改');
    });
  });

  group('A：卡片展开全入口守卫', () {
    test('共享飞行体在 poster_hero（全入口复用）', () {
      final hero = src('lib/widgets/poster_hero.dart');
      expect(hero, contains('class PosterHero'));
      expect(hero, contains('LiquidSpring.gentle'),
          reason: '飞行体弹簧化');
      expect(hero, contains('_smoothstep'),
          reason: '落位段大图平滑衔接（替代硬 55% 阈值）');
    });

    test('详情 Hero 落点恢复（763 退役的反转），标签配对', () {
      final detail = src('lib/screens/detail/detail_screen.dart');
      expect(detail, contains('PosterHero('),
          reason: '详情 hero 块落点恢复');
      expect(detail, contains('posterHeroTag(item.id)'),
          reason: '落点标签 = 入口标签（poster_ 前缀配对）');
    });

    test('全部海报卡入口传统一标签', () {
      final cases = {
        'lib/screens/home/home_screen.dart': 'posterHeroTag(item.id)',
        'lib/screens/category/category_screen.dart': 'posterHeroTag(',
        'lib/screens/favorites/favorites_screen.dart': 'posterHeroTag(',
        'lib/screens/favorites/favorites_all_screen.dart': 'posterHeroTag(',
        'lib/screens/search/global_search_screen.dart':
            'posterHeroTag(r.item.id)',
        'lib/screens/home/tmdb_home_view.dart':
            'posterHeroTag(entry.item.id)',
        'lib/screens/tmdb/tmdb_grid_screen.dart':
            'posterHeroTag(entry.item.id)',
        'lib/screens/detail/media_details_section.dart':
            'posterHeroTag(sim.id)',
        'lib/widgets/continue_watching_card.dart':
            'posterHeroTag(item.seriesId ?? item.id)',
        'lib/widgets/favorite_episode_card.dart':
            'posterHeroTag(item.seriesId ?? item.id)',
      };
      cases.forEach((path, needle) {
        expect(src(path), contains(needle),
            reason: '$path 未接入统一标签（773 全入口拍板）');
      });
    });

    test('旧的标签变体不得回退（server 后缀 / 字面 poster_ 拼接）', () {
      final search = src('lib/screens/search/global_search_screen.dart');
      expect(search, isNot(contains("'poster_\${r.item.id}_")),
          reason: '搜索页来源后缀标签退役（统一 posterHeroTag）');
      final hero = src('lib/widgets/poster_hero.dart');
      expect(hero, contains("=> 'poster_\$id'"),
          reason: '标签拼接单源（posterHeroTag）');
    });
  });
}
