import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';
import 'package:himi_syncwatch/widgets/favorite_episode_card.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';

import '../helpers/test_fakes.dart';

/// 721：跨服务器图片鉴权透传回归守卫。
///
/// 【真因（真机：全局搜索飞牛卡全部没海报、Emby 卡正常）】PosterCard/
/// FavoriteEpisodeCard 调 EmbyImage 不传 token → EmbyImage 回退
/// 「当前活跃服务器」token。跨服务器聚合场景（全局搜索/聚合收藏）里
/// 飞牛条目拿到 Emby 的 token → `sys/img` 要求来源服务器 Authorization
/// → 401 → 占位图。tmdb_availability_image 等早已显式传
/// `entry.server.accessToken`，唯卡片链漏了。
MediaItem _item(String id) => MediaItem(
      id: id,
      name: '测试',
      type: 'Movie',
      posterUrl: 'https://srv/Items/$id/Images/Primary',
    );

Widget _wrap(Widget child) => ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
            (ref) => FakeSettingsNotifier(const AppSettings())),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    );

void main() {
  group('721 卡片透传来源服务器鉴权到 EmbyImage', () {
    testWidgets('PosterCard 把 accessToken/userAgent 传给 EmbyImage', (tester) async {
      await tester.pumpWidget(_wrap(
        PosterCard(
          item: _item('a'),
          width: 110,
          accessToken: 'tok-from-source-server',
          userAgent: 'UA-from-source-server',
        ),
      ));

      final img = tester.widget<EmbyImage>(find.byType(EmbyImage));
      expect(img.accessToken, 'tok-from-source-server',
          reason: 'EmbyImage 必须收到**来源服务器** token——'
              '回退活跃服务器 token 就是飞牛海报 401 的根因');
      expect(img.userAgent, 'UA-from-source-server');
    });

    testWidgets('FavoriteEpisodeCard 同样透传', (tester) async {
      await tester.pumpWidget(_wrap(
        FavoriteEpisodeCard(
          item: _item('e'),
          width: 190,
          accessToken: 'tok-ep',
          userAgent: 'UA-ep',
        ),
      ));

      final img = tester.widget<EmbyImage>(find.byType(EmbyImage));
      expect(img.accessToken, 'tok-ep');
      expect(img.userAgent, 'UA-ep');
    });

    testWidgets('不传时留空（单服务器场景维持回退活跃服务器的旧行为）',
        (tester) async {
      await tester.pumpWidget(_wrap(
        PosterCard(item: _item('b'), width: 110),
      ));

      final img = tester.widget<EmbyImage>(find.byType(EmbyImage));
      expect(img.accessToken, isNull);
      expect(img.userAgent, isNull);
    });
  });

  group('721 调用点源码守卫（跨服务器入口必须传来源服务器）', () {
    test('全局搜索结果卡传 r.server 的 token/UA', () {
      final src =
          File('lib/screens/search/global_search_screen.dart').readAsStringSync();
      expect(src, contains('accessToken: r.server.accessToken'),
          reason: '全局搜索是跨服务器聚合——漏传即飞牛卡没海报回潮');
      expect(src, contains('userAgent: r.server.userAgent'));
    });

    test('聚合收藏（收藏页/查看所有）传 entry.server 的 token/UA', () {
      for (final p in [
        'lib/screens/favorites/favorites_screen.dart',
        'lib/screens/favorites/favorites_all_screen.dart',
      ]) {
        final src = File(p).readAsStringSync();
        expect(src, contains('accessToken: entry.server?.accessToken'),
            reason: '$p 聚合模式卡片必须用来源服务器鉴权');
        expect(src, contains('userAgent: entry.server?.userAgent'));
      }
    });

    test('PosterCard/集卡的 EmbyImage 调用透传两个参数', () {
      for (final p in [
        'lib/widgets/poster_card.dart',
        'lib/widgets/favorite_episode_card.dart',
      ]) {
        final src = File(p).readAsStringSync();
        expect(src, contains('accessToken: accessToken'),
            reason: '$p 未把 accessToken 透传给 EmbyImage');
        expect(src, contains('userAgent: userAgent'));
      }
    });
  });
}
