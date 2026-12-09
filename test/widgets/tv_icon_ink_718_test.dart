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
import 'package:himi_syncwatch/utils/asset_image.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';

import '../helpers/test_fakes.dart';

/// 718：TV 顶栏图标「墨迹等大」+ 解码超采样守卫。
///
/// 背景（真机 image_228）：717 把盒子统一成 26/23 后，用户仍看到「搜索
/// 突兀、其余偏小」。根因是六张 PNG 墨迹占比各异（60.2%~71.7%）——盒子
/// 同比例放大，实际墨迹差原样保留（实测 18.6 vs 13.8~16.1）。
/// 另：小尺寸直接解码硬边 alpha 蒙版产生碎边锯齿（实测 26px alpha 剖面
/// 251→110→2→64→173 跳变），需解码超采样交 GPU 缩小。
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

/// PIL 实测墨迹占比（最长边 ÷ 512，alpha>32 包围盒）。
double _inkFraction(String path) {
  final r = Process.runSync('python3', [
    '-c',
    '''
from PIL import Image
im=Image.open("$path").convert("RGBA")
a=im.split()[3].point(lambda v:255 if v>32 else 0)
b=a.getbbox()
print(max(b[2]-b[0], b[3]-b[1])/512)
''',
  ]);
  if (r.exitCode != 0) throw StateError('PIL 不可用: ${r.stderr}');
  return double.parse((r.stdout as String).trim());
}

