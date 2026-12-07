import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/server_title_dropdown.dart';
import 'package:himi_syncwatch/widgets/top_capsule_actions.dart';

import '../helpers/test_fakes.dart';

void main() {
  /// 704+ 真机回归：左右两胶囊「一高一矮」（右明显偏小）——两边此前都靠
  /// 内容撑高度（左标题字号 ~42 / 右图标钮 32），必然不齐。现锁定同一
  /// 显式高度 token，本测试守住「两胶囊渲染盒高度完全一致」。
  testWidgets('顶栏左右胶囊高度一致（= topCapsuleHeight）', (tester) async {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
        embyConfigProvider.overrideWith(
          (ref) => EmbyConfigNotifier()
            ..setConfig(EmbyServerConfig(
              id: 'a',
              serverUrl: 'https://a.example.com',
              serverName: 'A',
              serverId: 'srv-a',
              username: 'u',
              accessToken: 't',
              userId: 'uid',
            )),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            appBar: null,
            body: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ServerTitleDropdown(),
                  SizedBox(width: 12),
                  TopCapsuleActions(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final left = tester.getSize(find.byType(ServerTitleDropdown));
    final right = tester.getSize(find.byType(TopCapsuleActions));
    expect(left.height, UiTokens.topCapsuleHeight,
        reason: '左标题胶囊 44 高');
    expect(right.height, UiTokens.topCapsuleHeight,
        reason: '右房间+搜索胶囊 44 高');
    expect(left.height, right.height, reason: '两胶囊必须同高（不再一高一矮）');

    // 图标钮渲染盒 40×40（缩进 44 胶囊内垂直居中）。
    final buttons = tester.widgetList<IconButton>(find.byType(IconButton));
    for (final b in buttons) {
      final size = tester.getSize(find.byWidget(b));
      expect(size.width, UiTokens.topCapsuleButtonSize);
      expect(size.height, UiTokens.topCapsuleButtonSize);
    }
  });
}
