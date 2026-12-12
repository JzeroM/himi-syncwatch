import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_store_service.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

void main() {
  setUp(() {
    // 761：竞速/冷却/好源是静态状态——每例清零（测试隔离）。
    CoverStoreService.debugClearNetworkState();
    CoverStoreService.debugClearGoodSource();
  });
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

  group('758 P8 竖版模板全链不可见', () {
    MockClient _vClient({void Function(String path)? onRequest}) =>
        MockClient((req) async {
          // Uri.path 保留 percent-encoding——解码后再匹配（中文名模板）。
          final path = Uri.decodeFull(req.url.path);
          onRequest?.call(path);
          if (path.endsWith('classifications.json')) {
            return Response.bytes(
              utf8.encode(jsonEncode({
                'version': 1,
                'templates': {
                  '横版甲': {
                    'recommendedUses': ['library'],
                    'tags': [],
                  },
                  '竖版乙': {
                    'recommendedUses': ['collection'],
                    'tags': [],
                  },
                },
              })),
              200,
            );
          }
          if (path.contains('竖版乙') && path.endsWith('template.json')) {
            return Response.bytes(
              utf8.encode(jsonEncode({
                'name': '竖版乙',
                'canvasJson': {'width': 1200, 'height': 1800, 'objects': []},
              })),
              200,
            );
          }
          if (path.endsWith('template.json')) {
            return Response.bytes(
              utf8.encode(jsonEncode({
                'name': '横版甲',
                'canvasJson': {'width': 1920, 'height': 1080, 'objects': []},
              })),
              200,
            );
          }
          return Response.bytes(const [1], 200);
        });

    test('fetchCatalogVisible：竖版剔除、横版保留', () async {
      final svc = CoverStoreService(client: _vClient());
      final visible = await svc.fetchCatalogVisible();
      expect(visible.map((e) => e.name), ['横版甲']);
    });

    test('fetchTemplate 竖版拒绝并记黑名单（再次列表也不显示）', () async {
      final svc = CoverStoreService(client: _vClient());
      await expectLater(
        svc.fetchTemplate('竖版乙'),
        throwsA(predicate((e) => '$e'.contains('竖版封面'))),
      );
      expect(await ImportedTemplateStore.list(), isEmpty, reason: '拒绝不落盘');
      final visible = await svc.fetchCatalogVisible();
      expect(visible.map((e) => e.name), ['横版甲'], reason: '黑名单闭环');
    });

    test('importText 竖版拒绝；isVerticalImported 判定', () async {
      await expectLater(
        ImportedTemplateStore.importText('x',
            '{"name":"竖","canvasJson":{"width":1200,"height":1800,"objects":[]}}'),
        throwsA(predicate((e) => '$e'.contains('竖版封面'))),
      );
      await ImportedTemplateStore.importText('h',
          '{"name":"横","canvasJson":{"width":1920,"height":1080,"objects":[]}}');
      expect(await ImportedTemplateStore.isVerticalImported('横'), isFalse);
      // 手工塞一个竖版（旧误导入）→ 判定 true。
      await File('${tmp.path}/旧竖.json').writeAsString(
          '{"name":"旧竖","canvasJson":{"width":1200,"height":1800,"objects":[]}}');
      expect(await ImportedTemplateStore.isVerticalImported('旧竖'), isTrue);
    });

    test('尺寸探测缓存：第二次列表不再拉 template.json', () async {
      final probed = <String>[];
      final svc = CoverStoreService(client: _vClient(onRequest: probed.add));
      await svc.fetchCatalogVisible();
      final first = probed.where((p) => p.endsWith('template.json')).length;
      probed.clear();
      await CoverStoreService(client: _vClient(onRequest: probed.add))
          .fetchCatalogVisible();
      expect(probed.where((p) => p.endsWith('template.json')), isEmpty,
          reason: '尺寸走落盘缓存');
      expect(first, 2);
    });
  });

  group('763 命名键统一 + 导入即带图', () {
    test('fetchTemplate 落盘键 = 商店文件夹名（预览/已导入判定同键）', () async {
      final client = MockClient((req) async {
        if (req.url.path.endsWith('template.json')) {
          return Response.bytes(
              utf8.encode(jsonEncode({
                'name': '深色试作 · 银幕折页',
                'canvasJson': {'width': 1920, 'height': 1080, 'objects': []},
              })),
              200);
        }
        return Response.bytes(const [1], 200);
      });
      final svc = CoverStoreService(client: client);
      await svc.fetchTemplate('银幕折页');
      expect(await ImportedTemplateStore.list(), ['银幕折页'],
          reason: '落盘键 = 文件夹名（不再存 JSON 名）');
      final tpl = await ImportedTemplateStore.load('银幕折页');
      expect(tpl?.name, '深色试作 · 银幕折页', reason: '内容 name 字段照旧保留');
    });

    test('migrateLegacyKeys：旧 JSON 名键三件套迁到文件夹名（含孤儿预览收养）',
        () async {
      // 模拟 v1.6.74~82 旧数据：模板存 '深色试作 · 银幕折页.json'，预览存
      // '银幕折页.preview.jpg'（孤儿——旧流程的错位产物）。
      const text =
          '{"name":"深色试作 · 银幕折页","canvasJson":{"width":1920,"height":1080,"objects":[]}}';
      await ImportedTemplateStore.save('深色试作 · 银幕折页', text);
      final dir = await ImportedTemplateStore.ensureReady();
      await File('$dir/银幕折页.preview.jpg').writeAsBytes(const [9, 9]);

      await ImportedTemplateStore.migrateLegacyKeys(['银幕折页', '其他模板']);
      expect(await ImportedTemplateStore.list(), ['银幕折页'],
          reason: '旧键重命名到位');
      expect(ImportedTemplateStore.previewPath('银幕折页'), isNotNull,
          reason: '孤儿预览收养成功');
      final tpl = await ImportedTemplateStore.load('银幕折页');
      expect(tpl?.name, '深色试作 · 银幕折页');
    });

    test('backfillPreviews：缺图自渲染占位（导入即带图兜底）', () async {
      await ImportedTemplateStore.save(
          '涟漪留白',
          '{"name":"涟漪留白","canvasJson":{"width":1920,"height":1080,'
              '"background":"#dde8d6","objects":[]}}');
      expect(ImportedTemplateStore.previewPath('涟漪留白'), isNull);
      await ImportedTemplateStore.backfillPreviews((key) async => false);
      final path = ImportedTemplateStore.previewPath('涟漪留白');
      expect(path, isNotNull, reason: '自渲染缩略图已落盘');
      final bytes = await File(path!).readAsBytes();
      expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47], reason: '合法 PNG');
    });

    test('importText 离线导入即带图（自渲染占位）', () async {
      await ImportedTemplateStore.importText(
          'x.json',
          '{"name":"票根收藏","canvasJson":{"width":1920,"height":1080,"objects":[]}}');
      expect(ImportedTemplateStore.previewPath('票根收藏'), isNotNull,
          reason: '离线导入也有示例图');
    });
  });

  group('763 store_sizes 缓存泄漏', () {
    test('list() 排除缓存旁车；delete 拒删缓存（删了又出现的根因）', () async {
      await ImportedTemplateStore.save('银幕折页',
          '{"name":"银幕折页","canvasJson":{"width":1920,"height":1080,"objects":[]}}');
      // 模拟商店刷新后写入的缓存。
      final dir = await ImportedTemplateStore.ensureReady();
      final cache = File('$dir/store_sizes.json');
      await cache.writeAsString('{"银幕折页":{"w":1920,"h":1080}}');
      await File('$dir/store_source.txt').writeAsString('ghfast');

      expect(await ImportedTemplateStore.list(), ['银幕折页'],
          reason: '缓存旁车不再被当成模板');

      await ImportedTemplateStore.delete('store_sizes');
      expect(await cache.exists(), isTrue, reason: 'delete 拒删缓存');
      await ImportedTemplateStore.delete('银幕折页');
      expect(await ImportedTemplateStore.list(), isEmpty, reason: '真模板可删');
    });
  });

  group('762 选中键制 + 旧键软迁移', () {
    test('resolveKey：精确命中 + 按 tpl.name 反查旧键', () async {
      // 模拟 v1.6.73 旧数据：落盘键 = 商店文件夹名，JSON name 不同名
      //（62/69 套如此——选中框恒不亮的根因场景）。
      const text = '{"name":"深色试作 · 银幕折页","canvasJson":'
          '{"width":1920,"height":1080,"objects":[]}}';
      await ImportedTemplateStore.save('银幕折页', text);
      expect(await ImportedTemplateStore.resolveKey('银幕折页'), '银幕折页',
          reason: '落盘键精确命中');
      expect(
          await ImportedTemplateStore.resolveKey('深色试作 · 银幕折页'),
          '银幕折页',
          reason: '旧键（JSON 名）软迁移到真实落盘键');
      expect(await ImportedTemplateStore.resolveKey('不存在'), isNull);
    });
  });

  group('761 竞速 + 失败快记', () {
    test('好源缺失 → 竞速其余源，先成先用', () async {
      // jsdelivr 500；gh-proxy 秒成；ghfast/github 慢成——竞速 gh-proxy 赢。
      Response ok() => Response.bytes(
          utf8.encode(jsonEncode({'version': 1, 'templates': {}})), 200);
      final client = MockClient((req) async {
        final host = req.url.host;
        if (host == 'cdn.jsdelivr.net') return Response('down', 500);
        if (host == 'gh-proxy.com') return ok();
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return ok();
      });
      final svc = CoverStoreService(client: client);
      final sw = Stopwatch()..start();
      await svc.fetchCatalog();
      expect(sw.elapsedMilliseconds, lessThan(300),
          reason: '不等慢源（竞速先成先用）');
      expect(svc.currentSource, 'gh-proxy');
    });

    test('全部失败后 60s 冷却：秒出「暂不可达」，不再打网络', () async {
      var hits = 0;
      final client = MockClient((req) async {
        hits++;
        return Response('down', 500);
      });
      await expectLater(
        CoverStoreService(client: client).fetchCatalog(),
        throwsA(predicate((e) => '$e'.contains('从文件导入'))),
      );
      final hitsAfter = hits;
      final sw = Stopwatch()..start();
      await expectLater(
        CoverStoreService(client: client).fetchCatalog(),
        throwsA(predicate((e) => '$e'.contains('暂不可达'))),
      );
      expect(hits, hitsAfter, reason: '冷却内不打网络');
      expect(sw.elapsedMilliseconds, lessThan(300), reason: '秒出（不重烧链）');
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
