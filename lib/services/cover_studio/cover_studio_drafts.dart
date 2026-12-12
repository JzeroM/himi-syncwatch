/// 媒体库封面工作室 · 草稿记忆（每库独立）。
///
/// 每个媒体库记住自己的模板选择、主/副标题、背景 seed 与「跟随主题」，
/// 持久化 key = `serverId|libId`（拍板：各媒体库单独自定义，互不影响）。
/// 非机密数据 → 普通 JSON 文件（同 `WindowBoundsStore` 口径）。
/// （759：标题样式参数随 P10 回退移除——样式严格按官方模板作者定死；
/// 旧草稿里的微调字段自动忽略。）
library;

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 一份封面草稿。
class CoverStudioDraft {
  const CoverStudioDraft({
    this.templateId = 'stacked-cards',
    this.primaryTitle = '',
    this.secondaryTitle = '',
    this.backgroundSeed = 0,
    this.followTheme = false,
    this.randomPalette = false,
  });

  final String templateId;
  final String primaryTitle;
  final String secondaryTitle;
  final int backgroundSeed;
  final bool followTheme;

  /// 759-2：配色随机（false = 模板原配色默认）。
  final bool randomPalette;

  factory CoverStudioDraft.fromJson(Map<String, dynamic> json) =>
      CoverStudioDraft(
        templateId: (json['templateId'] as String?) ?? 'stacked-cards',
        primaryTitle: (json['primaryTitle'] as String?) ?? '',
        secondaryTitle: (json['secondaryTitle'] as String?) ?? '',
        backgroundSeed: (json['backgroundSeed'] as num?)?.toInt() ?? 0,
        followTheme: json['followTheme'] == true,
        randomPalette: json['randomPalette'] == true,
      );

  Map<String, dynamic> toJson() => {
        'templateId': templateId,
        'primaryTitle': primaryTitle,
        'secondaryTitle': secondaryTitle,
        'backgroundSeed': backgroundSeed,
        'followTheme': followTheme,
        'randomPalette': randomPalette,
      };
}

class CoverStudioDrafts {
  CoverStudioDrafts._();

  static const String fileName = 'cover_studio_drafts.json';

  static String? _filePathOverride;

  /// 测试注入文件路径。
  static void setFileForTest(String path) => _filePathOverride = path;

  static Future<File> _resolveFile() async {
    final override = _filePathOverride;
    if (override != null) return File(override);
    final base = await getApplicationSupportDirectory();
    return File('${base.path}${Platform.pathSeparator}$fileName');
  }

  static String keyFor(String serverId, String libId) => '$serverId|$libId';

  static Future<Map<String, dynamic>> _readAll() async {
    try {
      final file = await _resolveFile();
      if (!await file.exists()) return {};
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  static Future<CoverStudioDraft?> load(String key) async {
    final all = await _readAll();
    final entry = all[key];
    if (entry is! Map<String, dynamic>) return null;
    return CoverStudioDraft.fromJson(entry);
  }

  static Future<void> save(String key, CoverStudioDraft draft) async {
    // best-effort：草稿保存失败不阻塞「设为封面」主流程（752）。
    try {
      final all = await _readAll();
      all[key] = draft.toJson();
      final file = await _resolveFile();
      await file.writeAsString(jsonEncode(all), flush: true);
    } catch (_) {}
  }
}
