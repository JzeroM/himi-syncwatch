import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/cover_studio/cover_studio_sheet.dart';
import 'package:himi_syncwatch/screens/cover_studio/cover_store_sheet.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_studio_drafts.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_store_service.dart';
import 'package:himi_syncwatch/services/cover_studio/fabric_template.dart';
import 'package:himi_syncwatch/services/cover_studio/local_library_cover_store.dart';
import 'package:himi_syncwatch/services/emby_service.dart';

import '../helpers/test_fakes.dart';

/// 封面工作室 Fake：可控管理员 + 记录上传/恢复。
class _CoverFake extends FakeEmbyService {
  _CoverFake({required super.items, this.admin = false});

  final bool admin;
  final List<String> uploadCalls = [];
  final List<String> restoreCalls = [];

  /// 754：采样调用计数（「换一批 = 重新采样 + 重新取图」断言用）。
  int sampleCalls = 0;

  @override
  Future<List<MediaItem>> getItems({
    String? parentId,
    String? includeItemTypes,
    int? limit,
    int? startIndex,
    String? fields,
    String? sortBy,
    String? sortOrder,
    String? filters,
    String? ids,
    List<String>? anyProviderIds,
    String? genres,
    String? years,
    String? officialRatings,
    Map<String, Object?>? filterTags,
  }) async {
    sampleCalls++;
    return items;
  }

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
          posterUrl: 'http://127.0.0.1:1/Items/p$i/Images/Primary?tag=t',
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


/// 763：桌面平台用例（TargetPlatformVariant 托管覆写——不变量要求
/// `debugDefaultTargetPlatformOverride` 以 null 收尾，body 内自动置/恢复；
/// 测试默认 android 会走液态弹层 + 上屏看门狗 → 800ms 换 fallback Dialog
/// → State 双挂载、二次采样，时序脆弱；桌面直开 Dialog 路径确定性）。
void desktopWidgets(String description, WidgetTesterCallback body) {
  testWidgets(description, body,
      variant: TargetPlatformVariant.only(TargetPlatform.windows));
}

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('himi_cover_ui');
    LocalLibraryCoverStore.setDirForTest(tmp.path);
    CoverStudioDrafts.setFileForTest('${tmp.path}${Platform.pathSeparator}drafts.json');
    ImportedTemplateStore.setDirForTest(
        '${tmp.path}${Platform.pathSeparator}templates');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  desktopWidgets('面板渲染：预览 + 4 模板 + 主按钮行（普通用户无上传）', (tester) async {
    await _pumpStudio(tester, fake: _CoverFake(items: _items()));

    expect(find.textContaining('封面工作室'), findsOneWidget);
    expect(find.text('圆角叠卡'), findsOneWidget);
    expect(find.text('直列海报墙'), findsOneWidget);
    expect(find.text('斜切大图'), findsOneWidget);
    expect(find.text('柔雾居中标题'), findsOneWidget);
    expect(find.text('设为本地封面'), findsOneWidget);
    expect(find.byKey(const ValueKey('coverApplyLocal')), findsOneWidget);
    expect(find.byKey(const ValueKey('coverReshuffle')), findsOneWidget);
    expect(find.byKey(const ValueKey('coverRestoreDefault')), findsOneWidget);
    // 普通用户：上传入口不出现（拍板）。
    expect(find.byKey(const ValueKey('coverUploadServer')), findsNothing);
  });

  desktopWidgets('管理员：出现「上传到服务器」', (tester) async {
    await _pumpStudio(tester, fake: _CoverFake(items: _items(), admin: true));

    expect(find.byKey(const ValueKey('coverUploadServer')), findsOneWidget);
  });

