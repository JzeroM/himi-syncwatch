/// 媒体库封面工作室内置模板（官方 library-cover-studio defaults 原版）。
///
/// 7 套官方模板 JSON vendor 于 `assets/cover_templates/`（MIT，见
/// `third_party/library-cover-studio/NOTICE.md`）——与社区模板完全同构：
/// Fabric 图元 + `textVar` 标题标记，走同一条解析/渲染路径。
library;

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'fabric_template.dart';

class BuiltinCoverTemplates {
  BuiltinCoverTemplates._();

  static Future<List<FabricCoverTemplate>>? _cache;

  /// 7 套内置模板（manifest 顺序；加载一次缓存）。
  static Future<List<FabricCoverTemplate>> load() =>
      _cache ??= _loadUncached();

  static Future<List<FabricCoverTemplate>> _loadUncached() async {
    final manifest = jsonDecode(
        await rootBundle.loadString('assets/cover_templates/manifest.json'));
    final files = [
      for (final f in (manifest['templates'] as List? ?? const []))
        f.toString(),
    ];
    final out = <FabricCoverTemplate>[];
    for (final name in files) {
      final text =
          await rootBundle.loadString('assets/cover_templates/$name');
      final decoded = jsonDecode(text);
      if (decoded is! Map) continue;
      out.add(FabricCoverTemplate.fromJson(Map<String, dynamic>.from(decoded)));
    }
    return out;
  }

  /// 测试注入（跳过 rootBundle）。
  static void overrideForTest(List<FabricCoverTemplate> templates) {
    _cache = Future.value(templates);
  }
}
