import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/media_search_button.dart';

import '../helpers/test_fakes.dart';

void main() {
  testWidgets('704 shrinkWrap：触控垫归零，渲染盒 ≤32（防 48 垫撑大胶囊）',
      (tester) async {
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
        child: const MaterialApp(home: Scaffold(body: MediaSearchButton())),
      ),
    );
    await tester.pumpAndSettle();

    final size = tester.getSize(find.byType(IconButton));
    expect(size.width, lessThanOrEqualTo(34),
        reason: 'shrinkWrap 后按钮盒即 32×32（48 触控垫不再撑大）');
    expect(size.height, lessThanOrEqualTo(34));
  });
}
