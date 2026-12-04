/// 700：本机媒体代理（官方 fnproxy 同款思路：**URL 自带通行**）。
///
/// 【为什么】原生图片控件（QML `Image` / Android `ImageView` / ArkTS `Image`）
/// 无法携带鉴权请求头，而飞牛图片鉴权在 `Authorization` 头（实测无头只回
/// 43B JSON 错误信封）——选集面板横卡「有的能显示有的不能」的根因（加载
/// 时序竞态 + 失败响应缓存毒化）。Emby 的解法是海报 URL 拼 `api_key`
/// （端点原生支持），飞牛不吃这套且 Authx 签名含 query → 用本机代理等效：
/// 把「要鉴权的 URL」改写成匿名可取的 `127.0.0.1` 代理地址，代理注入鉴权
/// 头转发。官方第三方实现 fnproxy 的 `GET /image?url=` 即同款设计。
///
/// 端点：
/// - `/img?u=<encoded>` 图片注入鉴权转发（只回图片字节或 404，绝不回
///   JSON 200——防 Qt `QNetworkDiskCache` 把错误信封缓存毒化）；
/// - `/sub?u=<encoded>` 字幕注入鉴权转发；
/// - `/go?h=<host>&m=<mediaGuid>` 云盘直链续签 **302**：过期后播放器重连
///   本端点自动拿新直链（官方 fnproxy 的换链+防风暴语义；302 化 = 直链字节
///   直连 CDN 零转发，4K 无吞吐风险）。本地文件不走此端点。
///
/// 【token 三级解析】URL 主机匹配已注册服务器 → 房间分发 token（观众未配
/// 此 NAS 时用 roomInfo 的 token）→ 最近激活兜底。
///
/// 【线程/生命周期】纯 Dart `HttpServer` 只绑 `127.0.0.1`（对外不可达，
/// token 不泄露）；app 启动即 [start]，幂等。
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:himi_syncwatch/services/emby_user_agent.dart';
import 'package:himi_syncwatch/services/media_auth_headers.dart';

/// 云盘直链续签器：`mediaGuid → 新鲜直链`（null = 本地文件/失败）。
typedef FnRenewDirectLink = Future<String?> Function(String mediaGuid);

class LocalMediaProxy {
  LocalMediaProxy({http.Client? client}) : _client = client ?? http.Client();

  /// 进程内单例（rewriter 无 ref 可用；测试直接构造独立实例）。
  static final LocalMediaProxy instance = LocalMediaProxy();

  final http.Client _client;
  HttpServer? _server;
  Future<void>? _starting;

  /// host（小写）→ (token, 续签器)。
  final Map<String, ({String token, FnRenewDirectLink renew})> _servers = {};

  /// 房间分发 token（观众未配此 NAS 时的鉴权来源）。
  String? _roomToken;

  /// 最近激活服务器 token（兜底）。
  String? _fallbackToken;

  /// `/go` 单飞锁：mediaGuid → 在飞 future（防并发重复换链触发服务端扫描，
  /// 官方 fnproxy 同款）。
  final Map<String, Future<String?>> _renewInflight = {};

  /// 代理根地址（`http://127.0.0.1:<port>`）；未启动返回 null。
  String? get baseUrl {
    final s = _server;
    return s == null ? null : 'http://127.0.0.1:${s.port}';
  }

  bool get isRunning => _server != null;

  /// 启动（幂等）。绑定失败静默（rewriter 回退原始 URL，不阻塞业务）。
  Future<void> start() {
    return _starting ??= _start();
  }

