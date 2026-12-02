import 'dart:io';

/// 700：ASR 模型仓（ReazonSpeech k2 v2 ja-en + tokens 的齐备校验）。
///
/// 供给方式**可插拔**（集成层决定）：
/// - 随包分发（simul 同款：安卓 `assets/models/` 不压缩 / 桌面资源目录）；
/// - 或首次运行下载到应用支持目录。
///
/// 模型文件名以仓库实际为准（接入供给时在线核实，勿凭印象写死下载 URL
/// ——mpv 字段名教训同款）。[AsrModelStore] 只认「给定目录 + 显式文件名」。
class AsrModelStore {
  AsrModelStore({required this.dir, this.files = defaultFiles});

  /// 模型目录（已供给好文件的本地目录）。
  final Directory dir;

  /// 所需文件名（transducer int8 三件套 + tokens；可随供给方式调整）。
  final List<String> files;

  /// sherpa-onnx transducer 导出的标准文件名（默认值；以实际供给为准）。
  static const List<String> defaultFiles = [
    'encoder.int8.onnx',
    'decoder.int8.onnx',
    'joiner.int8.onnx',
    'tokens.txt',
  ];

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
}
