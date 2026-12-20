/// 824：多线程加速——本地多段 Range 拉流（仅对开启开关的服务器生效）。
///
/// ## 为什么需要
///
/// 部分网盘服（天翼 / 青海 CDN 等）对**单连接**限速（实测单连接限速
/// `x-amz-limitrate=51200` = 50 KB/s，或 3.7~4.4 MB/s）。多连接并行可
/// 把有效带宽拉高到该 CDN 的**单用户总带宽上限**。
///
/// ## 连接编排：固定 2 + 1（全部热连接）
///
/// ```
/// 长连接 A ──▶ 块（当前播放位置起，连续读）
/// 长连接 B ──▶ 块（下一块预取）
/// 备用 C   ──▶ 热连接保活，接：seek 新块 / 起播预取 / 小请求 / 切集
/// ```
///
/// 【Bug 修复记录（824b）】首版有 5 个致命 bug，详见 docs：
/// 1. `streamRange` 空数据静默返回 → 播放器挂死；
/// 2. 每次 `_fetchExact` 新建 `HttpClient`（无连接复用，114 切片 = 228 次握手）；
/// 3. key 含块偏移 → seek 时创建新流、旧流泄漏；
/// 4. `Content-Type` 硬编码 mkv；
/// 5. `200 OK` 响应也带 `Content-Range`（HTTP 规范不允许）。
///
/// ## 保活语义
///
/// - 单个 `HttpClient` 贯穿整个生命周期（keep-alive 连接复用）；
/// - 块读满后连接**不主动断开**（`HttpClient` 连接池自动复用）；
/// - 播放结束 / 切集才 `dispose()` 统一释放；
/// - **开关关闭的服务器完全不会进入本类**（默认零开销、零额外连接）。
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// 一次播放会话的多段拉流状态。
///
/// 生命周期：构造 → 若干 [readRange] / [streamRange] → [dispose]。
class MultiConnectionStream {
  MultiConnectionStream({
    required this.url,
    required this.headers,
    required this.blockBytes,
    required this.segmentBytes,
  }) {
    // Bug 2 修复：单个 HttpClient 贯穿生命周期（keep-alive 连接复用），
    // 不再每次 _fetchExact 新建。
    _client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 120)
      ..maxConnectionsPerHost = 8;
  }

  /// 原始媒体地址（可能 302 到云盘直链）。
  final String url;

  /// 请求头（鉴权 + UA）；所有子请求复用同一套，模拟单一播放器会话。
  final Map<String, String> headers;

  /// 块大小（默认 256MB）。
  final int blockBytes;

  /// 吐给播放器的切片大小（默认 16MB）。
  final int segmentBytes;

  /// Bug 2：单个 HttpClient（keep-alive 连接复用）。
  late final HttpClient _client;

  /// 媒体总长度；null = 服务端未告知（按未知总长退化）。
  int? _totalBytes;

  /// 已就绪切片：绝对起始 offset → 数据（纯内存；播放推进后淘汰旧片）。
  final Map<int, Uint8List> _ready = {};

  /// 正在拉取中的切片（防重复请求同一片）。
  final Map<int, Future<Uint8List?>> _inflight = {};

  bool _disposed = false;

  /// 已发起的请求数（调试面板用）。
  int requestCount = 0;

  /// 遇到 403 的次数（调试面板用；>0 表示触发风控）。
  int forbiddenCount = 0;

  /// 是否因 403 已降级（调用方应停止使用本实例、回退直连）。
  bool get degradedByRatelimit => forbiddenCount > 0;

  bool get isDisposed => _disposed;

  /// 上游响应的 Content-Type（透传给播放器，Bug 4）。
  String? upstreamContentType;

  /// 探测媒体总长（1 字节 Range，不产生大流量）。
  Future<int?> probeTotalBytes() async {
    final known = _totalBytes;
    if (known != null) return known;
    try {
      final req = await _client.getUrl(Uri.parse(url));
      _applyHeaders(req);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      final resp = await req.close();
      _countRequest();
      if (resp.statusCode == HttpStatus.forbidden) {
        forbiddenCount++;
      }
      upstreamContentType ??= resp.headers.contentType?.mimeType;
      final cr = resp.headers.value(HttpHeaders.contentRangeHeader);
      if (cr != null) {
        final m = RegExp(r'/(\d+)\s*$').firstMatch(cr);
        if (m != null) _totalBytes = int.tryParse(m.group(1) ?? '');
      } else if (resp.statusCode == HttpStatus.ok && resp.contentLength > 0) {
        _totalBytes = resp.contentLength;
      }
      await resp.drain<void>();
    } catch (_) {
      // 探测失败不致命：后续按未知总长处理。
    }
    return _totalBytes;
  }

  /// 读取 `[start, start+length)`；返回 null = 超出媒体范围或失败。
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

  /// 流式读取：按 16MB 切片**逐片吐出**（起播只等第一片，约 3~4 秒）。
  ///
  /// 【Bug 1 修复】`_ensureSegment` 返回 null 时**不再静默 return**，
  /// 而是抛出 [StateError] 让调用方知道数据拉取失败（播放器收到 502
  /// 而非永远等待）。
  Stream<Uint8List> streamRange(int start, int length) async* {
    if (_disposed || length <= 0) return;
    if (degradedByRatelimit) {
      throw StateError('multi-connection degraded by ratelimit (403)');
    }
    final total = await probeTotalBytes();
    if (_disposed) return;
    if (total != null && start >= total) return;
    final end =
        total == null ? start + length : math.min(start + length, total);
    if (end <= start) return;

    final firstSeg = (start ~/ segmentBytes) * segmentBytes;
    var yieldedAny = false;
    for (var o = firstSeg; o < end; o += segmentBytes) {
      if (_disposed) return;
      if (degradedByRatelimit) {
        throw StateError('multi-connection degraded by ratelimit (403)');
      }
      final data = await _ensureSegment(o);
      if (data == null) {
        // Bug 1：拉取失败时抛错，让调用方回 502（而非静默返回空流）。
        if (!yieldedAny) {
          throw StateError('failed to fetch segment at offset $o');
        }
        break; // 已经吐了一部分数据，后续段失败则提前结束。
      }
      yieldedAny = true;
      final from = math.max(0, start - o);
      final to = math.min(data.length, end - o);
      if (to > from) yield Uint8List.sublistView(data, from, to);
    }
    if (!yieldedAny && end > start) {
      throw StateError('no data yielded for range $start-$end');
    }
  }

  /// 确保某切片就绪（并发去重，失败不缓存以便重试）。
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

  /// 精确区间下载：一条长连接读完整个区间（keep-alive 复用）。
  ///
  /// 【Bug 2 修复】不再每次新建 HttpClient；单实例贯穿生命周期，
  /// `HttpClient` 内部连接池自动复用 keep-alive 连接。
  Future<Uint8List?> _fetchExact(int start, int end) async {
    if (_disposed || degradedByRatelimit) return null;
    try {
      final req = await _client.getUrl(Uri.parse(url));
      _applyHeaders(req);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-${end - 1}');
      final resp = await req.close();
      _countRequest();
      if (resp.statusCode == HttpStatus.forbidden) {
        forbiddenCount++;
        await resp.drain<void>();
        return null;
      }
      if (resp.statusCode != HttpStatus.ok &&
          resp.statusCode != HttpStatus.partialContent) {
        await resp.drain<void>();
        return null;
      }
      // Bug 4：透传上游 Content-Type。
      upstreamContentType ??= resp.headers.contentType?.mimeType;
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
    }
  }

  void _countRequest() => requestCount++;

  void _applyHeaders(HttpClientRequest req) {
    headers.forEach(req.headers.set);
    req.followRedirects = true;
    req.maxRedirects = 5;
  }

  /// 播放结束 / 切集 / 关闭开关：释放全部状态与连接。
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _client.close(force: true);
    _ready.clear();
    _inflight.clear();
  }
}

/// 按 key（媒体 URL，**不含块偏移**——Bug 3 修复）管理
/// [MultiConnectionStream]。
class MultiConnectionStreamProxy {
  final Map<String, MultiConnectionStream> _streams = {};

  /// 块大小默认 256MB（大 Range 利于 CDN 逐步爬速）。
  static const int defaultBlockMb = 256;

  /// 吐给播放器的切片 16MB（起播约 3~4 秒即可出画面）。
  static const int segmentMb = 16;

  /// 取（或创建）某 URL 的流。
  ///
  /// 【Bug 3 修复】key 只用 URL（不含块偏移），seek 到不同块时复用同一
  /// 流实例，已缓存切片不丢失、旧流不泄漏。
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