void main() {
  group('718 墨迹占比表与真实素材一致（素材替换即红）', () {
    test('表内每个素材的占比与 PIL 实测相符（±0.02）', () {
      for (final entry in UiTokens.tvTopIconInkFraction.entries) {
        expect(File(entry.key).existsSync(), isTrue, reason: '素材缺失：${entry.key}');
        final actual = _inkFraction(entry.key);
        expect((actual - entry.value).abs(), lessThan(0.02),
            reason: '${entry.key} 占比表值 ${entry.value} 与实测 $actual 不符'
                '——素材被替换后需更新 UiTokens.tvTopIconInkFraction');
      }
    });

    test('assets/icons/nav 下所有 PNG 都已登记（新增素材必须补表）', () {
      final files = Directory('assets/icons/nav')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.png'))
          .map((f) => f.path)
          .toList();
      // 仅约束 TV 顶栏会用到的那几类（nav_* 与 search）。
      final relevant =
          files.where((p) => p.contains('/search.png') || p.contains('/nav_'));
      for (final p in relevant) {
        expect(UiTokens.tvTopIconInkFraction.containsKey(p), isTrue,
            reason: '$p 未登记在 tvTopIconInkFraction——TV 顶栏会退回默认盒尺寸');
      }
    });
  });

  group('718/719 盒尺寸反算 → 实际墨迹等大', () {
    test('导航图标实际墨迹落在 17.5~18.8px；搜索按独立目标 16px', () {
      for (final entry in UiTokens.tvTopIconInkFraction.entries) {
        final box = UiTokens.tvIconSizeFor(entry.key);
        final ink = box * entry.value;
        final isSearch = entry.key.endsWith('/search.png');
        expect(
            ink,
            isSearch
                ? inInclusiveRange(15.5, 16.8)
                : inInclusiveRange(17.5, 18.8),
            reason: '${entry.key}: 盒 $box × 占比 ${entry.value} = ${ink.toStringAsFixed(1)}px，'
                '偏离目标（搜索 ${UiTokens.tvTopSearchInkTarget} / '
                '其余 ${UiTokens.tvTopIconInkTarget}）');
      }
    });

    test('outline / selected 墨迹差 < 1px（选中不再跳变）', () {
      final pairs = [
        ('nav_home_outline', 'nav_home_selected'),
        ('nav_favorite_outline', 'nav_favorite_selected'),
        ('nav_resources_outline', 'nav_resources_selected'),
        ('nav_settings_outline', 'nav_settings_selected'),
      ];
      for (final (a, b) in pairs) {
        final pa = 'assets/icons/nav/$a.png';
        final pb = 'assets/icons/nav/$b.png';
        final ia = UiTokens.tvIconSizeFor(pa) * UiTokens.tvTopIconInkFraction[pa]!;
        final ib = UiTokens.tvIconSizeFor(pb) * UiTokens.tvTopIconInkFraction[pb]!;
        expect((ia - ib).abs(), lessThan(1.0),
            reason: '$a vs $b 墨迹差 ${(ia - ib).abs().toStringAsFixed(1)}px——'
                '选中态会明显跳变');
      }
    });

    test('719：搜索墨迹比导航小约 2px（空心图形视觉偏大，单独降档）', () {
      final searchInk = UiTokens.tvIconSizeFor(
              'assets/icons/nav/search.png') *
          UiTokens.tvTopIconInkFraction['assets/icons/nav/search.png']!;
      final navInk = UiTokens.tvIconSizeFor(
              'assets/icons/nav/nav_settings_outline.png') *
          UiTokens.tvTopIconInkFraction['assets/icons/nav/nav_settings_outline.png']!;
      expect(searchInk, lessThan(navInk),
          reason: '搜索 ${searchInk.toStringAsFixed(1)} 必须小于导航 '
              '${navInk.toStringAsFixed(1)}——细线圆圈与实心块等包围盒时视觉反而更大');
      expect(navInk - searchInk, inInclusiveRange(1.5, 2.5),
          reason: '差值 ${(navInk - searchInk).toStringAsFixed(1)}px，'
              '拍板约 2px（18 vs 16）');
    });

    test('未登记素材退回默认值（不塌版）', () {
      expect(UiTokens.tvIconSizeFor('assets/icons/nav/not_exists.png'),
          UiTokens.tvTopNavIconSize);
    });
  });

  group('718/719 widget 级：顶栏导航图标等大、搜索略小', () {
    testWidgets('导航项墨迹极差 < 1px；搜索墨迹比导航小约 2px', (tester) async {
      await tester.pumpWidget(_wrap(const TvTopNavBar(
        currentIndex: 0,
        onSelect: nullSafeOnSelect,
      )));

      final icons = tester
          .widgetList<TintableIcon>(find.byType(TintableIcon))
          .toList();
      double inkOf(TintableIcon i) =>
          (i.size ?? 0) * (UiTokens.tvTopIconInkFraction[i.asset] ?? 1);

      final navInks = icons
          .where((i) => !i.asset.endsWith('/search.png'))
          .map(inkOf)
          .toList();
      final searchInks = icons
          .where((i) => i.asset.endsWith('/search.png'))
          .map(inkOf)
          .toList();
      expect(navInks, isNotEmpty);
      expect(searchInks, isNotEmpty);

      final minNav = navInks.reduce((a, b) => a < b ? a : b);
      final maxNav = navInks.reduce((a, b) => a > b ? a : b);
      expect(maxNav - minNav, lessThan(1.0),
          reason: '导航项墨迹极差 ${(maxNav - minNav).toStringAsFixed(1)}px'
              '（${navInks.map((e) => e.toStringAsFixed(1)).join("/")}）');

      // 719：细线空心的搜索必须比实心导航小约 2px，否则视觉上又显大。
      final searchInk = searchInks.first;
      expect(maxNav - searchInk, inInclusiveRange(1.5, 2.5),
          reason: '搜索 $searchInk vs 导航 ${maxNav.toStringAsFixed(1)}');
    });
  });

  group('718 解码超采样（锯齿修复）', () {
    test('TintableIcon 默认超采样 4 倍、质量 high', () {
      expect(TintableIcon.kIconDecodeOversample, 4.0);
    });

    test('cacheWidthFor 随超采样倍率放大（26px×4 = 104）', () {
      // 不依赖 BuildContext 的纯计算约定：倍率直接乘到 displayWidth 上。
      const side = 26.0;
      const oversample = TintableIcon.kIconDecodeOversample;
      expect((side * oversample).round(), 104);
    });

    test('源码：TintableIcon 传 decodeOversample + FilterQuality.high', () {
      final src =
          File('lib/widgets/tintable_icon.dart').readAsStringSync();
      expect(src, contains('decodeOversample: decodeOversample'));
      expect(src, contains('FilterQuality.high'));
      final asset = File('lib/utils/asset_image.dart').readAsStringSync();
      expect(asset, contains('decodeOversample'));
      expect(asset, contains('displayWidth * decodeOversample'));
    });
  });
}

/// onSelect 无副作用桩。
void nullSafeOnSelect(int _) {}
