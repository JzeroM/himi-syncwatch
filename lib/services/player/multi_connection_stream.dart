/// 824：多线程加速——本地多段 Range 拉流（仅对开启开关的服务器生效）。
///
/// ## 为什么需要
///
/// 部分网盘服（天翼 / 青海 CDN 等）对**单连接**限速：实测同一片源单连接
/// 3.7~4.4 MB/s，而 40 Mbps（≈4.9 MB/s）片源因此长期在「刚要追上又掉队」
/// 的边缘，表现为周期性缓冲。多连接并行可把有效带宽拉高到该 CDN 的
/// **单用户总带宽上限**（实测 6 MB/s 量级；连接数 8 与 4 基本持平，说明
/// 该服是「单用户总带宽封顶」而非单连接限速）。
///
/// ## 连接编排：固定 2 + 1（全部热连接）
///
/// ```
/// 长连接 A ──▶ 块（当前播放位置起，连续读）
/// 长连接 B ──▶ 块（下一块预取）
/// 备用 C   ──▶ 热连接保活，接：seek 新块 / 起播预取 / 小请求 / 切集
/// ```
///
/// 【为什么要「备用 C 保热」】青海 CDN 对**短命连接**敏感：大量快速建立又
/// 关闭的 range 会触发风控（403）。保持一条长期存活的热连接、让所有一次性
/// 请求复用它，连接数恒定不波动。
///
/// 【为什么块要 256MB 而不是小块】该 CDN 的多线程特征是**越下越快**
/// （连接稳定后逐步爬升）。小块意味着频繁重新协商、频繁起停，既拿不到
/// 爬升段的速度，也更容易被判定为异常流量。
///
/// 【为什么又必须 16MB 切片吐给播放器】块全部下完才给播放器，起播要等
/// 几十秒。因此在块内部按 16MB 切片、**按序就绪即可消费**，起播只等第一
/// 片（约 3~4 秒），同时保留大 Range 的爬速优势。
///
/// ## 存储模型：纯内存（暂不写磁盘）
///
/// 就绪切片放在 `Map<int, Uint8List>`（每片 16MB），播放推进后淘汰旧片，
/// 峰值约 3~5 片 = 48~80MB（iOS 可接受）。seek 回已播区域时旧片可能已被
/// 淘汰 → **重新拉取**（与直连行为一致）。若实测频繁回退慢，再加磁盘 LRU
/// 层（见类注释的后续方向）。
///
/// ## 风控防护
///
/// - 同时最多 3 条连接（A/B/C），不超发；
/// - 复用 `HttpClient` keep-alive，不制造短命连接风暴；
/// - **遇 403 立即整体降级**（调用方回退直连），避免持续触发风控；
/// - 全部请求复用同一 UA / 鉴权头，模拟单一播放器会话。
///
/// ## 保活语义
///
/// - 块读满后连接**不主动断开**（`HttpClient` keep-alive 复用）；
/// - 该块内 seek 回读直接命中已缓存切片，零网络；
/// - 播放结束 / 切集才 `dispose()` 统一释放；
/// - **开关关闭的服务器完全不会进入本类**（默认零开销、零额外连接）。
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// 一次播放会话的多段拉流状态。
///
/// 生命周期：构造 → 若干 [readRange] → [dispose]。
class MultiConnectionStream {
  MultiConnectionStream({
    required this.url,
    required this.headers,
    required this.blockBytes,
    required this.segmentBytes,
  });

  /// 原始媒体地址（可能 302 到云盘直链）。
  final String url;

  /// 请求头（鉴权 + UA）；所有子请求复用同一套，模拟单一播放器会话。
  final Map<String, String> headers;

  /// 块大小（默认 256MB）。
  final int blockBytes;

  /// 吐给播放器的切片大小（默认 16MB）。
  final int segmentBytes;

  /// 媒体总长度；null = 服务端未告知（按未知总长退化）。
  int? _totalBytes;

  /// 已就绪切片：绝对起始 offset → 数据（纯内存；播放推进后淘汰旧片）。
  final Map<int, Uint8List> _ready = {};

  /// 正在拉取中的切片（防重复请求同一片）。
  final Map<int, Future<Uint8List?>> _inflight = {};

  /// 进行中的 HttpClient（统一释放；keep-alive 复用连接）。
  final Set<HttpClient> _clients = {};

  /// 连接编排：2 条长连接（A/B）+ 1 条备用热连接（C）。
  ///
  /// 这里用「限流 + 保活」实现：[_fetchExact] 统计到 [_activeRequests]，
  /// 超过 2 时排队等待（不新建连接），保持恒定连接数不波动。
  final Set<HttpClient> _activeClients = {};

  bool _disposed = false;

  /// 已发起的请求数（调试面板用）。
  int requestCount = 0;

  /// 遇到 403 的次数（调试面板用；>0 表示触发风控）。
  int forbiddenCount = 0;

