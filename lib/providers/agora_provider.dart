import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:himi_syncwatch/models/agora_config_model.dart';
import 'package:himi_syncwatch/services/himi_secure_storage.dart';

const _storageKey = 'himi_agora_config';

final agoraConfigProvider =
    StateNotifierProvider<AgoraConfigNotifier, AgoraConfigModel?>(
  (ref) => AgoraConfigNotifier(),
);

class AgoraConfigNotifier extends StateNotifier<AgoraConfigModel?> {
  AgoraConfigNotifier({FlutterSecureStorage? storage})
      // 713（G2）：机密留 secure storage，读写经门面单飞串行化。
      : _storage = storage ?? HimiSecureStorage(),
        super(null);

  final FlutterSecureStorage _storage;

  /// 697：当前配置快照（备份导出用；`state` 是 protected 成员，
  /// 外部无法直接读）。
  AgoraConfigModel? get snapshot => state;

  Future<void> load() async {
    final raw = await _storage.read(key: _storageKey);
    if (raw != null) {
      try {
        state = AgoraConfigModel.fromJson(jsonDecode(raw));
      } catch (_) {}
    }
  }

  Future<void> save(AgoraConfigModel config) async {
    state = config;
    await _storage.write(key: _storageKey, value: jsonEncode(config.toJson()));
  }

  Future<void> clear() async {
    state = null;
    await _storage.delete(key: _storageKey);
  }
}
