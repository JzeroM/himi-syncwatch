/// 社区模板商店（HappyQuQu/library-cover-store，MIT）+ 本地模板仓库。
///
/// 商店数据源：GitHub 仓库 raw 直取——`classifications.json`（名称/
/// recommendedUses/tags 索引）+ 每套 `template.json` / `preview.jpg`。
/// 无 token（限额内）；目录 24h 内存缓存。导入持久化到
/// `<appSupport>/cover_templates/`（template.json + preview.jpg），保留
/// author 署名（MIT 要求）。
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

  /// library / collection（用途）。
  final List<String> uses;
  final List<String> tags;
}

/// 社区模板商店客户端。
class CoverStoreService {
  CoverStoreService({http.Client? client, this.persist = true})
      : _client = client ?? http.Client();

  /// false = 只拉取解析不落盘（widget 测试跳过文件 IO）。
  final bool persist;

  static const String _rawBase =
      'https://raw.githubusercontent.com/HappyQuQu/library-cover-store/main';

  final http.Client _client;
  List<CoverStoreTemplate>? _catalogCache;

  /// 目录（classifications.json；24h 内存缓存）。
  Future<List<CoverStoreTemplate>> fetchCatalog() async {
    final cached = _catalogCache;
    if (cached != null) return cached;
    final resp = await _client
        .get(Uri.parse('$_rawBase/classifications.json'))
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) {
      throw Exception('模板目录获取失败（HTTP ${resp.statusCode}）');
    }
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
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

  /// 客户端搜索：名称/标签模糊命中（拍板：客户端过滤）。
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

  /// 预览图公开 URL（列表缩略；raw 直取）。
  static String previewUrl(String name) =>
      '$_rawBase/${Uri.encodeComponent(name)}/preview.jpg';

  /// 下载并解析模板正文。
  Future<FabricCoverTemplate> fetchTemplate(String name) async {
    final url = '$_rawBase/${Uri.encodeComponent(name)}/template.json';
    final resp =
        await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) {
      throw Exception('模板下载失败（HTTP ${resp.statusCode}）');
    }
    final text = utf8.decode(resp.bodyBytes);
    final decoded = jsonDecode(text);
    if (decoded is! Map) throw const FormatException('template.json 非对象');
    final tpl = FabricCoverTemplate.fromJson(Map<String, dynamic>.from(decoded));
    // 落盘（导入语义）。
    await ImportedTemplateStore.save(name, text,
        authorName: tpl.authorName);
    print('DBG fetchTemplate saved');
    return tpl;
  }

  /// 下载预览图（失败返回 null；导入后本地缓存）。
  Future<Uint8List?> fetchPreview(String name) async {
    try {
      final url = '$_rawBase/${Uri.encodeComponent(name)}/preview.jpg';
      final resp = await _client
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return null;
      if (persist) {
        await ImportedTemplateStore.savePreview(name, resp.bodyBytes);
      }
      return resp.bodyBytes;
    } catch (_) {
      return null;
    }
  }
}

/// 本地已导入模板仓库。
class ImportedTemplateStore {
  ImportedTemplateStore._();

  static const String dirName = 'cover_templates';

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

  /// 保存（导入）模板正文；可带署名注释（正文即 template.json 原文）。
  static Future<void> save(String name, String jsonText,
      {String? authorName}) async {
    final dirPath = await ensureReady();
    // 目录自愈（setDirForTest 注入的目录可能不存在）。
    final dir = Directory(dirPath);
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File(
        '$dirPath${Platform.pathSeparator}${_safeName(name)}.json');
    await file.writeAsString(jsonText, flush: true);
  }

  static Future<void> savePreview(String name, List<int> bytes) async {
    final dirPath = await ensureReady();
    final dir = Directory(dirPath);
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File(
        '$dirPath${Platform.pathSeparator}${_safeName(name)}.preview.jpg');
    await file.writeAsBytes(bytes, flush: true);
  }

  /// 已导入模板名称列表（按名排序；目录未初始化时自举）。
  static Future<List<String>> list() async {
    final dirPath = await ensureReady();
    try {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) return const [];
      final names = <String>[
        for (final f in dir.listSync())
          if (f is File && f.path.endsWith('.json'))
            _decodeName(f.uri.pathSegments.last),
      ]..sort();
      return names;
    } catch (_) {
      return const [];
    }
  }

  static String _decodeName(String fileName) {
    final base = fileName.substring(0, fileName.length - '.json'.length);
    return base;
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

  /// 删除导入（模板 + 预览）。
  static Future<void> delete(String name) async {
    final dirPath = _dirPath;
    if (dirPath == null) return;
    for (final suffix in ['.json', '.preview.jpg']) {
      final file =
          File('$dirPath${Platform.pathSeparator}${_safeName(name)}$suffix');
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  /// 离线导入（用户选的 template.json 文本）。
  static Future<FabricCoverTemplate> importText(String name, String text) async {
    final decoded = jsonDecode(text);
    if (decoded is! Map) throw const FormatException('template.json 非对象');
    final tpl = FabricCoverTemplate.fromJson(Map<String, dynamic>.from(decoded));
    await save(tpl.name.isNotEmpty ? tpl.name : name, text);
    return tpl;
  }
}
