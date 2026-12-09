import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/media_search_button.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';

import '../helpers/test_fakes.dart';

/// 720：搜索图标 `size` 被「紧约束吞掉」的**渲染尺寸**回归守卫。
///
/// 【真因（真机 image_229 实测搜索墨迹 47px ≈ 44 盒）】TV 分支旧写法
/// `SizedBox(44, child: TintableIcon(size: 23))`——`SizedBox` 给子级的是
/// **紧约束**，Flutter 布局律 `BoxConstraints.enforce` 会把 TintableIcon
/// 内部的 `SizedBox(size)` 钳成 44（BoxFit.contain 的图随之撑满），`size`
/// 成死代码。716~719 四轮尺寸微调因此对搜索全部无效（真机每轮反馈
/// 「没改一样」），而导航项靠 `AnimatedContainer(alignment: center)` 的
/// Align 松约束幸免、一直在变——不对称由此而来。
///
/// 修复：`SizedBox(44)` 内加 `Center`（松约束）→ `size` 生效。
///
/// 本测试断言**实测渲染尺寸**（不是参数值）：紧约束回潮、size 再次被吞
/// 即红。此前 718 的墨迹测试只算「参数 × 占比」，抓不到这一类 bug。
class _SeededEmbyConfig extends EmbyConfigNotifier {
  _SeededEmbyConfig(EmbyServerConfig config) {
    setConfig(config);
  }
}

Widget _wrap(Widget child, {required bool tvMode}) => ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
            (ref) => FakeSettingsNotifier(AppSettings(tvMode: tvMode))),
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
      child: MaterialApp(home: Scaffold(body: Center(child: child))),
    );

void main() {
  group('720：紧约束不能吞掉 TintableIcon 的 size（渲染尺寸实测）', () {
    testWidgets('TV 模式：搜索图标渲染盒 = tvIconSizeFor（≠ 外层 44 点击盒）',
        (tester) async {
      await tester.pumpWidget(_wrap(const MediaSearchButton(), tvMode: true));
      await tester.pump();

      final expected = UiTokens.tvIconSizeFor(ComponentIcons.search);
      final rendered = tester.getSize(find.byType(TintableIcon));
      expect(rendered.width, expected,
          reason: 'TintableIcon 渲染宽 ${rendered.width} ≠ tvIconSizeFor '
              '$expected——SizedBox(44) 紧约束把 size 吞了（720 真因回潮）');
      expect(rendered.height, expected);
      // 旧 bug 的症状尺寸：44 是外层点击盒，不该成为图标渲染盒。
      expect(rendered.width, isNot(44.0),
          reason: '图标又撑满 44 盒了——Center 松约束节点被删/替换？');
    });

    testWidgets('TV 模式：点击盒仍为 44×44（D-pad 焦点对齐不回归）',
        (tester) async {
      await tester.pumpWidget(_wrap(const MediaSearchButton(), tvMode: true));
      await tester.pump();

      expect(tester.getSize(find.byType(MediaSearchButton)), const Size(44, 44),
          reason: '点击/焦点盒必须保持 44×44（与导航项一致），只缩图标不缩盒');
    });

    testWidgets('手机模式：搜索图标渲染盒 = topCapsuleIconSize（手机本轮不改）',
        (tester) async {
      await tester.pumpWidget(_wrap(const MediaSearchButton(), tvMode: false));
      await tester.pump();

      final rendered = tester.getSize(find.byType(TintableIcon));
      expect(rendered.width, UiTokens.topCapsuleIconSize);
      expect(rendered.height, UiTokens.topCapsuleIconSize);
    });
  });
}
