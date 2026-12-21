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
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:himi_syncwatch/services/emby_user_agent.dart';
import 'package:himi_syncwatch/services/log_service.dart';
import 'package:himi_syncwatch/services/media_auth_headers.dart';
import 'package:himi_syncwatch/services/player/multi_connection_stream.dart';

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

  /// 824：多线程加速代理（仅对开启开关的服务器生效）。
  final MultiConnectionStreamProxy _mcProxy = MultiConnectionStreamProxy();

  /// 824：多线程代理状态（调试面板显示）。
  String get multiConnStatus => _mcProxy.statusSummary();

  /// 826：释放某媒体地址的多线程流（切集/播放结束时调用，关闭 3 条长连接）。
  ///
  /// [url] 传**原始媒体地址**（不是本地代理 URL）——proxylike 用它与
  /// `streamFor` 的 key 对齐。
  void releaseMultiConnection(String url) {
    if (url.isEmpty) return;
    _mcProxy.release(url);
  }

  /// 826：释放全部（退出播放器 / 关闭开关）。
  void releaseAllMultiConnections() => _mcProxy.releaseAll();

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
      } else if (path == '/stream') {
        await _proxyStream(req);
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

  /// 824：多线程加速代理——把播放器的 Range 请求拆成 16MB 切片并发拉取，
  /// 逐步回填给播放器（起播只等第一片）。
  ///
  /// 【请求形态】`/stream?u=<encoded URL>&t=<token>&blockMb=<int>`
  /// - `u`：原始媒体地址（可能 302 到云盘直链，代理内部跟随）；
  /// - `t`：鉴权 token（代理注入 `X-Emby-Token` 头）；
  /// - `blockMb`：块大小（128 或 256，来自服务器设置）。
  ///
  /// 【响应】
  /// - 带 `Range` 头（含 `bytes=0-` 开放式）→ `206 Partial Content`；
  /// - 无 `Range` → `200 OK` 全量流式。
  ///
  /// 【403 降级】上游返回 403 时立即关闭该流（`degradedByRatelimit`），
  /// 播放器下次请求会拿到 502 → 回调方回退直连。
  Future<void> _proxyStream(HttpRequest req) async {
    final target = req.uri.queryParameters['u'] ?? '';
    final uri = Uri.tryParse(target);
    if (target.isEmpty || uri == null || !uri.hasScheme) {
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
      return;
    }
    final token = req.uri.queryParameters['t'] ?? tokenFor(uri) ?? '';

    // 解析播放器的 Range 请求。
    final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
    int start = 0;
    int? length;
    if (rangeHeader != null) {
      final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(rangeHeader);
      if (m != null) {
        start = int.tryParse(m.group(1) ?? '0') ?? 0;
        final endStr = m.group(2);
        if (endStr != null && endStr.isNotEmpty) {
          final end = int.tryParse(endStr);
          if (end != null && end >= start) length = end - start + 1;
        }
      }
    }

    // Bug 3 修复：key 只用 URL（不含块偏移），seek 到不同块时复用同一
    // 流实例，已缓存切片不丢失、旧流不泄漏。
    final key = target;
    final stream = _mcProxy.streamFor(
      key,
      url: target,
      headers: {
        if (token.isNotEmpty) 'X-Emby-Token': token,
        'User-Agent': resolveEmbyUserAgent(null),
      },
    );

    // 播放器关闭连接时释放（避免泄漏）。
    //
    // 【Bug A 加固】`req.response.done` 在播放器 seek 中断请求时会带 error
    // （连接重置/内容长度不符），`whenComplete` 会原样冒泡；下方 `await subscription`
    // 若不吞掉它就成了未捕获 zone error → FATAL → 闪退。故用 `onError` 吞掉。
    final subscription = req.response.done.then((_) {}, onError: (_) {});

    try {
      // 【起播提速】先启动首块下载（A 拉当前块 + B 预取 + C 保活），从读点下载；
      // total 由块响应带回填（`totalReady`），免单独探测 RTT。
      final sw = Stopwatch()..start();
      unawaited(stream.startAt(start));
      final total = await stream.totalReady();
      final probeMs = sw.elapsedMilliseconds;
      if (stream.degradedByRatelimit) {
        // 403 风控：立即降级，回 502 让播放器知道连接被拒。
        req.response.statusCode = HttpStatus.badGateway;
        await req.response.close();
        return;
      }

      if (total != null && start >= total) {
        req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        req.response.headers
            .set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        await req.response.close();
        return;
      }

      // 计算本次响应的字节数。
      //
      // 【826 关键】开放式请求（`bytes=X-`，length == null）**不能**按
      // 剩余全长返回——那会让一个请求持续拉 1.8GB、占满全部连接，播放器
      // 再也拿不到数据（这正是「播不了/卡住」的直接原因）。
      // 限长 32MB（2 片）后，播放器读完会按标准 Range 语义再发新请求。
      const int maxOpenEndedBytes = 32 * 1024 * 1024;
      final computed = length ??
          (total != null
              ? math.min(maxOpenEndedBytes, total - start)
              : maxOpenEndedBytes);
      final respLength = computed;

      final isRange = rangeHeader != null;
      req.response.statusCode =
          isRange ? HttpStatus.partialContent : HttpStatus.ok;
      // 206 必带 Content-Range（total 未知用 `*`）——播放器据此算总长/时长。
      // 【Bug A 修复】不设 Content-Length，改用 chunked 传输：本代理是流式吐出，
      // 无法保证精确字节数；一旦上游中途失败提前收尾，固定 Content-Length 会让
      // Dart 抛「No content even though contentLength…」的 FATAL 异常 → app 崩溃。
      // chunked 下提前收尾是干净关闭，播放器最多重试该 Range，绝不闪退。
      if (isRange) {
        final rangeEnd = start + (respLength > 0 ? respLength - 1 : 0);
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$rangeEnd/${total ?? '*'}',
        );
      }
      // Bug 4：透传上游 Content-Type（不再硬编码 mkv）。
      req.response.headers.contentType = ContentType.parse(
        stream.upstreamContentType ?? 'application/octet-stream',
      );
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');

      // 客户端断开信号（Future.race 让「播放器关连接」能立刻停止拉取）。
      final gone = Completer<void>();
      req.response.done.whenComplete(() {
        if (!gone.isCompleted) gone.complete();
      });

      // 流式吐出：数据一到就吐（零拷贝子片）。
      // 【起播提速】首片立即 flush（容器头部秒到播放器）；之后累计 512KB 才 flush。
      final readLen = respLength > 0 ? respLength : 1 << 62;
      var wroteAny = false;
      var firstFlushed = false;
      var sinceFlush = 0;
      var firstByteMs = -1;
      var totalWritten = 0;
      final iter = StreamIterator(stream.streamRange(start, readLen));
      try {
        while (await Future.any([iter.moveNext(), gone.future.then((_) => false)])) {
          if (gone.isCompleted) break;
          final chunk = iter.current;
          if (chunk.isEmpty) continue;
          if (firstByteMs < 0) firstByteMs = sw.elapsedMilliseconds;
          req.response.add(chunk);
          wroteAny = true;
          totalWritten += chunk.length;
          sinceFlush += chunk.length;
          if (!firstFlushed || sinceFlush >= 512 * 1024) {
            await req.response.flush();
            firstFlushed = true;
            sinceFlush = 0;
          }
        }
        if (wroteAny && sinceFlush > 0) await req.response.flush();
      } finally {
        await iter.cancel();
        // 827：播放器断开后立即停掉上游拉取（避免「客户端已断仍在拉」，
        // 那是短命取流、易被 CDN 判异常的直接来源）。
        await stream.pauseFetching();
      }
      // 【诊断打点】起播/续播各阶段耗时——定位是探测/块首字节/CDN 爬速哪段慢。
      LogService().log(
        'MultiConn',
        '${start > 0 ? "续播/seek" : "起播"} start=$start '
        'totalReady=${probeMs}ms 首字节=${firstByteMs}ms '
        '总写=${(totalWritten / 1024 / 1024).round()}MB '
        '总耗=${sw.elapsedMilliseconds}ms',
      );
      // Bug 1：一个字节都没写出来 = 拉取失败，回 502 而非空响应让播放器挂死。
      if (!wroteAny && respLength != 0) {
        try {
          req.response.statusCode = HttpStatus.badGateway;
          await req.response.close();
        } catch (_) {}
        return;
      }
    } catch (e) {
      // Bug 1：streamRange 失败（StateError）也回 502，播放器立即报错。
      try {
        req.response.statusCode = HttpStatus.badGateway;
        await req.response.close();
      } catch (_) {}
      return;
    }
    try {
      await req.response.close();
    } catch (_) {}
    await subscription;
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
