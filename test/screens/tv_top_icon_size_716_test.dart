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

/// 716/717/718：TV 顶栏图标尺寸历史与当前事实。
///
/// - 716：搜索曾走隐式 IconTheme 默认 24、导航显式 20 → 「搜索偏大、其余偏小」
/// - 717：照手机端比例（搜索 20 / 导航 18，搜索略大）整体放大到 26 / 23
/// - 718（现行）：放大盒子治不好！六张 PNG 墨迹占比各异（60.2%~71.7%），
///   改为**按墨迹反算盒尺寸**（目标墨迹 18px），并解码超采样修锯齿。
class _SeededEmbyConfig extends EmbyConfigNotifier {
  _SeededEmbyConfig(EmbyServerConfig config) {
    setConfig(config);
  }
}

Widget _wrap(Widget child) => ProviderScope(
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

void main() {
  group('718 现行：墨迹反算（搜索不再突兀、导航补齐）', () {
    test('目标墨迹 18px；搜索盒 < 部分导航盒（搜索占比最大）', () {
      expect(UiTokens.tvTopIconInkTarget, 18.0);
      final searchBox = UiTokens.tvIconSizeFor('assets/icons/nav/search.png');
      final settingsBox =
          UiTokens.tvIconSizeFor('assets/icons/nav/nav_settings_outline.png');
      expect(searchBox, lessThan(settingsBox),
          reason: '搜索占比 71.7% 最大 → 盒应最小，才能与其他图标墨迹等大');
    });

    testWidgets('TV 顶栏：搜索盒 < 导航盒（不再是搜索最大）', (tester) async {
      await tester.pumpWidget(_wrap(const TvTopNavBar(
        currentIndex: 0,
        onSelect: nullSafeOnSelect,
      )));

      final icons =
          tester.widgetList<TintableIcon>(find.byType(TintableIcon)).toList();
      final search = icons.firstWhere((i) => i.asset.contains('search'));
      final nav = icons.where((i) => !i.asset.contains('search')).toList();
      expect(nav, isNotEmpty);
      final maxNavBox =
          nav.map((i) => i.size!).reduce((a, b) => a > b ? a : b);
      expect(search.size, lessThan(maxNavBox),
          reason: '搜索盒必须小于最大导航盒（墨迹占比补偿），否则又回到「搜索突兀」');
    });
  });

  group('716/717 历史守卫（防回退成隐式默认/字面量）', () {
    test('搜索与导航尺寸都由 UiTokens.tvIconSizeFor 反算，无字面量', () {
      final search =
          File('lib/widgets/media_search_button.dart').readAsStringSync();
      expect(search, contains('UiTokens.tvIconSizeFor(ComponentIcons.search)'));
      final nav =
          File('lib/screens/shell/tv_top_nav_bar.dart').readAsStringSync();
      expect(nav, contains('UiTokens.tvIconSizeFor(asset)'));
      expect(nav, isNot(contains('size: 20,')));
      expect(nav, isNot(contains('size: 22,')));
      expect(nav, isNot(contains('size: 23,')));
    });
  });

  group('709 TV 模式由安装包决定', () {
    test('bootstrap 用 EDITION 强制写入，不用运行时检测', () {
      final src = File('lib/main.dart').readAsStringSync();
      expect(src, contains('kTvEdition && !settingsNotifier.snapshot.tvMode'));
      expect(
          src, contains('kPhoneEdition && settingsNotifier.snapshot.tvMode'));
      expect(src, isNot(contains('applyTvAutoDetection(')));
    });
  });
}

/// onSelect 无副作用桩。
void nullSafeOnSelect(int _) {}
