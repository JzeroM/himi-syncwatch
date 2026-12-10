import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 751 P5：本地头像仓库（飞牛影视「上传头像」本地存/本地显示）。
///
/// 飞牛无 Emby 式用户头像上传接口（参考 fntv-electron 亦无），头像改为
/// 本地保存：`<appSupport>/avatars/<serverId>_<ts>.<ext>`，上传即删同
/// 服务器旧文件（一个服务器一张）；[latestFor] 同步读出路径供热更新。
///
/// 目录解析异步（path_provider），[ensureReady] 预热后 [latestFor] 可同步
/// 取值；测试经 [setDirForTest] 注入临时目录。
class LocalAvatarStore {
  LocalAvatarStore._();

  static const String dirName = 'avatars';

  static String? _dirPath;

  /// 预热目录（启动/打开面板时调用；幂等）。
  static Future<String> ensureReady() async {
    final cached = _dirPath;
    if (cached != null) return cached;
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}$dirName');
    if (!await dir.exists()) await dir.create(recursive: true);
    _dirPath = dir.path;
    return dir.path;
  }

  /// 测试注入目录。
  static void setDirForTest(String path) => _dirPath = path;

  /// 保存 [serverId] 的头像（覆盖旧文件）；返回文件绝对路径。
  static Future<String> save(String serverId, List<int> bytes,
      {String ext = 'jpg'}) async {
    final dirPath = await ensureReady();
    final dir = Directory(dirPath);
    // 删旧（一个服务器一张）。
    await for (final f in dir.list()) {
      if (f is File && f.path.split(Platform.pathSeparator).last
          .startsWith('${serverId}_')) {
        try {
          await f.delete();
        } catch (_) {
          // 单文件删除失败不阻塞保存。
        }
      }
    }
    final ts = DateTime.now().millisecondsSinceEpoch;
    final file = File(
        '$dirPath${Platform.pathSeparator}${serverId}_$ts.$ext');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  /// 同步取 [serverId] 最新本地头像路径；无/未初始化返回 null。
  static String? latestFor(String serverId) {
    final dirPath = _dirPath;
    if (dirPath == null) return null;
    try {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) return null;
      String? best;
      for (final f in dir.listSync()) {
        if (f is! File) continue;
        final name = f.path.split(Platform.pathSeparator).last;
        if (!name.startsWith('${serverId}_')) continue;
        if (best == null || name.compareTo(best.split(Platform.pathSeparator).last) > 0) {
          best = f.path;
        }
      }
      return best;
    } catch (_) {
      return null;
    }
  }
}
