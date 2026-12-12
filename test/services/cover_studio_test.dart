import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_material_sampler.dart';
import 'package:himi_syncwatch/services/cover_studio/fabric_template.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_renderer.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_studio_drafts.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_template.dart';
import 'package:himi_syncwatch/services/cover_studio/library_cover_uploader.dart';
import 'package:himi_syncwatch/services/cover_studio/local_library_cover_store.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';

import '../helpers/test_fakes.dart';

/// 造一张纯色 [ui.Image]（测试素材图）。
Future<ui.Image> _makeImage(int r, int g, int b, {int size = 8}) async {
  final pixels = Uint8List(size * size * 4);
  for (var i = 0; i < size * size; i++) {
    pixels[i * 4] = r;
    pixels[i * 4 + 1] = g;
    pixels[i * 4 + 2] = b;
    pixels[i * 4 + 3] = 255;
  }
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    size,
    size,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

/// 记录调用的媒体服务 Fake（封面工作室接口）。
class _CoverFakeService extends FakeEmbyService {
  _CoverFakeService({super.items, this.admin = true});

  final bool admin;
  final List<({String libId, int byteLen})> uploadCalls = [];
  final List<String> restoreCalls = [];

  @override
  Future<bool> isAdminUser() async => admin;

  @override
  Future<void> uploadLibraryCover(
    String libraryId,
    List<int> bytes, {
    String contentType = 'image/png',
  }) async {
    uploadCalls.add((libId: libraryId, byteLen: bytes.length));
  }

  @override
  Future<void> restoreLibraryCover(String libraryId) async {
    restoreCalls.add(libraryId);
  }
}

/// 759-2 分页假件：按 startIndex/limit 切片返回 + 记录调用（扩池断言用）。
class _PagingFakeService extends FakeEmbyService {
  _PagingFakeService({required super.items});

  final List<int> startIndexes = [];
  int calls = 0;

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
    calls++;
    startIndexes.add(startIndex ?? 0);
    final start = startIndex ?? 0;
    return items.skip(start).take(limit ?? items.length).toList();
  }
}

EmbyServerConfig _server({String type = ServerTypes.emby}) => EmbyServerConfig(
      id: 'srv1',
      serverType: type,
      serverUrl: 'http://nas:8096',
      serverName: 'NAS',
      serverId: 's1',
      username: 'u',
      accessToken: 'tok',
      userId: 'uid',
    );

