import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_store_service.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('himi_store_test');
    ImportedTemplateStore.setDirForTest(tmp.path);
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  MockClient _mockClient() => MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('classifications.json')) {
          return Response.bytes(
            utf8.encode(jsonEncode({
              'version': 1,
              'templates': {
                '圆角叠卡': {
                  'recommendedUses': ['library'],
                  'tags': ['叠卡', '海报墙'],
                },
                '合集六幕系列': {
                  'recommendedUses': ['collection'],
                  'tags': ['收藏'],
                },
              },
            })),
            200,
          );
        }
        if (path.contains('template.json')) {
          return Response.bytes(
            utf8.encode(jsonEncode({
              'name': '圆角叠卡',
              'author': {'name': 'HappyQuQu'},
              'canvasJson': {
                'width': 1920,
                'height': 1080,
                'background': '#111122',
                'objects': [
                  {
                    'type': 'Textbox',
                    'left': 0,
                    'top': 0,
                    'width': 500,
                    'height': 80,
                    'text': '{{primary_title}}',
                    'fontSize': 48,
                  },
                ],
              },
            })),
            200,
          );
        }
        if (path.contains('preview.jpg')) {
          return Response.bytes([1, 2, 3], 200);
        }
        return Response('not found', 404);
      });

  group('753 CoverStoreService（社区商店）', () {
    test('目录获取 + 客户端搜索过滤', () async {
      final svc = CoverStoreService(client: _mockClient());
      final all = await svc.fetchCatalog();
      expect(all, hasLength(2));

      final byName = await svc.search('叠卡');
      expect(byName.single.name, '圆角叠卡');

      final byTag = await svc.search('收藏');
      expect(byTag.single.name, '合集六幕系列');

      final byUse = await svc.search('library');
      expect(byUse, hasLength(1));
    });

    test('导入模板：解析 + 落盘 + 预览缓存', () async {
      final svc = CoverStoreService(client: _mockClient());
      final tpl = await svc.fetchTemplate('圆角叠卡');
      expect(tpl.name, '圆角叠卡');
      expect(tpl.authorName, 'HappyQuQu');

      expect(await ImportedTemplateStore.list(), ['圆角叠卡']);
      final loaded = await ImportedTemplateStore.load('圆角叠卡');
      expect(loaded, isNotNull);
      expect(loaded!.name, '圆角叠卡');

      final preview = await svc.fetchPreview('圆角叠卡');
      expect(preview, isNotNull);
      expect(ImportedTemplateStore.previewPath('圆角叠卡'), isNotNull);
    });

    test('HTTP 失败抛错（UI 显示网络提示）', () async {
      final svc = CoverStoreService(
        client: MockClient((req) async => Response('boom', 500)),
      );
      expect(svc.fetchCatalog(), throwsException);
    });
  });

  group('753 ImportedTemplateStore（本地模板仓库）', () {
    test('离线导入 text + 删除', () async {
      const text = '{"name":"离线模板","canvasJson":{"objects":[]}}';
      final tpl = await ImportedTemplateStore.importText('x.json', text);
      expect(tpl.name, '离线模板');
      expect(await ImportedTemplateStore.list(), ['离线模板']);

      await ImportedTemplateStore.delete('离线模板');
      expect(await ImportedTemplateStore.list(), isEmpty);
      expect(await ImportedTemplateStore.load('离线模板'), isNull);
    });

    test('损坏 JSON → load 返回 null（容错）', () async {
      await File('${tmp.path}/坏模板.json').writeAsString('{ not json');
      expect(await ImportedTemplateStore.load('坏模板'), isNull);
    });

    test('756 F1 meta 回填迁移：旧导入（无 meta）按商店目录归位', () async {
      // 模拟旧版导入：只有 template.json，没有 meta.json。
      await ImportedTemplateStore.ensureReady();
      await File('${tmp.path}/旧合集.json')
          .writeAsString('{"name":"旧合集","canvasJson":{"objects":[]}}');
      var meta = await ImportedTemplateStore.metaFor('旧合集');
      expect(meta.uses, ['library'], reason: '迁移前兜底媒体库');

      final filled = await ImportedTemplateStore.backfillMissingMeta(const [
        CoverStoreTemplate(
            name: '旧合集', uses: ['collection'], tags: ['收藏']),
        CoverStoreTemplate(name: '不相关', uses: ['library'], tags: []),
      ]);
      expect(filled, 1);
      meta = await ImportedTemplateStore.metaFor('旧合集');
      expect(meta.uses, ['collection'], reason: '回填后归位合集');
      expect(meta.tags, ['收藏']);

      // 已有 meta 不覆盖。
      final again = await ImportedTemplateStore.backfillMissingMeta(const [
        CoverStoreTemplate(name: '旧合集', uses: ['library'], tags: []),
      ]);
      expect(again, 0);
    });

    test('754 分类元数据：导入携带 uses/tags，缺省媒体库', () async {
      await ImportedTemplateStore.save('带分类',
          '{"name":"带分类","canvasJson":{"objects":[]}}',
          uses: ['collection'], tags: ['收藏']);
      var meta = await ImportedTemplateStore.metaFor('带分类');
      expect(meta.uses, ['collection']);

      await ImportedTemplateStore.importText(
          '离线', '{"name":"离线","canvasJson":{"objects":[]}}');
      meta = await ImportedTemplateStore.metaFor('离线');
      expect(meta.uses, ['library'], reason: '离线导入默认媒体库');
    });
  });

  group('754 P6 多源镜像链', () {
    test('首源失败自动降级到下一源并记住好源', () async {
      final tried = <String>[];
      final client = MockClient((req) async {
        final host = req.url.host;
        tried.add(host);
        if (host == 'cdn.jsdelivr.net') return Response('down', 500);
        return Response.bytes(
            utf8.encode(jsonEncode({
              'version': 1,
              'templates': {
                '圆角叠卡': {
                  'recommendedUses': ['library'],
                  'tags': [],
                },
              },
            })),
            200);
      });
      final svc = CoverStoreService(client: client);
      final cat = await svc.fetchCatalog();
      expect(cat, hasLength(1));
      expect(tried.first, 'cdn.jsdelivr.net');
      expect(svc.currentSource, 'ghfast', reason: '降级成功并记住好源');

      // 第二次（新实例）直接走记住的好源（不再试 jsdelivr）。
      final client2 = MockClient((req) async {
        tried.add(req.url.host);
        return Response.bytes(
            utf8.encode(jsonEncode({'version': 1, 'templates': {}})), 200);
      });
      tried.clear();
      await CoverStoreService(client: client2).fetchCatalog();
      expect(tried, ['ghfast.top'], reason: '记住的好源优先');
    });

    test('全部源失败 → 提示可离线导入', () async {
      final svc = CoverStoreService(
          client: MockClient((req) async => Response('down', 500)));
      await expectLater(
        svc.fetchCatalog(),
        throwsA(predicate((e) => '$e'.contains('从文件导入'))),
      );
    });
  });
}
