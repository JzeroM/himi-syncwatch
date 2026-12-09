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

/// 716：TV 顶栏图标统一尺寸守卫。
///
/// 背景：搜索图标此前不传 size → 走隐式 IconTheme 默认 24；导航项显式
/// 20——两套来源导致「搜索偏大、其余偏小」（真机 image_227）。统一到
/// [UiTokens.tvTopIconSize]（22 = 24 与 20 的中间值），一处定尺寸。
class _SeededEmbyConfig extends EmbyConfigNotifier {
  _SeededEmbyConfig(EmbyServerConfig config) {
    setConfig(config);
  }
}

Widget _wrap(Widget child) {
  return ProviderScope(
    overrides: [
      settingsProvider
          .overrideWith((ref) => FakeSettingsNotifier(const AppSettings(
                tvMode: true,
              ))),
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
  group('716 TV 顶栏图标尺寸', () {
    test('常量 = 22（24 太大 / 20 太小 的中间值）', () {
      expect(UiTokens.tvTopIconSize, 22);
    });

    testWidgets('TV 顶栏全部 TintableIcon 尺寸一致 == tvTopIconSize',
        (tester) async {
      await tester.pumpWidget(_wrap(const TvTopNavBar(
        currentIndex: 0,
        onSelect: nullSafeOnSelect,
      )));

      final icons = tester.widgetList<TintableIcon>(find.byType(TintableIcon));
      expect(icons.length, greaterThanOrEqualTo(3),
          reason: '应至少渲染搜索 + 3 个导航项');
      for (final icon in icons) {
        expect(icon.size, UiTokens.tvTopIconSize,
            reason: '所有顶栏图标必须同源常量（搜索曾隐式 24、导航项字面量 20）');
      }
    });
  });

  group('716 源码守卫（防回退成字面量/隐式默认）', () {
    String read(String p) => File(p).readAsStringSync();

    test('media_search_button TV 分支显式传 tvTopIconSize（不再吃 IconTheme 默认）',
        () {
      final src = read('lib/widgets/media_search_button.dart');
      expect(src, contains('size: UiTokens.tvTopIconSize'),
          reason: 'TV 分支必须显式传尺寸，否则回落 IconTheme 24 → 又不一致');
    });

    test('tv_top_nav_bar 无字面量 size: 20', () {
      final src = read('lib/screens/shell/tv_top_nav_bar.dart');
      expect(src, isNot(contains('size: 20,')),
          reason: '字面量 20 是旧的不一致来源，必须走 UiTokens.tvTopIconSize');
      expect(src, contains('size: UiTokens.tvTopIconSize'));
    });
  });
}

/// onSelect 无副作用桩（导航测试只关心渲染尺寸）。
void nullSafeOnSelect(int _) {}
