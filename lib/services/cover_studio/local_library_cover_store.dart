/// 媒体库封面工作室 · 本地封面覆盖仓库。
///
/// 合成封面先落本机（`<appSupport>/library_covers/<serverId>_<libId>.png`），
/// 显示侧本地文件优先于服务端封面（普通用户的核心体验；管理员上传服务端
/// 后同样落本地，规避服务端图片缓存延迟）。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:path_provider/path_provider.dart';

class LocalLibraryCoverStore {
  LocalLibraryCoverStore._();

  static const String dirName = 'library_covers';

  static String? _dirPath;

  /// 预热目录（启动/进入工作室时调用；幂等）。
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

  static String _fileName(String serverId, String libId) =>
      '${serverId}_$libId.png';

  /// 保存覆盖图（覆盖旧文件）；返回文件绝对路径。
  static Future<String> save(
      String serverId, String libId, Uint8List bytes) async {
    final dirPath = await ensureReady();
    final file = File(
        '$dirPath${Platform.pathSeparator}${_fileName(serverId, libId)}');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  /// 同步解析覆盖图路径；无返回 null。
  static String? resolve(String serverId, String libId) {
    final dirPath = _dirPath;
    if (dirPath == null) return null;
    final file = File(
        '$dirPath${Platform.pathSeparator}${_fileName(serverId, libId)}');
    return file.existsSync() ? file.path : null;
  }

  /// 删除覆盖图（恢复默认）。
  static Future<void> delete(String serverId, String libId) async {
    final dirPath = await ensureReady();
    final file = File(
        '$dirPath${Platform.pathSeparator}${_fileName(serverId, libId)}');
    if (await file.exists()) await file.delete();
  }

  /// 显示侧应用：本地覆盖存在时把 [lib] 的封面收敛为本地单图。
  static LibraryFolder applyTo(LibraryFolder lib, String serverId) {
    final path = resolve(serverId, lib.id);
    if (path == null) return lib;
    return LibraryFolder(
      id: lib.id,
      name: lib.name,
      collectionType: lib.collectionType,
      posterUrl: path,
      posterUrls: [path],
    );
  }
}
