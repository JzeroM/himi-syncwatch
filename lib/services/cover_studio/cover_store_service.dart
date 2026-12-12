/// 社区模板商店（HappyQuQu/library-cover-store，MIT）+ 本地模板仓库。
///
/// **多源镜像链**（754 P6，国内网络可达性不赌任何单一源）：
/// ① jsDelivr CDN → ② ghfast.top → ③ gh-proxy.com → ④ GitHub 官方 raw。
/// 761：**并行竞速**（4 源同时发出、先成功先用，单源超时 5s——最坏 5s 出
/// 结果，不再顺序降级烧 48s+）+ **失败快记**（全链失败记 60s 冷却，冷却内
/// 秒出「暂不可达 + 离线导入」提示）+ **系统代理**（[SystemProxy] 读 Windows
/// 注册表 IE 代理设置，根治「浏览器能开、应用直连被掐」）。好源优先+记住
/// （会话内存 + 落盘），全部失败给「离线导入」提示。
///
/// 导入持久化到 `<appSupport>/cover_templates/`（template.json + preview.jpg
/// + 分类元数据 meta），保留 author 署名（MIT 要求）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path_provider/path_provider.dart';

import '../../services/system_proxy.dart';
import 'cover_preview_thumb.dart';
import 'fabric_template.dart';

/// 商店目录一条。
class CoverStoreTemplate {
  const CoverStoreTemplate({
    required this.name,
    required this.uses,
    required this.tags,
  });

  final String name;

  /// library / collection（用途；工作室分类归档依据）。
  final List<String> uses;
  final List<String> tags;
}

/// 社区模板商店客户端（多源镜像链）。
class CoverStoreService {
  CoverStoreService({http.Client? client, this.persist = true})
      : _client = client ?? _systemProxiedClient();

  /// 默认客户端走系统代理（761）：浏览器能开 GitHub 而应用直连被掐的根治。
  static http.Client _systemProxiedClient() {
    try {
      final io = HttpClient()..findProxy = SystemProxy.findProxy;
      return IOClient(io);
    } catch (_) {
      return http.Client();
    }
  }

  /// false = 只拉取解析不落盘（widget 测试跳过文件 IO）。
  final bool persist;

  final http.Client _client;
  List<CoverStoreTemplate>? _catalogCache;

  /// 镜像链（顺序降级；`path` 以 `/` 开头，含 URL 编码的中文段）。
  static final List<({String name, String Function(String path) build})>
      sources = [
    (
      name: 'jsdelivr',
      build: (p) =>
          'https://cdn.jsdelivr.net/gh/HappyQuQu/library-cover-store@main$p'
    ),
    (
      name: 'ghfast',
      build: (p) =>
          'https://ghfast.top/https://raw.githubusercontent.com/HappyQuQu/library-cover-store/main$p'
    ),
    (
      name: 'gh-proxy',
      build: (p) =>
          'https://gh-proxy.com/https://raw.githubusercontent.com/HappyQuQu/library-cover-store/main$p'
    ),
    (
      name: 'github',
      build: (p) =>
          'https://raw.githubusercontent.com/HappyQuQu/library-cover-store/main$p'
    ),
  ];

  /// 记住的好源（会话内存；[persist] 时同步落盘）。
  static String? _goodSourceName;

  /// 当前好源名（UI 线路指示；null = 还没试出）。
  String? get currentSource => _goodSourceName;

  static const String _sizesCacheFile = 'store_sizes.json';
  static const String _blacklistFile = 'store_blacklist.txt';

  /// 758 P8：画布高 > 宽 = 2:3 竖版封面模板——HIMI 库封面是横版用途，
  /// 竖版一律不要（含商店未来新增）。
  static bool isVerticalSize(double w, double h) => h > w;

  /// 可见目录：剔除竖版模板（已知尺寸/黑名单）+ 黑名单兜底。
  ///
  /// 首次按名字并发探测画布尺寸（模板 JSON 小文件，结果落盘缓存；
  /// 探测失败的按"未知"暂显——导入时二次判定 + 拒绝记黑名单闭环）。
  Future<List<CoverStoreTemplate>> fetchCatalogVisible() async {
    final all = await fetchCatalog();
    final names = [for (final t in all) t.name];
    final sizes = await _ensureSizes(names);
    final blocked = await _loadBlacklist();
    final out = <CoverStoreTemplate>[];
    for (final t in all) {
      if (blocked.contains(t.name)) continue;
      final sz = sizes[t.name];
      if (sz != null && isVerticalSize(sz.w, sz.h)) continue;
      out.add(t);
    }
    return out;
  }