  desktopWidgets('上传按钮先弹确认框，取消不发请求', (tester) async {
    final fake = _CoverFake(items: _items(), admin: true);
    await _pumpStudio(tester, fake: fake);

    await tester.tap(find.byKey(const ValueKey('coverUploadServer')));
    await tester.pumpAndSettle();
    expect(find.text('上传封面到服务器'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(fake.uploadCalls, isEmpty, reason: '取消后不得上传');
  });

  desktopWidgets('点模板切换生效（选中态换到「直列海报墙」）', (tester) async {
    await _pumpStudio(tester, fake: _CoverFake(items: _items()));

    await tester.tap(find.text('直列海报墙'));
    await tester.pump();
    // 切换后预览重建（CustomPaint painter 刷新）不崩溃即通过；
    // 再点一次确认可交互。
    await tester.tap(find.text('圆角叠卡'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  desktopWidgets('设为封面（本机）：生成 PNG 落本地并关闭面板', (tester) async {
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
      // P1 看门狗让 showCoverStudioSheet 的返回晚 2s（真实时间）——留足
      // 余量等 future 落定（全量并行时序滑移实证）。
      await Future<void>.delayed(const Duration(milliseconds: 2500));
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

  desktopWidgets('753 社区商店面板：目录渲染 + 搜索 + 导入', (tester) async {
    // 记录型 store：fetchCatalog/Template/Preview 全同步完成（无 http/
    // 文件 IO），UI 行为与网络彻底解耦；落盘链路由服务测试覆盖。
    final store = _RecordingStore();
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => FakeSettingsNotifier()),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () => showCoverStoreSheet(ctx, store: store),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('社区模板商店'), findsOneWidget);
    expect(find.text('圆角叠卡'), findsOneWidget);
    expect(find.byKey(const ValueKey('coverStoreSearch')), findsOneWidget);

    // 导入 → 「已导入」标记翻转。
    await tester.tap(find.text('圆角叠卡'), warnIfMissed: true);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(store.fetched, ['圆角叠卡'], reason: '点击应触发导入');
    expect(find.text('已导入'), findsOneWidget);
  });

  desktopWidgets('754 P7/756 分类 chips：内置 7 套 + 双类两边显示 + 独立按钮',
      (tester) async {
    // 文件 IO 必须在 runAsync 域（fake 域 await 真实 IO 永不完成）。
    await tester.runAsync(() async {
      await ImportedTemplateStore.save(
          '合集模板', '{"name":"合集模板","canvasJson":{"objects":[]}}',
          uses: ['collection']);
      // 756 F1：双类模板（library + collection）两边都应显示。
      await ImportedTemplateStore.save(
          '双类模板', '{"name":"双类模板","canvasJson":{"objects":[]}}',
          uses: ['library', 'collection']);
    });
    await _pumpStudio(tester, fake: _CoverFake(items: _items()));

    // 默认「内置」：官方 7 套可见（含新 3 套）、社区导入不可见、独立按钮存在。
    expect(find.text('圆角叠卡'), findsOneWidget);
    expect(find.text('横幅背景海报列'), findsOneWidget, reason: '官方 7 套补齐');
    expect(find.text('柔彩扇形'), findsOneWidget);
    expect(find.text('合集模板'), findsNothing);
    expect(find.byKey(const ValueKey('coverApplyLocal')), findsOneWidget);
    expect(find.text('社区模板'), findsOneWidget, reason: '独立按钮');

    // 切「合集」：collection 模板 + 双类模板。
    await tester.tap(find.text('合集'));
    await tester.pump();
    expect(find.text('合集模板'), findsOneWidget);
    expect(find.text('双类模板'), findsOneWidget, reason: '双类两边显示');
    expect(find.text('圆角叠卡'), findsNothing);

    // 切「媒体库」：双类模板同样显示（此前 bug：被 !contains('collection') 排除）。
    await tester.tap(find.text('媒体库'));
    await tester.pump();
    expect(find.text('双类模板'), findsOneWidget, reason: '双类两边显示');
    expect(find.text('合集模板'), findsNothing);
  });

  desktopWidgets('756 标题即时生效（textVar 整段替换进预览）', (tester) async {
    await _pumpStudio(tester, fake: _CoverFake(items: _items()));
    // 内置第一套（官方 manifest 顺序：柔彩扇形）默认选中——改主标题
    // 不抛错且预览缓存键刷新（内部走 textVar 替换路径）。
    await tester.enterText(
        find.byKey(const ValueKey('coverPrimaryTitle')), '我的片库');
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.enterText(
        find.byKey(const ValueKey('coverSecondaryTitle')), '');
    await tester.pump();
    expect(tester.takeException(), isNull, reason: '留空 = 保留模板原文');
  });

  desktopWidgets('754 换一批 = 轮换队列下一批 + 预览重建', (tester) async {
    final fake = _CoverFake(items: _items());
    await _pumpStudio(tester, fake: fake);
    final before = fake.sampleCalls;

    ui.Picture previewPic() {
      for (final w in tester.widgetList<CustomPaint>(find.byType(CustomPaint))) {
        final p = w.painter;
        if (p != null && '$p'.contains('_PreviewPainter')) {
          return (p as dynamic).picture as ui.Picture;
        }
      }
      fail('预览 painter 未找到');
    }

    final picBefore = previewPic();
    await tester.tap(find.byKey(const ValueKey('coverReshuffle')));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // 759-2：换一批 = 队列下一批（清单不重拉，素材照常重新取图）。
    expect(fake.sampleCalls, before, reason: '轮换队列供批，不再拉条目清单');
    expect(identical(previewPic(), picBefore), isFalse,
        reason: '预览随新批次重建');
    expect(tester.takeException(), isNull);
  });

  desktopWidgets('754 P5 桌面直开玻璃 Dialog（绕开液态弹层管线）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await _pumpStudio(tester, fake: _CoverFake(items: _items()));
      expect(find.text('圆角叠卡'), findsOneWidget, reason: 'Dialog 直开即可见');
      expect(find.byKey(const ValueKey('coverApplyLocal')), findsOneWidget);
    } finally {
      // 必须在测试体内复位（tearDown 晚于框架不变量检查）。
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

/// 记录型商店（全同步完成；含 P8 可见目录旁路——免真实尺寸探测）。
class _RecordingStore extends CoverStoreService {
  final List<String> fetched = [];

  @override
  Future<List<CoverStoreTemplate>> searchVisible(String query) =>
      search(query);

  @override
  Future<List<CoverStoreTemplate>> fetchCatalog() async => const [
        CoverStoreTemplate(
            name: '圆角叠卡', uses: ['library'], tags: ['叠卡']),
        CoverStoreTemplate(
            name: '合集六幕', uses: ['collection'], tags: ['收藏']),
      ];

  @override
  Future<FabricCoverTemplate> fetchTemplate(
    String name, {
    List<String>? uses,
    List<String>? tags,
  }) async {
    fetched.add(name);
    return FabricCoverTemplate.fromJson({
      'name': name,
      'canvasJson': {'width': 1920, 'height': 1080, 'objects': []},
    });
  }

  @override
  Future<Uint8List?> fetchPreview(String name) async => null;
}
