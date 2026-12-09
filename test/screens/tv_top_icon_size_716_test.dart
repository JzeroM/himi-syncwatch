import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/shell/tv_top_nav_bar.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';

import '../helpers/test_fakes.dart';

/// 716/717：TV 顶栏图标尺寸守卫。
///
/// 716 背景：搜索图标此前不传 size → 隐式 IconTheme 默认 24；导航项显式
/// 20——两套来源导致「搜索偏大、其余偏小」。
/// 717 拍板：**照手机端比例（搜索 20 / 导航 18，搜索略大 2）整体放大**
/// 到 TV 观看距离 —— 搜索 26 / 导航 23。
class _SeededEmbyConfig extends EmbyConfigNotifier {
  _SeededEmbyConfig(EmbyServerConfig config) {
    setConfig(config);
  }
}

Widget _wrap(Widget child) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith(
          (ref) => FakeSettingsNotifier(const AppSettings(tvMode: true))),
      embyConfigProvider.overrideWith((ref) => _SeededEmbyConfig(
            EmbyServerConfig(
              id: 's1',
              serverUrl: 'https://x',
              serverName: 'srv',
              serverId: 's1',
              username: 'u',
              accessToken: 'tok',
              userId: 'uid',
            ),
          )),
    ],
    child: MaterialApp(home: Scaffold(body: child)),
  );
}

void main() {
  group('717 TV 顶栏图标尺寸（照手机比例整体放大）', () {
    test('搜索 26 / 导航 23（保留手机端「搜索略大」的主次关系）', () {
      expect(UiTokens.tvTopSearchIconSize, 26);
      expect(UiTokens.tvTopNavIconSize, 23);
      expect(UiTokens.tvTopSearchIconSize,
          greaterThan(UiTokens.tvTopNavIconSize),
          reason: '手机端搜索 20 > 导航 18，TV 端必须保持这个主次关系');
    });

    test('相对手机端按约 1.3 倍放大（远距离观看）', () {
      const phoneSearch = 20.0; // UiTokens.topCapsuleIconSize
      const phoneNav = 18.0; // 包内 GlassTabBar.bottom 默认 iconSize
      expect(UiTokens.tvTopSearchIconSize / phoneSearch,
          inInclusiveRange(1.2, 1.4));
      expect(UiTokens.tvTopNavIconSize / phoneNav, inInclusiveRange(1.2, 1.4));
    });

    testWidgets('TV 顶栏渲染时：搜索 26、导航项 23', (tester) async {
      await tester.pumpWidget(_wrap(const TvTopNavBar(
        currentIndex: 0,
        onSelect: nullSafeOnSelect,
      )));

      final icons = tester
          .widgetList<TintableIcon>(find.byType(TintableIcon))
          .toList();
      expect(icons.length, greaterThanOrEqualTo(4),
          reason: '应渲染搜索 + 3 个导航项');

      // 区分搜索（ComponentIcons.search）与导航项（NavIcons.*）。
      final searchIcons = icons
          .where((i) => i.asset.contains('search'))
          .toList();
      final navIcons = icons.where((i) => !i.asset.contains('search')).toList();

      expect(searchIcons, isNotEmpty);
      expect(navIcons, isNotEmpty);
      for (final i in searchIcons) {
        expect(i.size, UiTokens.tvTopSearchIconSize);
      }
      for (final i in navIcons) {
        expect(i.size, UiTokens.tvTopNavIconSize);
      }
    });
  });

  group('717 源码守卫（防回退）', () {
    test('搜索 TV 分支用 tvTopSearchIconSize（不再吃 IconTheme 默认）', () {
      final src = File('lib/widgets/media_search_button.dart').readAsStringSync();
      expect(src, contains('size: UiTokens.tvTopSearchIconSize'));
    });

    test('导航项用 tvTopNavIconSize，且无字面量尺寸', () {
      final src =
          File('lib/screens/shell/tv_top_nav_bar.dart').readAsStringSync();
      expect(src, contains('size: UiTokens.tvTopNavIconSize'));
      expect(src, isNot(contains('size: 20,')));
      expect(src, isNot(contains('size: 22,')));
    });
  });

  group('717 TV 模式由安装包决定（709 拍板，非运行时检测）', () {
    test('bootstrap 用 EDITION 强制写入，不用运行时检测', () {
      final src = File('lib/main.dart').readAsStringSync();
      // 709：tv 包启动强制 tvMode=true、phone 包强制 false（含旧存档迁移）。
      expect(src, contains('kTvEdition && !settingsNotifier.snapshot.tvMode'));
      expect(src, contains('kPhoneEdition && settingsNotifier.snapshot.tvMode'));
      // 717：曾误加运行时自动检测（applyTvAutoDetection 生产从未被调用），
      // 与 709「模式由包定」冲突且拖慢启动，已撤除。
      expect(src, isNot(contains('applyTvAutoDetection(')));
    });
  });
}

/// onSelect 无副作用桩（只关心渲染尺寸）。
void nullSafeOnSelect(int _) {}