  /// 目录（classifications.json；24h/会话内存缓存）。
  Future<List<CoverStoreTemplate>> fetchCatalog() async {
    final cached = _catalogCache;
    if (cached != null) return cached;
    await _loadGoodSource();
    final bytes = await _fetch('/classifications.json');
    final decoded = jsonDecode(utf8.decode(bytes));
    final templates = decoded is Map ? decoded['templates'] : null;
    final out = <CoverStoreTemplate>[];
    if (templates is Map) {
      templates.forEach((name, v) {
        if (v is! Map) return;
        out.add(CoverStoreTemplate(
          name: name.toString(),
          uses: [
            for (final u in (v['recommendedUses'] as List? ?? const []))
              u.toString(),
          ],
          tags: [for (final t in (v['tags'] as List? ?? const [])) t.toString()],
        ));
      });
    }
    out.sort((a, b) => a.name.compareTo(b.name));
    _catalogCache = out;
    return out;
  }

  /// 客户端搜索（可见目录版：竖版/黑名单已剔除）。
  Future<List<CoverStoreTemplate>> searchVisible(String query) async {
    final all = await fetchCatalogVisible();
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return [
      for (final t in all)
        if (t.name.toLowerCase().contains(q) ||
            t.tags.any((tag) => tag.toLowerCase().contains(q)) ||
            t.uses.any((u) => u.toLowerCase().contains(q)))
          t,
    ];
  }

  /// 客户端搜索：名称/标签/用途模糊命中。
  Future<List<CoverStoreTemplate>> search(String query) async {
    final all = await fetchCatalog();
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return [
      for (final t in all)
        if (t.name.toLowerCase().contains(q) ||
            t.tags.any((tag) => tag.toLowerCase().contains(q)) ||
            t.uses.any((u) => u.toLowerCase().contains(q)))
          t,
    ];
  }

  /// 预览图公开 URL（列表缩略；随好源切换）。
  String previewUrl(String name) {
    final src = _sourceByName(_goodSourceName) ?? sources.first;
    return src.build('/${Uri.encodeComponent(name)}/preview.jpg');
  }

  /// 下载并解析模板正文 + 落盘（含分类元数据）。
  Future<FabricCoverTemplate> fetchTemplate(
    String name, {
    List<String>? uses,
    List<String>? tags,
  }) async {
    final bytes = await _fetch('/${Uri.encodeComponent(name)}/template.json');
    final text = utf8.decode(bytes);
    final decoded = jsonDecode(text);
    if (decoded is! Map) throw const FormatException('template.json 非对象');
    final tpl = FabricCoverTemplate.fromJson(Map<String, dynamic>.from(decoded));
    // 758 P8：竖版画布拒绝导入并记黑名单（商店未来新增竖版点一次即永久消失）。
    if (isVerticalSize(tpl.canvasWidth, tpl.canvasHeight)) {
      await _blockName(tpl.name.isNotEmpty ? tpl.name : name);
      throw const FormatException('该模板为竖版封面，不适用于媒体库封面');
    }
    if (persist) {
      // 763：落盘键 = **商店文件夹名**（与预览/meta 同键）——此前存
      // tpl.name（JSON 名）与预览文件夹名错位 =「导入没示例图」「已导入
      // 判定失配」的共同根因。
      await ImportedTemplateStore.save(
        name,
        text,
        uses: uses,
        tags: tags,
      );
    }
    return tpl;
  }