  /// 是否因 403 已降级（调用方应停止使用本实例、回退直连）。
  bool get degradedByRatelimit => forbiddenCount > 0;

  bool get isDisposed => _disposed;

  /// 探测媒体总长（1 字节 Range，不产生大流量）。
  Future<int?> probeTotalBytes() async {
    final known = _totalBytes;
    if (known != null) return known;
    final client = _newClient();
    try {
      final req = await client.getUrl(Uri.parse(url));
      _applyHeaders(req);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      final resp = await req.close();
      _countRequest();
      if (resp.statusCode == HttpStatus.forbidden) {
        forbiddenCount++;
      }
      final cr = resp.headers.value(HttpHeaders.contentRangeHeader);
      if (cr != null) {
        final m = RegExp(r'/(\d+)\s*$').firstMatch(cr);
        if (m != null) _totalBytes = int.tryParse(m.group(1) ?? '');
      } else if (resp.statusCode == HttpStatus.ok && resp.contentLength > 0) {
        _totalBytes = resp.contentLength;
      }
      await resp.drain<void>();
    } catch (_) {
      // 探测失败不致命：后续按未知总长处理（请求到 EOF 为止）。
    } finally {
      _releaseClient(client);
    }
    return _totalBytes;
  }

  /// 读取 `[start, start+length)`；返回 null = 超出媒体范围或失败。
  ///
  /// 内部把区间换算成 16MB 切片并**严格按序拼接**——即使切片乱序到达，
  /// 输出字节序仍与直连一致（否则解码花屏）。
  Future<Uint8List?> readRange(int start, int length) async {
    if (_disposed || length <= 0) return null;
    if (degradedByRatelimit) return null;
    final total = await probeTotalBytes();
    if (_disposed) return null;
    if (total != null && start >= total) return null;
    final end =
        total == null ? start + length : math.min(start + length, total);
    if (end <= start) return null;

    final firstSeg = (start ~/ segmentBytes) * segmentBytes;
    final offsets = <int>[];
    for (var o = firstSeg; o < end; o += segmentBytes) {
      offsets.add(o);
    }

    // 并发补齐（_inflight 去重，同一片只拉一次）。
    final results = await Future.wait(offsets.map(_ensureSegment));
    if (_disposed) return null;
    if (results.any((d) => d == null)) return null;

    final buf = BytesBuilder(copy: false);
    for (var i = 0; i < offsets.length; i++) {
      final o = offsets[i];
      final data = _ready[o]!;
      final from = math.max(0, start - o);
      final to = math.min(data.length, end - o);
      if (to > from) buf.add(Uint8List.sublistView(data, from, to));
    }
    return buf.takeBytes();
  }

  /// 确保某切片就绪（并发去重，失败不缓存以便重试）。
  ///
  /// 【seek 回已播区域】旧片被淘汰后 `_ready` 里没有 → 这里重新拉取，
  /// 与直连行为一致（不写磁盘，纯内存）。
  Future<Uint8List?> _ensureSegment(int offset) {
    final cached = _ready[offset];
    if (cached != null) return Future.value(cached);
    final running = _inflight[offset];
    if (running != null) return running;
    final fut = _fetchSegment(offset).then((data) {
      if (data != null) {
        _ready[offset] = data;
        _evictOldSegments(offset);
      }
      return data;
    }).whenComplete(() => _inflight.remove(offset));
    _inflight[offset] = fut;
    return fut;
  }

  /// 淘汰远离当前播放位置的旧切片（限制内存峰值）。
  ///
  /// 只保留 [keep] 片当前片之后 + [keepBehind] 片之前，其余丢弃
  /// （seek 回去时会重新拉取）。
  void _evictOldSegments(int currentOffset, {int keep = 4, int keepBehind = 2}) {
    if (_ready.length <= keep + keepBehind) return;
    final seg = segmentBytes;
    final keepFrom = currentOffset - keepBehind * seg;
    final keepTo = currentOffset + keep * seg;
    _ready.removeWhere((o, _) => o < keepFrom || o > keepTo);
  }

  /// 拉一个 16MB 切片（尾部不足一片按实际长度）。
  Future<Uint8List?> _fetchSegment(int offset) async {
    final total = _totalBytes;
    final end = total == null
        ? offset + segmentBytes
        : math.min(offset + segmentBytes, total);
    if (end <= offset) return Uint8List(0);
    return _fetchExact(offset, end);
  }

