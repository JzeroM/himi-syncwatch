import 'fntv/fntv_auth.dart';

/// 700：按取流/字幕/图片 URL 形态生成鉴权头（多服务器类型统一入口）。
///
/// - Emby（默认）：`X-Emby-Token`——历史口径，逐字节保持；
/// - 飞牛影视（URL 含 `/v/api/v1/`）：`Authorization` + `Cookie: mode=relay`
///   ——与 fnmedia 本地代理转发一致；非 `media/range` 端点（字幕/图片等）
///   额外带 `Authx` 签名（含查询串），媒体流**不带** Authx——mpv 对同一
///   流的全部 Range 请求复用同一头，Authx 时间戳会在长播放中过期。
///
/// 空 token 返回空 Map（调用方跳过 setHttpHeaders）。
Map<String, String> mediaAuthHeaders(String url, String token) {
  if (token.isEmpty) return const {};
  if (!url.contains('/v/api/v1/')) {
    return {'X-Emby-Token': token};
  }
  final u = Uri.tryParse(url);
  final path = u == null
      ? ''
      : u.path + (u.hasQuery ? '?${u.query}' : '');
  final isMedia = path.contains('/media/range/');
  return {
    if (!isMedia && path.isNotEmpty) 'Authx': genFnAuthx(path),
    'Authorization': token,
    'Cookie': 'mode=relay',
  };
}