  /// 下载预览图（失败返回 null；导入后本地缓存）。
  Future<Uint8List?> fetchPreview(String name) async {
    try {
      final bytes = await _fetch('/${Uri.encodeComponent(name)}/preview.jpg');
      if (persist) {
        await ImportedTemplateStore.savePreview(name, bytes);
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  // ── 多源镜像链 ─────────────────────────────────────────────

  /// 761：全链失败的冷却截止（静态——商店实例多、网络状态是全局的）。
  static DateTime? _failedUntil;

  /// 测试用：清网络状态（冷却）。
  @visibleForTesting
  static void debugClearNetworkState() => _failedUntil = null;

  /// 测试用：清记住的好源。
  @visibleForTesting
  static void debugClearGoodSource() => _goodSourceName = null;

  /// 全链失败冷却期（秒）：期间点开秒出「暂不可达 + 离线导入」，不重烧。
  static const int _failCooldownSeconds = 60;

  ({String name, String Function(String path) build})? _sourceByName(
      String? name) {
    for (final s in sources) {
      if (s.name == name) return s;
    }
    return null;
  }

  /// 并行竞速拉取（761）：**好源优先单发**（记住的源 5s 超时直取——探测
  /// 等多请求场景不放大流量）；无好源/失败 → 其余源**同时竞速**先成功先
  /// 用（最坏 5s 出结果，旧顺序降级最坏 48s+，用户实测卡 60s）。成功即
  /// 记住；全链失败记 60s 冷却。
  Future<Uint8List> _fetch(String path) async {
    await _loadGoodSource();
    final failedUntil = _failedUntil;
    if (failedUntil != null && DateTime.now().isBefore(failedUntil)) {
      throw Exception(
          '模板源暂不可达（${failedUntil.difference(DateTime.now()).inSeconds + 1}s 后自动重试），可从文件导入');
    }
    final good = _sourceByName(_goodSourceName);
    if (good != null) {
      try {
        final resp = await _client
            .get(Uri.parse(good.build(path)))
            .timeout(const Duration(seconds: 5));
        if (resp.statusCode == 200) return resp.bodyBytes;
      } catch (_) {}
    }
    final rest = <({String name, String Function(String path) build})>[
      for (final s in sources)
        if (s.name != _goodSourceName) s,
    ];
    final completer = Completer<Uint8List>();
    Object? lastErr;
    var pending = rest.length;
    for (final src in rest) {
      () async {
        try {
          final resp = await _client
              .get(Uri.parse(src.build(path)))
              .timeout(const Duration(seconds: 5));
          if (resp.statusCode == 200) {
            if (!completer.isCompleted) {
              _rememberSource(src.name);
              completer.complete(resp.bodyBytes);
            }
          } else {
            lastErr = 'HTTP ${resp.statusCode}';
          }
        } catch (e) {
          lastErr = e;
        } finally {
          pending--;
          if (pending == 0 && !completer.isCompleted) {
            _failedUntil = DateTime.now()
                .add(const Duration(seconds: _failCooldownSeconds));
            completer.completeError(Exception(
                '模板源均不可达（${sources.length} 条线路），可从文件导入（$lastErr）'));
          }
        }
      }();
    }
    return completer.future;
  }

  Future<void> _loadGoodSource() async {
    if (_goodSourceName != null || !persist) return;
    try {
      final dir = await ImportedTemplateStore.ensureReady();
      final file = File(
          '$dir${Platform.pathSeparator}${ImportedTemplateStore.sourceCacheFile}');
      if (await file.exists()) {
        final name = (await file.readAsString()).trim();
        if (_sourceByName(name) != null) _goodSourceName = name;
      }
    } catch (_) {}
  }

  Future<void> _rememberSource(String name) async {
    if (_goodSourceName == name) return;
    _goodSourceName = name;
    if (!persist) return;
    try {
      final dir = await ImportedTemplateStore.ensureReady();
      final file = File(
          '$dir${Platform.pathSeparator}${ImportedTemplateStore.sourceCacheFile}');
      await file.writeAsString(name, flush: true);
    } catch (_) {}
  }

  // ── 758 P8：画布尺寸探测（列表阶段剔除竖版）──────────────────

  /// name → 画布尺寸；只探测缓存缺失的（尺寸不变，新模板才拉）。
  Future<Map<String, ({double w, double h})>> _ensureSizes(
      List<String> names) async {
    final cache = <String, ({double w, double h})>{};
    if (persist) {
      try {
        final dir = await ImportedTemplateStore.ensureReady();
        final file = File('$dir${Platform.pathSeparator}$_sizesCacheFile');
        if (await file.exists()) {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is Map) {
            decoded.forEach((k, v) {
              if (v is List && v.length == 2) {
                final w = (v[0] as num?)?.toDouble() ?? 0;
                final h = (v[1] as num?)?.toDouble() ?? 0;
                if (w > 0 && h > 0) cache[k.toString()] = (w: w, h: h);
              }
            });
          }
        }
      } catch (_) {}
    }
    final missing = [for (final n in names) if (!cache.containsKey(n)) n];
    if (missing.isEmpty) return cache;
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= missing.length) return;
        final name = missing[i];
        try {
          final bytes =
              await _fetch('/${Uri.encodeComponent(name)}/template.json');
          final decoded = jsonDecode(utf8.decode(bytes));
          if (decoded is Map) {
            final tpl = FabricCoverTemplate.fromJson(
                Map<String, dynamic>.from(decoded));
            cache[name] = (w: tpl.canvasWidth, h: tpl.canvasHeight);
          }
        } catch (_) {
          // 探测失败：缓存不写，下次再试（列表暂显，导入二次判定兜底）。
        }
      }
    }

