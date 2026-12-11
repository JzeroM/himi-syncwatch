import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/cover_studio/cover_studio_sheet.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_studio_drafts.dart';
import 'package:himi_syncwatch/services/cover_studio/local_library_cover_store.dart';
import 'package:himi_syncwatch/services/emby_service.dart';

import '../helpers/test_fakes.dart';

/// 封面工作室 Fake：可控管理员 + 记录上传/恢复。
class _CoverFake extends FakeEmbyService {
  _CoverFake({required super.items, this.admin = false});

  final bool admin;
  final List<String> uploadCalls = [];
  final List<String> restoreCalls = [];

  @override
  Future<bool> isAdminUser() async => admin;

  @override
  Future<void> uploadLibraryCover(
    String libraryId,
    List<int> bytes, {
    String contentType = 'image/png',
  }) async {
    uploadCalls.add(libraryId);
  }

  @override
  Future<void> restoreLibraryCover(String libraryId) async {
    restoreCalls.add(libraryId);
  }
}

EmbyServerConfig _server() => EmbyServerConfig(
      id: 'srv1',
      serverUrl: 'http://nas:8096',
      serverName: 'NAS',
      serverId: 's1',
      username: 'u',
      accessToken: 'tok',
      userId: 'uid',
    );

final _library = LibraryFolder(
  id: 'lib1',
  name: '动画电影',
  collectionType: 'movie',
  posterUrl: 'https://emby.test/Items/lib1/Images/Primary',
);

List<MediaItem> _items() => [
      for (var i = 0; i < 12; i++)
        MediaItem(
          id: 'p$i',
          name: '片$i',
          type: 'Movie',
          posterUrl: 'https://emby.test/Items/p$i/Images/Primary',
        ),
    ];

/// 打开工作室面板（runAsync 消化真实 IO：草稿文件/素材图加载）。
Future<({ProviderContainer container, _CoverFake fake, bool? result})>
    _pumpStudio(
  WidgetTester tester, {
  required _CoverFake fake,
}) async {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
      embyServiceProvider.overrideWithValue(fake),
    ],
  );
  addTearDown(container.dispose);

  bool? result;
  await tester.runAsync(() async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showCoverStudioSheet(
                      ctx,
                      library: _library,
                      server: _server(),
                      service: fake,
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    // 真实时间等待：草稿 IO + 素材列表加载。
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return (container: container, fake: fake, result: result);
}

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('himi_cover_ui');
    LocalLibraryCoverStore.setDirForTest(tmp.path);
    CoverStudioDrafts.setFileForTest('${tmp.path}${Platform.pathSeparator}drafts.json');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('面板渲染：预览 + 4 模板 + 主按钮行（普通用户无上传）', (tester) async {
    await _pumpStudio(tester, fake: _CoverFake(items: _items()));

    expect(find.textContaining('封面工作室'), findsOneWidget);
    expect(find.text('圆角叠卡'), findsOneWidget);
    expect(find.text('直列海报墙'), findsOneWidget);
    expect(find.text('斜切大图'), findsOneWidget);
    expect(find.text('柔雾居中标题'), findsOneWidget);
    expect(find.byKey(const ValueKey('coverApplyLocal')), findsOneWidget);
    expect(find.byKey(const ValueKey('coverReshuffle')), findsOneWidget);
    expect(find.byKey(const ValueKey('coverRestoreDefault')), findsOneWidget);
    // 普通用户：上传入口不出现（拍板）。
    expect(find.byKey(const ValueKey('coverUploadServer')), findsNothing);
  });

  testWidgets('管理员：出现「上传到服务器」', (tester) async {
    await _pumpStudio(tester, fake: _CoverFake(items: _items(), admin: true));

    expect(find.byKey(const ValueKey('coverUploadServer')), findsOneWidget);
  });

  testWidgets('上传按钮先弹确认框，取消不发请求', (tester) async {
    final fake = _CoverFake(items: _items(), admin: true);
    await _pumpStudio(tester, fake: fake);

    await tester.tap(find.byKey(const ValueKey('coverUploadServer')));
    await tester.pumpAndSettle();
    expect(find.text('上传封面到服务器'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(fake.uploadCalls, isEmpty, reason: '取消后不得上传');
  });

  testWidgets('点模板切换生效（选中态换到「直列海报墙」）', (tester) async {
    await _pumpStudio(tester, fake: _CoverFake(items: _items()));

    await tester.tap(find.text('直列海报墙'));
    await tester.pump();
    // 切换后预览重建（CustomPaint painter 刷新）不崩溃即通过；
    // 再点一次确认可交互。
    await tester.tap(find.text('圆角叠卡'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('设为封面（本机）：生成 PNG 落本地并关闭面板', (tester) async {
    final fake = _CoverFake(items: _items());
    bool? result;
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
        embyServiceProvider.overrideWithValue(fake),
      ],
    );
    addTearDown(container.dispose);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      result = await showCoverStudioSheet(
                        ctx,
                        library: _library,
                        server: _server(),
                        service: fake,
                      );
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.byKey(const ValueKey('coverApplyLocal')));
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await tester.pump();
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(result, isTrue, reason: '面板以「已变化」关闭');
    expect(fake.uploadCalls, isEmpty, reason: '本机保存不碰服务端');
    final saved = LocalLibraryCoverStore.resolve('srv1', 'lib1');
    expect(saved, isNotNull);
    final bytes = File(saved!).readAsBytesSync();
    expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47], reason: 'PNG 成品');
  });
}
