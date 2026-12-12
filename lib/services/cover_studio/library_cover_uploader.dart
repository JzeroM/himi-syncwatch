/// 媒体库封面工作室 · 上传/恢复门面与权限判定。
///
/// 权限（拍板：仅服主/管理员可上传服务器，普通用户只本地）：
/// - Emby：`Policy.IsAdministrator`；
/// - 飞牛：`user/info` → `is_admin`（真机实证 0/1）。
///
/// 管理员默认**不自动上传**——「上传到服务器」独立按钮、确认后手动触发。
/// 761 拍板：**上传只发服务器、不设置本地封面**（成功后清本地覆盖，展示
/// 即服务器封面）；**恢复默认 = 加载服务器现有封面，不重置**（只清本地
/// 覆盖，不再 restoreServer）。
library;

import 'dart:typed_data';

import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/services/media_server_service.dart';

import 'local_library_cover_store.dart';

/// 当前用户特权判定（per 实例缓存——服务实例按服务器构建，天然隔离）。
class CoverPermission {
  CoverPermission(this._service);

  final MediaServerService _service;
  bool? _isAdmin;

  /// 是否管理员/服主（失败按 false 收敛：宁可少给特权）。
  Future<bool> isAdmin() async => _isAdmin ??= await _service.isAdminUser();
}

/// 封面应用门面：本地保存 / 服务端上传 / 双侧恢复。
class LibraryCoverUploader {
  LibraryCoverUploader({
    required this.service,
    required EmbyServerConfig server,
  })  : serverId = server.id,
        permission = CoverPermission(service);

  final MediaServerService service;
  final String serverId;
  final CoverPermission permission;

  /// 仅本机：合成图存本地（显示侧立即生效）。
  Future<void> saveLocal(String libId, Uint8List bytes) =>
      LocalLibraryCoverStore.save(serverId, libId, bytes);

  /// 上传服务器（管理员专用；调用方负责确认框与权限显隐）：
  /// 761 拍板——**只发服务器，不落本地**；成功后清本地覆盖，展示即
  /// 服务器封面（旧语义「同步落本地」废弃）。
  Future<void> uploadToServer(String libId, Uint8List bytes,
      {String contentType = 'image/png'}) async {
    await service.uploadLibraryCover(libId, bytes, contentType: contentType);
    await restoreLocal(libId);
  }

  /// 恢复默认（本机）。
  Future<void> restoreLocal(String libId) =>
      LocalLibraryCoverStore.delete(serverId, libId);

  /// 恢复默认（服务器；管理员）。
  Future<void> restoreServer(String libId) =>
      service.restoreLibraryCover(libId);
}