    await Future.wait([for (var k = 0; k < 6; k++) worker()]);
    if (persist && cache.isNotEmpty) {
      try {
        final dir = await ImportedTemplateStore.ensureReady();
        await File('$dir${Platform.pathSeparator}$_sizesCacheFile').writeAsString(
          jsonEncode(
              {for (final e in cache.entries) e.key: [e.value.w, e.value.h]}),
          flush: true,
        );
      } catch (_) {}
    }
    return cache;
  }

  Future<Set<String>> _loadBlacklist() async {
    if (!persist) return const {};
    try {
      final dir = await ImportedTemplateStore.ensureReady();
      final file = File('$dir${Platform.pathSeparator}$_blacklistFile');
      if (!await file.exists()) return const {};
      return (await file.readAsString())
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet();
    } catch (_) {
      return const {};
    }
  }

  Future<void> _blockName(String name) async {
    if (!persist) return;
    try {
      final dir = await ImportedTemplateStore.ensureReady();
      final file = File('$dir${Platform.pathSeparator}$_blacklistFile');
      final existing = await _loadBlacklist();
      if (existing.contains(name)) return;
      await file.writeAsString('${existing.join('\n')}\n$name\n', flush: true);
    } catch (_) {}
  }
}

/// 本地已导入模板仓库（template.json + preview.jpg + 分类元数据）。
class ImportedTemplateStore {
  ImportedTemplateStore._();

  static const String dirName = 'cover_templates';
  static const String sourceCacheFile = 'store_source.txt';

  static String? _dirPath;

