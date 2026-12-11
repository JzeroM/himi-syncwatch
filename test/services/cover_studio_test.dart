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

  group('752 素材采样器', () {
    test('随机换批：有图优先、上限 24、按种子稳定', () async {
      final items = [
        for (var i = 0; i < 40; i++)
          i < 30
              ? _posterItem('p$i')
              : MediaItem(id: 'n$i', name: '无图$i', type: 'Movie'),
      ];
      final svc = _CoverFakeService(items: items);
      const sampler = CoverMaterialSampler(limit: 24);

      final a = await sampler.sample(svc, 'lib1', random: Random(1));
      final b = await sampler.sample(svc, 'lib1', random: Random(2));
      final a2 = await sampler.sample(svc, 'lib1', random: Random(1));

      expect(a.length, 24, reason: '上限 24');
      expect(a.every((m) => m.posterUrl.isNotEmpty), isTrue,
          reason: '无图条目被过滤');
      expect(a2.map((m) => m.item.id).toList(), a.map((m) => m.item.id).toList(),
          reason: '同种子可复现');
      expect(b.map((m) => m.item.id).toList(),
          isNot(equals(a.map((m) => m.item.id).toList())),
          reason: '换批换顺序');
    });

    test('753 高分池内随机：评分 ≥7 优先，不足按评分降序补足', () async {
      MediaItem rated(String id, double? r) => MediaItem(
            id: id,
            name: '片$id',
            type: 'Movie',
            posterUrl: 'https://emby.test/Items/$id/Images/Primary',
            communityRating: r,
          );
      final items = [
        for (var i = 0; i < 10; i++) rated('high$i', 8.0 + i % 2),
        for (var i = 0; i < 20; i++) rated('low$i', 5.0),
        for (var i = 0; i < 10; i++) rated('none$i', null),
      ];
      final svc = _CoverFakeService(items: items);
      const sampler = CoverMaterialSampler(limit: 24);

      final a = await sampler.sample(svc, 'lib1', random: Random(1));
      expect(a.length, 24);
      final ids = a.map((m) => m.item.id).toList();
      // 高分（10 张）必全入选。
      expect(
        ids.where((id) => id.startsWith('high')).length,
        10,
        reason: '评分 ≥7 全部进池',
      );
      // 补足的 14 张按评分降序来自 low（5.0）优先于 none（无评分）。
      expect(
        ids.where((id) => id.startsWith('none')).length,
        0,
        reason: '高分/有评分补足后不应轮到无评分',
      );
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

    test('管理员：uploadToServer 走服务端 + 落本地', () async {
      final svc = _CoverFakeService();
      final up = LibraryCoverUploader(service: svc, server: _server());
      expect(await up.permission.isAdmin(), isTrue);

      await up.uploadToServer('lib1', Uint8List.fromList([9, 9, 9]));
      expect(svc.uploadCalls.single.libId, 'lib1');
      expect(LocalLibraryCoverStore.resolve('srv1', 'lib1'), isNotNull,
          reason: '上传成功同时落本地');
    });

    test('非管理员：isAdmin=false，restoreServer 可显式调用但 UI 不出现', () async {
      final svc = _CoverFakeService(admin: false);
      final up = LibraryCoverUploader(service: svc, server: _server());
      expect(await up.permission.isAdmin(), isFalse);

      await up.restoreLocal('lib1');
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
