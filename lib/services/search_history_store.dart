import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:himi_syncwatch/services/himi_secure_storage.dart';

/// 707：全局搜索历史（本地持久化，不上传）。
///
/// - 单键 JSON（`himi_search_history`）存 `List<String>`；
/// - 上限 10 条，新词**去重置顶**（旧的同名词删掉后插到最前）；
/// - 只记录**防抖后实际发起搜索**的非空词（纯打字/删改不记）；
/// - 损坏 JSON / 存储异常一律容错为空，绝不让搜索页崩。
class SearchHistoryStore {
  SearchHistoryStore({FlutterSecureStorage? storage})
      // 713（G1）：搜索历史非机密 → 普通 JSON 文件。
      : _storage = storage ?? HimiSecureStorage(plainKeys: {storageKey});

  final FlutterSecureStorage _storage;

  static const String storageKey = 'himi_search_history';
  static const int maxEntries = 10;

  List<String> _cache = [];

  /// 已加载的历史（未 load 前为空）。按「最近在前」顺序。
  List<String> get entries => List.unmodifiable(_cache);

  Future<void> load() async {
    final raw = await _storage.read(key: storageKey);
    if (raw == null) {
      _cache = [];
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        _cache = [];
        return;
      }
      _cache = decoded
          .whereType<String>()
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .take(maxEntries)
          .toList();
    } catch (_) {
      _cache = [];
    }
  }

  /// 记录一次搜索：去重置顶、截断上限、落盘。
  Future<void> add(String term) async {
    final q = term.trim();
    if (q.isEmpty) return;
    _cache = [
      q,
      ..._cache.where((e) => e != q),
    ].take(maxEntries).toList();
    await _persist();
  }

  /// 单条删除。
  Future<void> remove(String term) async {
    _cache = _cache.where((e) => e != term).toList();
    await _persist();
  }

  /// 全部清空。
  Future<void> clear() async {
    _cache = [];
    await _persist();
  }

  Future<void> _persist() async {
    try {
      await _storage.write(
        key: storageKey,
        value: jsonEncode(_cache),
      );
    } catch (_) {
      // 存储失败静默：内存态仍生效，不影响本次搜索。
    }
  }
}
