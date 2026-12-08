import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 708：主窗口几何记忆（尺寸/位置/最大化）——桌面三端启动恢复、关闭保存。
///
/// 与 [RatingsCacheStore] 同范式的 secure storage 单键 JSON；
/// 任何损坏/异常一律返回 null（不恢复，用系统默认），绝不阻塞启动。
class WindowBoundsStore {
  WindowBoundsStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const String storageKey = 'himi_window_bounds';

  Future<WindowBounds?> load() async {
    try {
      final raw = await _storage.read(key: storageKey);
      if (raw == null) return null;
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

  Future<void> save(WindowBounds b) async {
    try {
      await _storage.write(
        key: storageKey,
        value: jsonEncode({
          'x': b.x.round(),
          'y': b.y.round(),
          'w': b.width.round(),
          'h': b.height.round(),
          'maximized': b.maximized,
        }),
      );
    } catch (_) {
      // 保存失败静默（下次用默认几何）。
    }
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
