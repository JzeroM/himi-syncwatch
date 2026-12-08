import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 708：主窗口几何记忆（尺寸/位置/最大化）——桌面三端启动恢复、关闭保存。
///
/// 711（关闭崩溃根治）：从 secure storage 换**普通 JSON 文件**——
/// - 真机 1000 崩溃（flutter_windows.dll 0xc0000005，固定偏移）发生在
///   关闭时 `onWindowClose` 异步链（getBounds 通道 + secure storage 写）
///   与引擎拆除赛跑，应答打到已释放引擎上；
/// - 关闭崩溃还会打断 secure storage 写盘 → `flutter_secure_storage.dat`
///   损坏 → 下次启动解密失败进恶性循环（真机 160552 日志实证）。
/// 几何数据非机密，普通文件 + 同步原子写即可，且损坏天然容错（返回 null）。
///
/// 写入为**同步原子写**（临时文件 + rename）：关闭链上零 await、零通道，
/// 绝不与引擎拆除竞态。
class WindowBoundsStore {
  WindowBoundsStore({File? file, Future<String> Function()? dirPath}) :
      _fileOverride = file,
      _dirPath = dirPath;

  /// 711：改文件后不再有 secure storage key；保留旧常量做一次性迁移读。
  static const String storageKey = 'himi_window_bounds';
  static const String fileName = 'himi_window_bounds.json';

  final File? _fileOverride;
  final Future<String> Function()? _dirPath;

  /// 旧 secure storage 读出的 JSON（迁移用，可注入测试）。
  static Future<String?> Function(String key)? legacyRead;

  Future<File> _resolveFile() async {
    final override = _fileOverride;
    if (override != null) return override;
    final dirPath = _dirPath != null
        ? await _dirPath()
        : (await getApplicationSupportDirectory()).path;
    return File('$dirPath${Platform.pathSeparator}$fileName');
  }

  Future<WindowBounds?> load() async {
    try {
      final file = await _resolveFile();
      _cachedFile = file;
      if (await file.exists()) {
        final raw = await file.readAsString();
        final b = _decode(raw);
        if (b != null) return b;
      }
      // 711：一次性迁移——旧 secure storage 里有值则转存文件（读失败静默）。
      final legacy = await _readLegacy();
      if (legacy != null) {
        final b = _decode(legacy);
        if (b != null) {
          await save(b);
          return b;
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _readLegacy() async {
    try {
      final read = legacyRead;
      return read == null ? null : await read(storageKey);
    } catch (_) {
      return null;
    }
  }

  WindowBounds? _decode(String raw) {
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final w = (map['w'] as num?)?.toDouble() ?? 0;
      final h = (map['h'] as num?)?.toDouble() ?? 0;
      // 尺寸非法（小于最小尺寸）→ 不恢复。
      if (w < 960 || h < 600) return null;
      return WindowBounds(
        x: (map['x'] as num?)?.toDouble() ?? 0,
        y: (map['y'] as num?)?.toDouble() ?? 0,
        width: w,
        height: h,
        maximized: map['maximized'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  /// 异步保存（移动/缩放事件节流调用，可 await）。
  Future<void> save(WindowBounds b) async {
    try {
      _cachedFile ??= await _resolveFile();
      saveSync(b);
    } catch (_) {
      // 保存失败静默（下次用默认几何）。
    }
  }

  /// 711：**同步原子写**——关闭链专用，零 await/零通道，绝不与引擎拆除竞态。
  ///
  /// 临时文件 + rename 原子替换：写一半被杀也只损失本次几何，
  /// 不会留半截 JSON（半截 JSON 下次 load 返回 null 容错）。
  void saveSync(WindowBounds b) {
    try {
      final file = _fileOverride;
      if (file != null) {
        _atomicWrite(file, b);
        return;
      }
      // 无 override 时路径解析是异步的（path_provider）——关闭链上不能
      // await，用「最后一次 load 解析出的缓存路径」；没缓存则跳过本次保存
      //（首次启动未拖动窗口就关闭的场景，无损失）。
      final cached = _cachedFile;
      if (cached == null) return;
      _atomicWrite(cached, b);
    } catch (_) {}
  }

  void _atomicWrite(File target, WindowBounds b) {
    final json = jsonEncode({
      'x': b.x.round(),
      'y': b.y.round(),
      'w': b.width.round(),
      'h': b.height.round(),
      'maximized': b.maximized,
    });
    final tmp = File('${target.path}.tmp');
    tmp.writeAsStringSync(json);
    tmp.renameSync(target.path);
  }

  /// 路径缓存（load/save 时解析一次；static——启动恢复与关闭监听用不同
  /// 实例，缓存须跨实例共享，否则关闭时 saveSync 拿不到路径）。
  static File? _cachedFile;

  /// 供 load 建立缓存；启动链调用一次即可。
  Future<void> prepare() async {
    try {
      _cachedFile = await _resolveFile();
    } catch (_) {}
  }
}

class WindowBounds {
  const WindowBounds({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.maximized = false,
  });

  final double x;
  final double y;
  final double width;
  final double height;
  final bool maximized;

  @override
  String toString() =>
      'WindowBounds($x,$y ${width}x$height max=$maximized)';
}
