import 'dart:io';

import 'package:flutter/services.dart';

/// 700：ASR 模型仓（ReazonSpeech k2 v2 ja-en + tokens 的齐备校验与解析）。
///
/// 供给方式（用户拍板：**随包分发**）：
/// - **安卓**：APK `assets/models/`（构建前 `scripts/fetch_asr_models.py`
///   拉取，不入 git）→ 首次用经 [androidAssetsChannel] 解包到应用支持目录；
/// - **Windows**：exe 旁 `models/`（打包脚本/发布流程拷入）直接使用；
/// - 解包后按 `.ok` 标记幂等复用（Anime4K 解包同款）。
///
/// 模型文件名以仓库实际为准（接入供给时在线核实，勿凭印象写死下载 URL
/// ——mpv 字段名教训同款）。[AsrModelStore] 只认「给定目录 + 显式文件名」。
class AsrModelStore {
  AsrModelStore({required this.dir, this.files = defaultFiles});

  /// 模型目录（已供给好文件的本地目录）。
  final Directory dir;

  /// 所需文件名（transducer int8 三件套 + tokens；可随供给方式调整）。
  final List<String> files;

  /// ReazonSpeech k2 v2 ja-en（sherpa-onnx int8 导出）真实文件名——
  /// 2026-12 经 hf-mirror API 在线核实（勿凭印象改）：
  /// csukuangfj/reazonspeech-k2-v2-ja-en。
  static const String encoderFile = 'encoder-epoch-35-avg-1.int8.onnx';
  static const String decoderFile = 'decoder-epoch-35-avg-1.int8.onnx';
  static const String joinerFile = 'joiner-epoch-35-avg-1.int8.onnx';
  static const String tokensFile = 'tokens.txt';

  static const List<String> defaultFiles = [
    encoderFile,
    decoderFile,
    joinerFile,
    tokensFile,
  ];

  /// 安卓 APK assets 解包通道（Kotlin 侧实现 `copyTo`：assets/models → 目标）。
  static const MethodChannel androidAssetsChannel =
      MethodChannel('himi_asr_models');

  /// 模型齐备（所有文件存在且非空）。
  bool get ready {
    if (!dir.existsSync()) return false;
    for (final name in files) {
      final f = File('${dir.path}${Platform.pathSeparator}$name');
      if (!f.existsSync() || f.lengthSync() == 0) return false;
    }
    return true;
  }

  /// 缺失清单（诊断文案用；齐备则空）。
  List<String> missing() {
    final out = <String>[];
    for (final name in files) {
      final f = File('${dir.path}${Platform.pathSeparator}$name');
      if (!f.existsSync() || f.lengthSync() == 0) out.add(name);
    }
    return out;
  }

  /// 单文件绝对路径。
  String pathOf(String name) =>
      '${dir.path}${Platform.pathSeparator}$name';

  /// 解析就绪的模型目录（[baseDir] = 应用支持目录）：
  /// 1. `<baseDir>/asr_models/`（含 `.ok` 标记）——已解包直接用；
  /// 2. Windows：exe 旁 `models/`（随包分发原位读取）；
  /// 3. 安卓：APK `assets/models/` 解包到 `<baseDir>/asr_models/`。
  /// 全无 → null（听译降级，面板给明确文案）。
  static Future<AsrModelStore?> resolveReady(
    Directory baseDir, {
    bool isAndroid = false,
    bool isWindows = false,
  }) async {
    final unpacked = AsrModelStore(
        dir: Directory('${baseDir.path}${Platform.pathSeparator}asr_models'));
    if (unpacked.ready) return unpacked;

    if (isWindows) {
      final exeDir = File(Platform.resolvedExecutable).parent;
      final beside = AsrModelStore(
          dir: Directory(
              '${exeDir.path}${Platform.pathSeparator}models'));
      if (beside.ready) return beside;
      return null;
    }

    if (isAndroid) {
      // 解包幂等：写完 .ok 标记才算就绪。
      try {
        await androidAssetsChannel.invokeMethod<void>('copyTo',
            <String, Object?>{'target': unpacked.dir.path});
      } catch (_) {
        return null; // assets 未随包（未跑 fetch 脚本的构建）
      }
      return unpacked.ready ? unpacked : null;
    }
    return null;
  }
}
