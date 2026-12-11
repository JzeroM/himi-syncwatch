/// 社区模板商店（HappyQuQu/library-cover-store，MIT）+ 本地模板仓库。
///
/// **多源镜像链**（754 P6，国内网络可达性不赌任何单一源）：
/// ① jsDelivr CDN → ② ghfast.top → ③ gh-proxy.com → ④ GitHub 官方 raw，
/// 顺序降级 + 记住好源（会话内存 + 落盘），全部失败给「离线导入」提示。
///
/// 导入持久化到 `<appSupport>/cover_templates/`（template.json + preview.jpg
/// + 分类元数据 meta），保留 author 署名（MIT 要求）。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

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
      : _client = client ?? http.Client();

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
    if (persist) {
      await ImportedTemplateStore.save(
        tpl.name.isNotEmpty ? tpl.name : name,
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

  ({String name, String Function(String path) build})? _sourceByName(
      String? name) {
    for (final s in sources) {
      if (s.name == name) return s;
    }
    return null;
  }

  /// 顺序降级拉取：好源优先 → 其余依次；成功即记住。
  Future<Uint8List> _fetch(String path) async {
    await _loadGoodSource();
    final ordered = <({String name, String Function(String path) build})>[
      if (_goodSourceName != null && _sourceByName(_goodSourceName) != null)
        _sourceByName(_goodSourceName)!,
      for (final s in sources)
        if (s.name != _goodSourceName) s,
    ];
    Object? lastErr;
    for (final src in ordered) {
      try {
        final resp = await _client
            .get(Uri.parse(src.build(path)))
            .timeout(const Duration(seconds: 12));
        if (resp.statusCode == 200) {
          _rememberSource(src.name);
          return resp.bodyBytes;
        }
        lastErr = 'HTTP ${resp.statusCode}';
      } catch (e) {
        lastErr = e;
      }
    }
    throw Exception('模板源均不可达（${sources.length} 条线路），可从文件导入（$lastErr）');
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
              !f.path.endsWith('.meta.json'))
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
  static Future<FabricCoverTemplate> importText(String name, String text) async {
    final decoded = jsonDecode(text);
    if (decoded is! Map) throw const FormatException('template.json 非对象');
    final tpl = FabricCoverTemplate.fromJson(Map<String, dynamic>.from(decoded));
    await save(tpl.name.isNotEmpty ? tpl.name : name, text);
    return tpl;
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