  static Future<String> ensureReady() async {
    final cached = _dirPath;
    if (cached != null) return cached;
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}$dirName');
    if (!await dir.exists()) await dir.create(recursive: true);
    _dirPath = dir.path;
    return dir.path;
  }

  static void setDirForTest(String path) => _dirPath = path;

  static String _safeName(String name) =>
      name.replaceAll(RegExp(r'[/\\:*?"<>|]'), '_');

  static String? _templatePath(String name) {
    final dirPath = _dirPath;
    if (dirPath == null) return null;
    return '$dirPath${Platform.pathSeparator}${_safeName(name)}.json';
  }

  static Future<Directory> _readyDir() async {
    final dirPath = await ensureReady();
    final dir = Directory(dirPath);
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 保存（导入）模板正文 + 分类元数据（uses/tags；离线导入缺省 library）。
  static Future<void> save(
    String name,
    String jsonText, {
    List<String>? uses,
    List<String>? tags,
  }) async {
    final dir = await _readyDir();
    await File('${dir.path}${Platform.pathSeparator}${_safeName(name)}.json')
        .writeAsString(jsonText, flush: true);
    final meta = jsonEncode({
      'uses': uses ?? const ['library'],
      'tags': tags ?? const <String>[],
    });
    await File('${dir.path}${Platform.pathSeparator}${_safeName(name)}.meta.json')
        .writeAsString(meta, flush: true);
  }

  static Future<void> savePreview(String name, List<int> bytes) async {
    final dir = await _readyDir();
    await File(
            '${dir.path}${Platform.pathSeparator}${_safeName(name)}.preview.jpg')
        .writeAsBytes(bytes, flush: true);
  }

  /// 763：目录内缓存旁车文件（不是模板——曾被 list() 当模板列出，
  /// 「store_sizes 出现在媒体库分类、删除后又出现」的根因；删除会把缓存
  /// 删掉、下次刷新重写 = 复现）。
  static const Set<String> _sidecars = {
    'store_sizes.json',
    'store_source.txt',
    'store_blacklist.txt',
  };

  /// 已导入模板名称列表（按名排序；目录未初始化时自举）。
  static Future<List<String>> list() async {
    final dirPath = await ensureReady();
    try {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) return const [];
      final names = <String>[
        for (final f in dir.listSync())
          if (f is File &&
              f.path.endsWith('.json') &&
              !f.path.endsWith('.meta.json') &&
              !_sidecars.contains(f.uri.pathSegments.last))
            _decodeName(f.uri.pathSegments.last),
      ]..sort();
      return names;
    } catch (_) {
      return const [];
    }
  }

  static String _decodeName(String fileName) =>
      fileName.substring(0, fileName.length - '.json'.length);

  /// 分类元数据（无 meta → `uses: [library]` 兜底——离线导入默认「媒体库」）。
  static Future<({List<String> uses, List<String> tags})> metaFor(
      String name) async {
    try {
      final dirPath = await ensureReady();
      final file = File(
          '$dirPath${Platform.pathSeparator}${_safeName(name)}.meta.json');
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          return (
            uses: [
              for (final u in (decoded['uses'] as List? ?? const ['library']))
                u.toString(),
            ],
            tags: [
              for (final t in (decoded['tags'] as List? ?? const []))
                t.toString(),
            ],
          );
        }
      }
    } catch (_) {}
    return (uses: const ['library'], tags: const <String>[]);
  }

  /// 加载已导入模板；无/损坏返回 null。
  static Future<FabricCoverTemplate?> load(String name) async {
    final path = _templatePath(name);
    if (path == null) return null;
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      return FabricCoverTemplate.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  /// 预览图路径（无返回 null）。
  static String? previewPath(String name) {
    final dirPath = _dirPath;
    if (dirPath == null) return null;
    final file = File(
        '$dirPath${Platform.pathSeparator}${_safeName(name)}.preview.jpg');
    return file.existsSync() ? file.path : null;
  }

  /// 删除导入（模板 + 预览 + 元数据）。
  static Future<void> delete(String name) async {
    // 763：缓存旁车不是模板——拒绝删除（此前删 store_sizes 会把缓存抹掉，
    // 下次商店刷新又重写 = 用户看到「删了又出现」）。
    if (_sidecars.contains('$name.json') || _sidecars.contains(name)) return;

    final dirPath = _dirPath;
    if (dirPath == null) return;
    for (final suffix in ['.json', '.meta.json', '.preview.jpg']) {
      final file =
          File('$dirPath${Platform.pathSeparator}${_safeName(name)}$suffix');
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  /// 离线导入（用户选的 template.json 文本；分类默认「媒体库」）。
  /// 758 P8：竖版画布（高 > 宽）拒绝导入。
  static Future<FabricCoverTemplate> importText(String name, String text) async {
    final decoded = jsonDecode(text);
    if (decoded is! Map) throw const FormatException('template.json 非对象');
    final tpl = FabricCoverTemplate.fromJson(Map<String, dynamic>.from(decoded));
    if (tpl.canvasHeight > tpl.canvasWidth) {
      throw const FormatException('该模板为竖版封面，不适用于媒体库封面');
    }
    final key = tpl.name.isNotEmpty ? tpl.name : name;
    await save(key, text);
    // 763：导入即带图——离线导入无官方预览 → 自渲染占位缩略图。
    try {
      await savePreview(key, await CoverPreviewThumb.render(tpl));
    } catch (_) {}
    return tpl;
  }

  /// 758 P8：本地已导入模板是否竖版（工作室列表隐藏用；解析失败不隐藏）。
  static Future<bool> isVerticalImported(String name) async {
    final tpl = await load(name);
    return tpl != null && tpl.canvasHeight > tpl.canvasWidth;
  }

  /// 762：落盘键解析（含旧键软迁移）——键精确命中返回之；未命中时按
  /// tpl.name 反查真实落盘键（v1.6.73 草稿键 = JSON 名 ≠ 落盘键，商店
  /// 文件夹名与 JSON 名 62/69 不同名——选中框恒不亮的根因）。
  static Future<String?> resolveKey(String key) async {
    if ((await load(key)) != null) return key;
    for (final n in await list()) {
      final t = await load(n);
      if (t != null && t.name == key) return n;
    }
    return null;
  }

  /// 763：老数据一键迁移——v1.6.74~1.6.82 落盘键 = tpl.name（JSON 名），
  /// 与商店文件夹名 62/69 不同名 → 预览/已导入判定/命名全错位。目录在手
  /// 时把旧键三件套（json/meta/preview）重命名到文件夹名；旧流程存的
  /// 孤儿预览（文件夹名.preview.jpg）顺势收养。幂等。
  static Future<void> migrateLegacyKeys(List<String> catalogNames) async {
    try {
      final dirPath = await ensureReady();
      final names = await list();
      for (final e in catalogNames) {
        if (names.contains(e)) continue; // 已是新键
        // 找旧键候选（新键不动）：尾段/包含/共享前缀 ≥3 字。
        final candidates = <String>[
          for (final n in names)
            if (!catalogNames.contains(n) && _namesRelated(n, e)) n,
        ];
        if (candidates.isEmpty) continue;
        final oldKey = candidates.first;
        final oldSafe = _safeName(oldKey);
        final newSafe = _safeName(e);
        Future<void> rename(String suffix) async {
          final sep = Platform.pathSeparator;
          final from = File('$dirPath$sep$oldSafe$suffix');
          final to = File('$dirPath$sep$newSafe$suffix');
          if (await from.exists() && !await to.exists()) {
            await from.rename(to.path);
          }
        }

        await rename('.json');
        await rename('.meta.json');
        await rename('.preview.jpg'); // 孤儿预览（新名下）不动
      }
    } catch (_) {}
  }

  /// 名称关联启发（763 迁移用）：同名 / 「·」尾段一致 / 互相包含 /
  /// 共享前缀 ≥3 字（'横竖双图票根'↔'票根 · 横竖双映' 类）。
  static bool _namesRelated(String a, String b) {
    if (a == b) return true;
    String tail(String s) {
      final i = s.lastIndexOf('·');
      return i < 0 ? s : s.substring(i + 1).trim();
    }

    final ta = tail(a);
    final tb = tail(b);
    if (ta == tb) return true;
    if (a.endsWith(tb) || b.endsWith(ta)) return true;
    var p = 0;
    while (p < a.length && p < b.length && a[p] == b[p]) {
      p++;
    }
    return p >= 3;
  }

  /// 763：预览回填（**导入即带图**存量兜底）——已导入缺预览的先拉官方
  /// 示例图（[fetchOfficial] 传入商店 fetchPreview），拉不到自渲染占位。
  static Future<void> backfillPreviews(
    Future<bool> Function(String key) fetchOfficial,
  ) async {
    try {
      for (final n in await list()) {
        if (previewPath(n) != null) continue;
        var ok = false;
        try {
          ok = await fetchOfficial(n);
        } catch (_) {
          ok = false;
        }
        if (ok && previewPath(n) != null) continue;
        // 自渲染占位（模板自身布局/形状/文字保真）。
        final tpl = await load(n);
        if (tpl != null) {
          try {
            await savePreview(n, await CoverPreviewThumb.render(tpl));
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// 756 F1：**meta 回填迁移**——旧版本导入的模板没有分类元数据（会被
  /// 兜底误归「媒体库」）；商店目录拉到后按名称匹配回填 uses/tags。
  /// 仅补缺失，不覆盖已有 meta。返回回填数量。
  static Future<int> backfillMissingMeta(
      List<CoverStoreTemplate> catalog) async {
    final dirPath = await ensureReady();
    var filled = 0;
    try {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) return 0;
      final names = await list();
      final byName = {for (final t in catalog) t.name: t};
      for (final n in names) {
        final metaFile = File(
            '$dirPath${Platform.pathSeparator}${_safeName(n)}.meta.json');
        if (await metaFile.exists()) continue;
        final entry = byName[n];
        if (entry == null) continue;
        await metaFile.writeAsString(
          jsonEncode({'uses': entry.uses, 'tags': entry.tags}),
          flush: true,
        );
        filled++;
      }
    } catch (_) {}
    return filled;
  }
}