MediaItem _posterItem(String id) => MediaItem(
      id: id,
      name: '片$id',
      type: 'Movie',
      posterUrl: 'https://emby.test/Items/$id/Images/Primary',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('752 封面模板（内置 4 套）', () {
    test('4 套模板齐全且参数完整', () {
      expect(CoverTemplate.builtin, hasLength(4));
      for (final t in CoverTemplate.builtin) {
        expect(t.slots, isNotEmpty, reason: t.name);
        expect(t.palettes, isNotEmpty, reason: t.name);
      }
    });

    test('配色按 seed 取模稳定', () {
      final t = CoverTemplate.builtin.first;
      expect(t.paletteFor(0), t.paletteFor(t.palettes.length));
    });
  });

  group('752 渲染器（预览/导出同源）', () {
    test('每套模板渲染出合法 1920×1080 PNG', () async {
      final images = [await _makeImage(200, 40, 40), await _makeImage(40, 200, 80)];
      for (final t in CoverTemplate.builtin) {
        final bytes = await CoverRenderer.exportPng(
          template: t,
          images: images,
          primaryTitle: '动画电影',
          secondaryTitle: '385 部作品',
          backgroundSeed: 3,
        );
        expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47], reason: t.name);
        expect(bytes.length, greaterThan(1024), reason: t.name);
      }
    });

    test('素材不足时图位循环回绕不崩溃（多图位模板）', () async {
      final one = [await _makeImage(10, 10, 200)];
      final bytes = await CoverRenderer.exportPng(
        template: CoverTemplate.posterWall,
        images: one,
        primaryTitle: '库',
        secondaryTitle: '',
      );
      expect(bytes.length, greaterThan(1024));
    });

    test('预览 Picture 与导出同源（buildPicture 可独立构建）', () async {
      final images = [await _makeImage(200, 200, 200)];
      final pic = CoverRenderer.buildPicture(
        template: CoverTemplate.stackedCards,
        images: images,
        primaryTitle: 'T',
        secondaryTitle: 'S',
      );
      expect(pic, isNotNull);
      pic.dispose();
    });

    test('跟随主题：accent 覆盖背景配色（不抛错）', () async {
      final images = [await _makeImage(0, 120, 255)];
      final bytes = await CoverRenderer.exportPng(
        template: CoverTemplate.stackedCards,
        images: images,
        primaryTitle: 'T',
        secondaryTitle: 'S',
        accentColor: const ui.Color.fromARGB(255, 90, 40, 200),
      );
      expect(bytes.length, greaterThan(1024));
    });
  });

  group('759-2 素材采样（全库轮换）', () {
    test('无高分限制：低分/无评分条目同样进池（均匀随机）', () async {
      final items = [
        for (var i = 0; i < 12; i++)
          MediaItem(
            id: 'low$i',
            name: '片$i',
            type: 'Movie',
            posterUrl: 'https://emby.test/Items/low$i/Images/Primary',
            communityRating: 3.0,
          ),
        for (var i = 0; i < 28; i++)
          MediaItem(id: 'n$i', name: '无图$i', type: 'Movie'),
      ];
      final svc = _CoverFakeService(items: items);
      final sampler = CoverMaterialSampler(limit: 24);
      final a = await sampler.sample(svc, 'lib1', random: Random(1));
      expect(a.length, 24, reason: '不足一批回绕补满');
      expect(a.map((m) => m.item.id).toSet(), hasLength(12),
          reason: '12 条低分有图条目全部进池（无高分门槛）');
      expect(a.every((m) => m.posterUrl.isNotEmpty), isTrue,
          reason: '无图条目被过滤');
    });

    test('批间不重复直到轮完一圈（50 条池）', () async {
      final items = [for (var i = 0; i < 50; i++) _posterItem('p$i')];
      final svc = _CoverFakeService(items: items);
      final sampler = CoverMaterialSampler(limit: 24);
      final a = await sampler.sample(svc, 'lib1', random: Random(1));
      final b = await sampler.sample(svc, 'lib1', random: Random(1));
      final idsA = a.map((m) => m.item.id).toSet();
      final idsB = b.map((m) => m.item.id).toSet();
      expect(idsA.length, 24);
      expect(idsB.length, 24);
      expect(idsA.intersection(idsB), isEmpty, reason: '批间不重复（同圈内）');
    });

    test('一圈走完自动重洗继续（不枯竭）', () async {
      final items = [for (var i = 0; i < 30; i++) _posterItem('p$i')];
      final svc = _CoverFakeService(items: items);
      final sampler = CoverMaterialSampler(limit: 24);
      final seen = <String>{};
      for (var k = 0; k < 4; k++) {
        final b = await sampler.sample(svc, 'lib1', random: Random(7));
        expect(b.length, 24, reason: '每批满 24（不足回绕补齐）');
        seen.addAll(b.map((m) => m.item.id));
      }
      expect(seen.length, 30, reason: '四批覆盖全池（含重洗续批）');
    });

    test('首批只拉一页即出图；后台分页扩池进队列', () async {
      // 3 页 ×20 条；页 1 到手即出批，后台翻页 2/3。
      final items = [for (var i = 0; i < 45; i++) _posterItem('p$i')];
      final svc = _PagingFakeService(items: items);
      final sampler = CoverMaterialSampler(pageSize: 20, limit: 24);
      final a = await sampler.sample(svc, 'lib1', random: Random(3));
      expect(a.length, 24, reason: '首页 20 条 + 回绕 4 条先出图');
      await sampler.expansionDone;
      expect(svc.calls, greaterThan(1), reason: '后台翻页扩池');
      final b = await sampler.sample(svc, 'lib1', random: Random(3));
      final idsB = b.map((m) => m.item.id).toSet();
      expect(idsB.any((id) => int.parse(id.substring(1)) >= 20), isTrue,
          reason: '扩池后批次含后续页条目');
    });

    test('maxPool 上限不无界增长', () async {
      final items = [for (var i = 0; i < 60; i++) _posterItem('p$i')];
      final svc = _PagingFakeService(items: items);
      final sampler = CoverMaterialSampler(pageSize: 10, maxPool: 30, limit: 24);
      await sampler.sample(svc, 'lib1', random: Random(5));
      await sampler.expansionDone;
      // 30 条封顶：翻到第 4 页（startIndex=30）不再拉。
      expect(svc.startIndexes.where((i) => i < 30).length, lessThanOrEqualTo(3));
      expect(svc.startIndexes.every((i) => i < 60), isTrue);
    });

    test('761 seriesKeyOf：同系列聚 key + 边界保护', () {
      expect(CoverMaterialSampler.seriesKeyOf('教父2'), '教父');
      expect(CoverMaterialSampler.seriesKeyOf('教父3'), '教父');
      expect(CoverMaterialSampler.seriesKeyOf('Rocky II'), 'Rocky');
      expect(CoverMaterialSampler.seriesKeyOf('复仇者联盟4：终局之战'), '复仇者联盟');
      expect(CoverMaterialSampler.seriesKeyOf('银翼杀手 (2019)'), '银翼杀手');
      expect(CoverMaterialSampler.seriesKeyOf('战狼2'), '战狼');
      // 边界：纯数字名/前缀不足 2 字不剥。
      expect(CoverMaterialSampler.seriesKeyOf('1917'), '1917');
      expect(CoverMaterialSampler.seriesKeyOf('p29'), 'p29');
      // 罗马数字须带分隔符（防 Bill→Bi 误伤）。
      expect(CoverMaterialSampler.seriesKeyOf('Bill'), 'Bill');
    });

    test('761 同系列分散：同批最多 1 张同系列', () async {
      // 10 系列 × 3 部 = 30 条；批 24 张 → 同系列必被分散。
      final items = [
        for (var s = 0; s < 10; s++)
          for (var v = 1; v <= 3; v++) _posterItem('系列${s}第$v部'),
      ];
      final svc = _CoverFakeService(items: items);
      final sampler = CoverMaterialSampler(limit: 24);
      final a = await sampler.sample(svc, 'lib1', random: Random(5));
      final keys = [
        for (final m in a) CoverMaterialSampler.seriesKeyOf(m.item.name)
      ];
      // 去聚簇部分（前 10 张）必全不同系列；放宽部分不计。
      expect(keys.take(10).toSet(), hasLength(10), reason: '同系列不进同批前排');
      expect(keys.toSet().length, greaterThanOrEqualTo(10));
    });

    test('761 入队乱序：首批不按服务端顺序出团块', () async {
      // 服务端按片名排序返回（相邻序号扎堆的形态）；洗牌后首批 24 张
      // 不应出现连续 3 个相邻序号。
      final items = [
        for (var i = 0; i < 60; i++)
          _posterItem('p${i.toString().padLeft(2, '0')}'),
      ];
      final svc = _CoverFakeService(items: items);
      final sampler = CoverMaterialSampler(limit: 24);
      final a = await sampler.sample(svc, 'lib1', random: Random(11));
      final ids = [
        for (final m in a) int.parse(m.item.id.substring(1)),
      ];
      var runs = 0;
      for (var i = 2; i < ids.length; i++) {
        if (ids[i] == ids[i - 1] + 1 && ids[i - 1] == ids[i - 2] + 1) runs++;
      }
      expect(runs, 0, reason: '洗牌后不应出现顺序三连团块');
    });

    test('同种子同序列可复现（测试钉种子）', () async {
      Future<List<String>> run() async {
        final items = [for (var i = 0; i < 40; i++) _posterItem('p$i')];
        final svc = _CoverFakeService(items: items);
        final sampler = CoverMaterialSampler(limit: 24);
        final a = await sampler.sample(svc, 'lib1', random: Random(1));
        return a.map((m) => m.item.id).toList();
      }

      expect(await run(), await run());
    });
  });

  group('752 本地覆盖仓库（LocalLibraryCoverStore）', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('himi_cover_test');
      LocalLibraryCoverStore.setDirForTest(tmp.path);
    });

    tearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('保存/解析/删除 + applyTo 收敛单图', () async {
      final path = await LocalLibraryCoverStore.save(
          'srv1', 'lib1', Uint8List.fromList([1, 2, 3]));
      expect(File(path).existsSync(), isTrue);
      expect(LocalLibraryCoverStore.resolve('srv1', 'lib1'), path);

      final lib = LibraryFolder(
        id: 'lib1',
        name: '库',
        collectionType: 'movie',
        posterUrl: 'http://x/p.webp',
        posterUrls: ['http://x/a', 'http://x/b'],
      );
      final applied = LocalLibraryCoverStore.applyTo(lib, 'srv1');
      expect(applied.posterUrl, path);
      expect(applied.posterUrls, [path]);
      expect(LocalLibraryCoverStore.applyTo(lib, 'other'), same(lib),
          reason: '别的服务器不受影响');

      await LocalLibraryCoverStore.delete('srv1', 'lib1');
      expect(LocalLibraryCoverStore.resolve('srv1', 'lib1'), isNull);
    });
  });

  group('752 草稿记忆（每库独立）', () {
    late String file;

    setUp(() {
      file =
          '${Directory.systemTemp.createTempSync('himi_drafts').path}/drafts.json';
      CoverStudioDrafts.setFileForTest(file);
    });

    test('按 serverId|libId 互不影响回填', () async {
      final k1 = CoverStudioDrafts.keyFor('srv1', 'lib1');
      final k2 = CoverStudioDrafts.keyFor('srv1', 'lib2');
      await CoverStudioDrafts.save(
        k1,
        const CoverStudioDraft(
          templateId: 'poster-wall',
          primaryTitle: '动画',
          secondaryTitle: '385 部作品',
          backgroundSeed: 7,
          followTheme: true,
        ),
      );

      final d1 = await CoverStudioDrafts.load(k1);
      expect(d1?.templateId, 'poster-wall');
      expect(d1?.primaryTitle, '动画');
      expect(d1?.backgroundSeed, 7);
      expect(d1?.followTheme, isTrue);

      expect(await CoverStudioDrafts.load(k2), isNull, reason: '别的库无草稿');
    });

    test('759 旧草稿的微调字段自动忽略（P10 回退兼容）', () async {
      // 模拟 v1.6.78 落盘的草稿（含 6 个标题微调字段）。
      File(file).writeAsStringSync(jsonEncode({
        'srv1|lib1': {
          'templateId': 'builtin:圆角叠卡',
          'primaryTitle': '旧标题',
          'secondaryTitle': '',
          'backgroundSeed': 3,
          'followTheme': false,
          'primaryFontScale': 1.4,
          'secondaryFontScale': 0.8,
          'primaryOffsetX': 12,
          'primaryOffsetY': -30,
          'secondaryOffsetX': 0,
          'secondaryOffsetY': 0,
          'primaryColor': 4294901760,
        },
      }));
      final d = await CoverStudioDrafts.load('srv1|lib1');
      expect(d?.primaryTitle, '旧标题', reason: '正常字段保留');
      expect(d?.backgroundSeed, 3);
      // 重新落盘只剩新字段（旧字段自然淘汰）。
      await CoverStudioDrafts.save('srv1|lib1', d!);
      final raw = jsonDecode(File(file).readAsStringSync())['srv1|lib1'];
      expect(raw.containsKey('primaryFontScale'), isFalse);
    });
  });

  group('752 权限与上传门面', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('himi_cover_up');
      LocalLibraryCoverStore.setDirForTest(tmp.path);
    });

    tearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('761 管理员：uploadToServer 只发服务器 + 清本地覆盖（不落本地）', () async {
      final svc = _CoverFakeService();
      final up = LibraryCoverUploader(service: svc, server: _server());
      expect(await up.permission.isAdmin(), isTrue);

      // 先落一张旧本地图（模拟此前「设为本地封面」）。
      await up.saveLocal('lib1', Uint8List.fromList([1]));
      expect(LocalLibraryCoverStore.resolve('srv1', 'lib1'), isNotNull);

      await up.uploadToServer('lib1', Uint8List.fromList([9, 9, 9]));
      expect(svc.uploadCalls.single.libId, 'lib1');
      expect(LocalLibraryCoverStore.resolve('srv1', 'lib1'), isNull,
          reason: '761 拍板：上传只发服务器，清本地覆盖 → 展示即服务器封面');
    });

    test('761 恢复默认语义：只清本地、不重置服务器', () async {
      final svc = _CoverFakeService();
      final up = LibraryCoverUploader(service: svc, server: _server());
      await up.saveLocal('lib1', Uint8List.fromList([1]));
      await up.restoreLocal('lib1');
      expect(LocalLibraryCoverStore.resolve('srv1', 'lib1'), isNull);
      expect(svc.restoreCalls, isEmpty,
          reason: '恢复默认 = 加载服务器现有封面，不重置（UI 不再调 restoreServer）');
    });

    test('restoreServer 门面保留可显式调用（UI 不再使用）', () async {
      final svc = _CoverFakeService(admin: false);
      final up = LibraryCoverUploader(service: svc, server: _server());
      expect(await up.permission.isAdmin(), isFalse);

      await up.restoreServer('lib1');
      expect(svc.restoreCalls, ['lib1']);
    });

    test('saveLocal 只落本机不碰服务端', () async {
      final svc = _CoverFakeService();
      final up = LibraryCoverUploader(service: svc, server: _server());
      await up.saveLocal('lib1', Uint8List.fromList([1]));
      expect(svc.uploadCalls, isEmpty);
    });
  });

  group('754 P4 两级取图 + 按需张数', () {
    test('模板图位数（按需加载依据）', () {
      expect(CoverTemplate.stackedCards.imageSlotCount, 1);
      expect(CoverTemplate.posterWall.imageSlotCount, 6);
      expect(CoverTemplate.diagonalHero.imageSlotCount, 4);
      final fan = FabricCoverTemplate.fromJson({
        'name': 'x',
        'canvasJson': {
          'objects': [
            {
              'type': 'Image',
              'posterVar': 'post3',
              'left': 0,
              'top': 0,
              'width': 10,
              'height': 10,
            },
            {
              'type': 'Image',
              'posterVar': 'post1',
              'left': 0,
              'top': 0,
              'width': 10,
              'height': 10,
            },
          ],
        },
      });
      expect(fan.imageSlotCount, 3);
    });

    test('两级取图：快图 w=640 / 高清 w=1400 q90；渐进回调逐张', () async {
      final requested = <String>[];
      final client = MockClient((req) async {
        requested.add(req.url.toString());
        return Response.bytes(Uint8List.fromList([1, 2, 3]), 200);
      });
      final loader = CoverMaterialLoader(token: 't', client: client);
      final mats = [
        for (var i = 0; i < 3; i++)
          CoverMaterial(
            item: MediaItem(
                id: 'm$i',
                name: '片$i',
                type: 'Movie',
                posterUrl: 'http://x/Items/m$i/Images/Primary?tag=t$i'),
            posterUrl: 'http://x/Items/m$i/Images/Primary?tag=t$i',
          ),
      ];
      var progressCalls = 0;
      await loader.loadAllPreview(mats, onProgress: (_) => progressCalls++);
      expect(progressCalls, 3, reason: '逐张渐进回调');
      expect(
        requested.where((u) => u.contains('maxWidth=640')).length,
        3,
        reason: '预览走 640 档',
      );

      requested.clear();
      await loader.loadHighSet(mats);
      expect(
        requested.where((u) => u.contains('maxWidth=1400')).length,
        3,
        reason: '导出走 1400 档',
      );
      loader.dispose();
    });
  });

  group('752 EmbyImage 本地覆盖显示', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('himi_cover_img');
      LocalLibraryCoverStore.setDirForTest(tmp.path);
    });

    tearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    testWidgets('本地文件路径 → FileImage 渲染不走网络', (tester) async {
      // 真实异步（decode/toImage/文件 IO）必须在 runAsync 域内完成，
      // 否则 fake zone 永不推进（卡满 testWidgets 默认 10 分钟超时）。
      await tester.runAsync(() async {
        final images = [await _makeImage(220, 60, 60)];
        final png = await CoverRenderer.exportPng(
          template: CoverTemplate.stackedCards,
          images: images,
          primaryTitle: 'T',
          secondaryTitle: 'S',
        );
        final path = await LocalLibraryCoverStore.save('srv1', 'lib1', png);

        await tester.pumpWidget(ProviderScope(
          child: MaterialApp(
            home: SizedBox(
              width: 120,
              height: 90,
              child: EmbyImage(url: path),
            ),
          ),
        ));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await tester.pump();
      });
      await tester.pump();
      expect(tester.takeException(), isNull, reason: '本地路径不得当网络图');
    });
  });
}