  Future<void> _start() async {
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      unawaited(_serve(server));
    } catch (_) {
      _starting = null; // 允许下次再试
    }
  }

  void stop() {
    _server?.close(force: true);
    _server = null;
    _starting = null;
    _renewInflight.clear();
  }

  /// 注册/刷新飞牛服务器（服务构造与 token 刷新时调）。
  void registerServer(String host, String token, FnRenewDirectLink renew) {
    _servers[host.toLowerCase()] = (token: token, renew: renew);
    _fallbackToken = token;
  }

  /// 房间分发 token（观众链路：roomInfo/syncPlay 到达即入池）。
  void setRoomToken(String token) {
    if (token.isNotEmpty) _roomToken = token;
  }

  /// URL 解析到的 token（三级）。
  String? tokenFor(Uri url) {
    final hit = _servers[url.host.toLowerCase()];
    if (hit != null) return hit.token;
    return _roomToken ?? _fallbackToken;
  }

  // ── URL 改写（原生面板/氛围取色消费端）────────────────────────

  /// 图片 URL → 代理 URL（已代理/空/外部图床非 fnOS 需要鉴权时可原样）。
  String image(String url) => _rewrite('/img', url);

  /// 字幕 URL → 代理 URL。
  String subtitle(String url) => _rewrite('/sub', url);

  /// 云盘续签地址（`/go?h=&m=`）；[host] 为注册过的服务器 host。
  String? renewUrl(String host, String mediaGuid) {
    final base = baseUrl;
    if (base == null) return null;
    return '$base/go?h=${Uri.encodeQueryComponent(host)}'
        '&m=${Uri.encodeQueryComponent(mediaGuid)}';
  }

  String _rewrite(String endpoint, String url) {
    final base = baseUrl;
    if (base == null || url.isEmpty) return url;
    if (url.startsWith(base)) return url; // 已代理
    return '$base$endpoint?u=${Uri.encodeQueryComponent(url)}';
  }

  // ── HTTP 服务 ───────────────────────────────────────────────

  Future<void> _serve(HttpServer server) async {
    await for (final req in server) {
      unawaited(_handle(req));
    }
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (path == '/img' || path == '/sub') {
        await _proxyResource(req);
      } else if (path == '/go') {
        await _renewAndRedirect(req);
      } else {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      }
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.badGateway;
        await req.response.close();
      } catch (_) {}
    }
  }

  /// 图片/字幕：注入鉴权头转发；只回 200 字节或 404（绝不回 JSON 200）。
  Future<void> _proxyResource(HttpRequest req) async {
    final target = req.uri.queryParameters['u'] ?? '';
    final uri = Uri.tryParse(target);
    if (target.isEmpty || uri == null || !uri.hasScheme) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    final token = tokenFor(uri) ?? '';
    final headers = <String, String>{
      ...mediaAuthHeaders(target, token),
      'User-Agent': resolveEmbyUserAgent(null),
    };
    final resp = await _client.get(uri, headers: headers);
    final ok = resp.statusCode == 200 &&
        (resp.headers['content-type'] ?? '').contains('image') ||
        (req.uri.path == '/sub' && resp.statusCode == 200);
    if (!ok) {
      // 失败回 404（非 JSON 200）：QML/Android 缓存不被错误信封毒化。
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    req.response.statusCode = HttpStatus.ok;
    req.response.headers.contentType =
        ContentType.parse(resp.headers['content-type'] ?? 'application/octet-stream');
    req.response.headers.contentLength = resp.bodyBytes.length;
    req.response.add(Uint8List.fromList(resp.bodyBytes));
    await req.response.close();
  }

  /// 云盘续签 302：单飞换链（服务层缓存+过期判定）→ Location 跳转。
  Future<void> _renewAndRedirect(HttpRequest req) async {
    final host = (req.uri.queryParameters['h'] ?? '').toLowerCase();
    final mediaGuid = req.uri.queryParameters['m'] ?? '';
    final entry = _servers[host];
    if (entry == null || mediaGuid.isEmpty) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    var fut = _renewInflight[mediaGuid];
    if (fut == null) {
      fut = entry.renew(mediaGuid);
      _renewInflight[mediaGuid] = fut;
      fut.whenComplete(() => _renewInflight.remove(mediaGuid));
    }
    String? direct;
    try {
      direct = await fut;
    } catch (_) {
      direct = null;
    }
    if (direct == null || direct.isEmpty) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    req.response.statusCode = HttpStatus.movedTemporarily;
    req.response.headers.set(HttpHeaders.locationHeader, direct);
    await req.response.close();
  }
}
