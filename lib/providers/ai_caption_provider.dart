import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:himi_syncwatch/services/ai_caption/ai_caption_settings.dart';

/// 700：AI 翻译字幕设置持久化（BYOK Key 走 secure storage，同 agora 模式）。
///
/// 整体存一条 JSON（[AiCaptionSettings.encode]）：总开关/配色/目标语言/
/// BYOK 多配置/术语表。无历史数据时 [AiCaptionSettings.fromJson] 预填
/// B 站 Index 免费接口（零门槛体验）。
const _storageKey = 'himi_ai_caption_settings';

final aiCaptionProvider =
    StateNotifierProvider<AiCaptionSettingsNotifier, AiCaptionSettings>(
  (ref) => AiCaptionSettingsNotifier(),
);

class AiCaptionSettingsNotifier extends StateNotifier<AiCaptionSettings> {
  AiCaptionSettingsNotifier({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(),
        // 全新安装即带 B 站 Index 预填（fromJson({}) 语义）。
        super(AiCaptionSettings.fromJson(const {}));

  final FlutterSecureStorage _storage;

  /// 当前设置快照（备份导出用）。
  AiCaptionSettings get snapshot => state;

  Future<void> load() async {
    try {
      final raw = await _storage.read(key: _storageKey);
      if (raw != null) {
        state = AiCaptionSettings.decode(raw);
      }
    } catch (_) {
      // 单测无平台通道（MissingPluginException）/损坏数据：静默回落
      // 预填默认，绝不冒泡（曾把 4 个播放器生命周期测试炸挂）。
    }
  }

  Future<void> save(AiCaptionSettings settings) async {
    state = settings;
    try {
      await _storage.write(key: _storageKey, value: settings.encode());
    } catch (_) {
      // 无平台通道环境（单测）：内存态已更新，落盘失败不冒泡。
    }
  }

  /// 「AI 实时翻译」总开关（字幕面板行；随时切、持久化默认关）。
  Future<void> setEnabled(bool enabled) =>
      save(state.copyWith(enabled: enabled));

  /// 字幕配色方案 id（[AiCaptionPalette.presets]）。
  Future<void> setPalette(String paletteId) =>
      save(state.copyWith(paletteId: paletteId));

  Future<void> clear() async {
    state = AiCaptionSettings.fromJson(const {});
    try {
      await _storage.delete(key: _storageKey);
    } catch (_) {
      // 无平台通道环境（单测）：忽略落盘失败。
    }
  }
}
