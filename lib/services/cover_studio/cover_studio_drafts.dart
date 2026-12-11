/// 媒体库封面工作室 · 草稿记忆（每库独立）。
///
/// 每个媒体库记住自己的模板选择、主/副标题、背景 seed 与「跟随主题」，
/// 持久化 key = `serverId|libId`（拍板：各媒体库单独自定义，互不影响）。
/// 非机密数据 → 普通 JSON 文件（同 `WindowBoundsStore` 口径）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 一份封面草稿（含 758 P10 标题微调：字号/偏移/颜色）。
class CoverStudioDraft {
  const CoverStudioDraft({
    this.templateId = 'stacked-cards',
    this.primaryTitle = '',
    this.secondaryTitle = '',
    this.backgroundSeed = 0,
    this.followTheme = false,
    this.primaryFontScale = 1.0,
    this.secondaryFontScale = 1.0,
    this.primaryOffsetX = 0,
    this.primaryOffsetY = 0,
    this.secondaryOffsetX = 0,
    this.secondaryOffsetY = 0,
    this.primaryColor,
    this.secondaryColor,
  });

  final String templateId;
  final String primaryTitle;
  final String secondaryTitle;
  final int backgroundSeed;
  final bool followTheme;

  /// 标题微调：字号倍率（1.0 = 模板原样）。
  final double primaryFontScale;
  final double secondaryFontScale;

  /// 标题微调：画布偏移（0 = 模板原位）。
  final double primaryOffsetX;
  final double primaryOffsetY;
  final double secondaryOffsetX;
  final double secondaryOffsetY;

  /// 标题颜色覆盖（ARGB int；null = 模板原色）。
  final int? primaryColor;
  final int? secondaryColor;

  factory CoverStudioDraft.fromJson(Map<String, dynamic> json) =>
      CoverStudioDraft(
        templateId: (json['templateId'] as String?) ?? 'stacked-cards',
        primaryTitle: (json['primaryTitle'] as String?) ?? '',
        secondaryTitle: (json['secondaryTitle'] as String?) ?? '',
        backgroundSeed: (json['backgroundSeed'] as num?)?.toInt() ?? 0,
        followTheme: json['followTheme'] == true,
        primaryFontScale:
            (json['primaryFontScale'] as num?)?.toDouble() ?? 1.0,
        secondaryFontScale:
            (json['secondaryFontScale'] as num?)?.toDouble() ?? 1.0,
        primaryOffsetX: (json['primaryOffsetX'] as num?)?.toDouble() ?? 0,
        primaryOffsetY: (json['primaryOffsetY'] as num?)?.toDouble() ?? 0,
        secondaryOffsetX:
            (json['secondaryOffsetX'] as num?)?.toDouble() ?? 0,
        secondaryOffsetY:
            (json['secondaryOffsetY'] as num?)?.toDouble() ?? 0,
        primaryColor: (json['primaryColor'] as num?)?.toInt(),
        secondaryColor: (json['secondaryColor'] as num?)?.toInt(),
      );

  Map<String, dynamic> toJson() => {
        'templateId': templateId,
        'primaryTitle': primaryTitle,
        'secondaryTitle': secondaryTitle,
        'backgroundSeed': backgroundSeed,
        'followTheme': followTheme,
        'primaryFontScale': primaryFontScale,
        'secondaryFontScale': secondaryFontScale,
        'primaryOffsetX': primaryOffsetX,
        'primaryOffsetY': primaryOffsetY,
        'secondaryOffsetX': secondaryOffsetX,
        'secondaryOffsetY': secondaryOffsetY,
        if (primaryColor != null) 'primaryColor': primaryColor,
        if (secondaryColor != null) 'secondaryColor': secondaryColor,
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
