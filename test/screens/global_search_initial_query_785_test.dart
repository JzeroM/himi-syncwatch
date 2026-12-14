import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/search/global_search_screen.dart';
import 'package:himi_syncwatch/services/global_search_service.dart';

import '../helpers/test_fakes.dart';

/// 785：顶栏搜索回车 / 底栏「查看全部」带入 initialQuery 后必须**直接列出
/// 结果**（截图现象：词在框里但空白）——initialQuery 不再限收藏模式。
class _FakeSearchService extends GlobalSearchService {
  _FakeSearchService()
      : super(serviceFactory: (_) => throw UnimplementedError('测试不需要真实服务'));

  @override
  Stream<List<GlobalSearchResult>> searchStream(
    String query,
    List<EmbyServerConfig> servers,
  ) async* {
    yield [
      GlobalSearchResult(
        server: servers.first,
        item: MediaItem(id: 'r1', name: '八仙测试影片', type: 'Movie'),
      ),
    ];
  }
}

void main() {
  testWidgets('initialQuery 非空（普通模式）自动带入并列出结果', (tester) async {
    final server = EmbyServerConfig(
      id: 's1',
      serverUrl: 'https://x',
      serverName: 'srv',
      serverId: 's1',
      username: 'u',
      accessToken: 'tok',
      userId: 'uid',
    );
    final list = EmbyServerListNotifier()..setList([server]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
            (ref) => FakeSettingsNotifier(const AppSettings())),
        embyServerListProvider.overrideWith((ref) => list),
        globalSearchProvider.overrideWith((ref) => _FakeSearchService()),
      ],
      child: const MaterialApp(
        home: Scaffold(body: GlobalSearchScreen(initialQuery: '八仙')),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    expect(find.text('八仙测试影片'), findsWidgets,
        reason: '带入关键词后结果必须直接列出（不能空白）');
  });

  test('源码守卫：initialQuery 不再限收藏模式且首帧启动搜索', () {
    final src =
        File('lib/screens/search/global_search_screen.dart').readAsStringSync();
    expect(src, contains('if (widget.initialQuery.trim().isNotEmpty)'));
    expect(src, isNot(contains('widget.favoritesMode && widget.initialQuery')));
    expect(src, contains('addPostFrameCallback'));
    expect(src, contains('_startSearch(_debouncedQuery)'));
  });
}