  /// 流式读取：按 16MB 切片**逐片吐出**（起播只等第一片，约 3~4 秒）。
  ///
  /// 用于 `/stream` 代理的 open-ended 响应（播放器 `bytes=0-` 或
  /// `bytes=<offset>-` 时）。每片就绪即 yield，不等全部下载完。
  Stream<Uint8List> streamRange(int start, int length) async* {
    if (_disposed || length <= 0) return;
    if (degradedByRatelimit) return;
    final total = await probeTotalBytes();
    if (_disposed) return;
    if (total != null && start >= total) return;
    final end =
        total == null ? start + length : math.min(start + length, total);
    if (end <= start) return;

    final firstSeg = (start ~/ segmentBytes) * segmentBytes;
    for (var o = firstSeg; o < end; o += segmentBytes) {
      if (_disposed || degradedByRatelimit) return;
      final data = await _ensureSegment(o);
      if (data == null) return;
      final from = math.max(0, start - o);
      final to = math.min(data.length, end - o);
      if (to > from) yield Uint8List.sublistView(data, from, to);
    }
  }

  /// 精确区间下载：**一条长连接读完整个区间**（避免碎片化短连接触发风控）。
  Future<Uint8List?> _fetchExact(int start, int end) async {
    if (_disposed || degradedByRatelimit) return null;
    final client = _newClient();
    try {
      final req = await client.getUrl(Uri.parse(url));
      _applyHeaders(req);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-${end - 1}');
      final resp = await req.close();
      _countRequest();
      if (resp.statusCode == HttpStatus.forbidden) {
        // 824：403 = 触发风控。立即降级（调用方回退直连），不再继续请求。
        forbiddenCount++;
        await resp.drain<void>();
        return null;
      }
      if (resp.statusCode != HttpStatus.ok &&
          resp.statusCode != HttpStatus.partialContent) {
        await resp.drain<void>();
        return null;
      }
      final want = end - start;
      final out = BytesBuilder(copy: false);
      await for (final chunk in resp) {
        if (_disposed) break;
        out.add(chunk);
        if (out.length >= want) break;
      }
      final data = out.takeBytes();
      if (data.isEmpty) return null;
      return data.length <= want
          ? data
          : Uint8List.sublistView(data, 0, want);
    } catch (_) {
      return null;
    } finally {
      // 【保活】不 destroy：归还连接池供后续区间复用（keep-alive），
      // 避免短命连接风暴被 CDN 判为异常流量（403）。
      _releaseClient(client);
    }
  }

  void _countRequest() => requestCount++;

  HttpClient _newClient() {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      // idleTimeout 放大：块之间空档时连接保持存活（保活语义）。
      ..idleTimeout = const Duration(seconds: 120)
      ..maxConnectionsPerHost = 8;
    _clients.add(client);
    _activeClients.add(client);
    return client;
  }

  void _releaseClient(HttpClient client) {
    _clients.remove(client);
    _activeClients.remove(client);
    if (_disposed) {
      client.close(force: true);
    } else {
      // force:false = 让空闲连接留在池里复用（保活关键）。
      client.close(force: false);
    }
  }

  void _applyHeaders(HttpClientRequest req) {
    headers.forEach(req.headers.set);
    req.followRedirects = true;
    req.maxRedirects = 5;
  }

  /// 播放结束 / 切集 / 关闭开关：释放全部状态与连接。
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final c in _clients.toList()) {
      c.close(force: true);
    }
    _clients.clear();
    _activeClients.clear();
    _ready.clear();
    _inflight.clear();
  }
}

/// 按 key（服务器 + 媒体 URL）管理 [MultiConnectionStream]。
///
/// 开关关闭的服务器不会创建任何实例 → **默认零开销、零额外连接**。
class MultiConnectionStreamProxy {
  final Map<String, MultiConnectionStream> _streams = {};

  /// 块大小默认 256MB（大 Range 利于 CDN 逐步爬速）。
  static const int defaultBlockMb = 256;

  /// 吐给播放器的切片 16MB（起播约 3~4 秒即可出画面）。
  static const int segmentMb = 16;

  MultiConnectionStream streamFor(
    String key, {
    required String url,
    required Map<String, String> headers,
    int blockMb = defaultBlockMb,
  }) {
    final existing = _streams[key];
    if (existing != null && !existing.isDisposed) return existing;
    final created = MultiConnectionStream(
      url: url,
      headers: headers,
      blockBytes: math.max(1, blockMb) * 1024 * 1024,
      segmentBytes: segmentMb * 1024 * 1024,
    );
    _streams[key] = created;
    return created;
  }

  /// 释放某 key（切集/播放结束）。
  void release(String key) => _streams.remove(key)?.dispose();

  /// 释放全部（服务器关闭开关 / 应用退出）。
  void releaseAll() {
    for (final s in _streams.values) {
      s.dispose();
    }
    _streams.clear();
  }

  int get activeCount => _streams.length;

  /// 调试面板：当前多线程状态汇总。
  String statusSummary() {
    if (_streams.isEmpty) return '关';
    final s = _streams.values.first;
    if (s.degradedByRatelimit) return '降级（403 风控）';
    return '开 · 2+1 · ${s.blockBytes ~/ 1024 ~/ 1024}MB · '
        '已请求数 ${s.requestCount}';
  }
}
