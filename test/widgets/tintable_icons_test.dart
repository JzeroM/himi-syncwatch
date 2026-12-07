import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/room_menu_button.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';

import '../helpers/test_fakes.dart';

/// 705：自绘 PNG 图标换装守卫——资产/声明/染色/落点/反向不动点。
void main() {
  // 18 张 tintable PNG（转屏 2 张本轮备用不接线，但资产须在）。
  const assets = [
    'back',
    'nav_agora_outline',
    'nav_agora_selected',
    'nav_favorite_outline',
    'nav_favorite_selected',
    'nav_home_outline',
    'nav_home_selected',
    'nav_resources_outline',
    'nav_resources_selected',
    'nav_settings_outline',
    'nav_settings_selected',
    'room_code',
    'room_create',
    'room_join',
    'room_scan',
    'rotate_screen',
    'rotate_screen_landscape',
    'search',
  ];

  test('18 张 tintable 资产齐全 + pubspec 显式声明子目录', () {
    for (final name in assets) {
      final f = File('assets/icons/nav/$name.png');
      expect(f.existsSync(), isTrue, reason: '缺资产 $name.png');
    }
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('- assets/icons/nav/'),
        reason: 'assets/icons/ 目录项不含子目录，须显式声明 assets/icons/nav/');
  });

  testWidgets('染色：ColorFilter srcIn = 指定色；null 跟随 IconTheme', (tester) async {
    Widget host(Color? color) => MaterialApp(
          home: IconTheme(
            data: const IconThemeData(color: Colors.green),
            child: TintableIcon(
              NavIcons.outlines[0],
              size: 24,
              fallback: Icons.home_outlined,
              color: color,
            ),
          ),
        );

    await tester.pumpWidget(host(Colors.red));
    var filter = tester
        .widget<ColorFiltered>(find.byType(ColorFiltered))
        .colorFilter as ColorFilter;
    expect(filter, const ColorFilter.mode(Colors.red, BlendMode.srcIn),
        reason: '显式色直接染');

    await tester.pumpWidget(host(null));
    filter = tester
        .widget<ColorFiltered>(find.byType(ColorFiltered))
        .colorFilter as ColorFilter;
    expect(filter, const ColorFilter.mode(Colors.green, BlendMode.srcIn),
        reason: 'color=null 跟随 IconTheme');
  });

  test('选中态颜色 = 主题色（themeColor ?? 薄荷回退）', () {
    expect(UiTokens.navAccent(null), UiTokens.navFallbackAccent,
        reason: '未设主题色回薄荷 kNavBlobColor 同族');
    expect(UiTokens.navAccent(0xFF123456), const Color(0xFF123456),
        reason: '设了主题色跟主题');
  });

  testWidgets('房间面板两图标 = room_create / room_join 自绘 PNG', (tester) async {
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
        child: const MaterialApp(home: Scaffold(body: RoomMenuButton())),
      ),
    );
    await tester.pumpAndSettle();

    // 打开房间面板
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();

    final pngs =
        tester.widgetList<TintableIcon>(find.byType(TintableIcon)).toList();
    final assetsUsed = pngs.map((w) => w.asset).toList();
    expect(assetsUsed, contains(ComponentIcons.roomCreate),
        reason: '创建房间 = room_create PNG');
    expect(assetsUsed, contains(ComponentIcons.roomJoin),
        reason: '加入房间 = room_join PNG');
  });

  testWidgets('反向守卫：顶栏胶囊房间钮保持 Material（不随换装改）', (tester) async {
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
        child: const MaterialApp(home: Scaffold(body: RoomMenuButton())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.meeting_room_outlined), findsOneWidget,
        reason: '用户拍板：顶栏胶囊房间钮不动（保持 Material）');
  });
}
