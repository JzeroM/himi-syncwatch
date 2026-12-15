import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 789：首页轮播集持久化——「上次预热好的那组，下次启动直接读盘渲染」。
///
/// 背景：轮播原来要等媒体元数据（网络）加载完才出现，每次启动都慢。
/// 现在启动先读本文件**立即渲染**上次的集合（图片上次已由
/// `CachedNetworkImageProvider` 落盘 → 秒出），媒体加载完成后在后台为
/// **下一次启动**抽新集合、预热写盘并覆盖本文件。
///
/// 文件：应用支持目录 `himi_home_hero.json`（同 `WindowBoundsStore` 模式）。
class HomeHeroCache {
  const HomeHeroCache._();

  static const String fileName = 'himi_home_hero.json';

  /// 缓存格式版本——语义变更（791：Backdrop 分档 4K/FHD/未知 + 年份
  /// 门槛 + 封面兜底）后旧格式直接丢弃。
  static const int schemaVersion = 3;

  /// 测试注入：替换存储目录。
  @visibleForTesting
  static String? dirOverride;

  static Future<File> _file() async {
    final dir =
        dirOverride ?? (await getApplicationSupportDirectory()).path;
    return File('$dir${Platform.pathSeparator}$fileName');
  }

  /// 读取持久化的轮播条目（容错：文件缺失/损坏/结构不符 → 空列表）。
  static Future<List<Map<String, Object?>>> load() async {
    try {
      final f = await _file();
      if (!f.existsSync()) return const [];
      final data = jsonDecode(await f.readAsString());
      if (data is! Map) return const [];
      if ((data['v'] as num?)?.toInt() != schemaVersion) return const [];
      final items = data['items'];
      if (items is! List) return const [];
      return [
        for (final e in items)
          if (e is Map)
            {for (final kv in e.entries) kv.key.toString(): kv.value},
      ];
    } catch (_) {
      return const [];
    }
  }

  /// 覆盖写入（失败静默——缓存只是加速，不影响功能）。
  static Future<void> save(List<Map<String, Object?>> items) async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode({
        'v': schemaVersion,
        'savedAt': DateTime.now().toIso8601String(),
        'items': items,
      }));
    } catch (_) {}
  }
}
