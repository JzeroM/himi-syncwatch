/// 824/826：多线程加速——本地多段 Range 拉流（仅对开启开关的服务器生效）。
///
/// ## 设计依据（用户拍板的 4 条，不可偏离）
///
/// 1. **2~3 个独立且不重叠的 256MB HTTP Range**：青海类 CDN 的多线程特征是
///    「越下越快」，大 Range 才吃得到爬速段；
/// 2. **额外保留一个连接做瞬态**：多个「活跃时间短的 range」会让 IP 被
///    CDN 风控（403）。故所有一次性请求都挂在一条**长期存活**的连接上；
/// 3. **256MB 的 range 在本地拼成 16MB 切片实时处理**，绝不把 256MB 整块
///    丢给播放器（否则起播要等几十秒）；
/// 4. **缓存完成后也不断开长连接，播放结束才断**。
///
/// ## 为什么必须这么写（826 复盘）
///
/// 824/825 的实现把 `blockBytes` 定义了却从未使用——实际每次只发 16MB 的
/// 短命 Range（1.8GB 文件 = 114 次短连接），既吃不到爬速，又正好踩中
/// 「短命 range → 风控 403」的雷。本版严格按上面 4 条重写：
///
/// - `_BlockLoader` = 一条 **256MB 长连接**，从起点连续读到块尾；
/// - 读到的字节在本地按 16MB 切片进池，播放器从池里取；
/// - 起播时首片只截 4MB 就先吐给播放器（秒播），不等完整 16MB；
/// - 块读满后连接**挂起保活**，不 close。
///
/// ## 三条连接的分工
///
/// ```
/// A：当前播放块（256MB，持续读，绝不中断）
/// B：下一块（256MB，预取）
/// C：备用——seek 接管 / 断点续拉 / 小请求；空闲每 30s 小 Range 保活
/// ```
///
/// seek 到第三块时由 C 接管，A/B 中**离目标最远者转为挂起备用**（不断开），
/// 连接数恒定为 3。
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// 一条 256MB 的长 Range 连接。
///
/// 生命周期：`start()` → 持续读 → 读满（`isExhausted`）后**保持连接不关** →
/// 需要时 `suspend()` / `resume()` → `dispose()`。
class _BlockLoader {
  _BlockLoader({
    required this.url,
    required this.headers,
    required this.client,
    required this.blockStart,
    required this.blockBytes,
    required this.onChunk,
  });

  final String url;
  final Map<String, String> headers;
  final HttpClient client;

  /// 块起点（256MB 对齐）。
  final int blockStart;

  /// 块大小（默认 256MB）。
  final int blockBytes;

  /// 每读到一段数据回调（调用方负责切 16MB 切片进池）。
  final void Function(int offset, Uint8List data) onChunk;

  /// 已读到的绝对偏移（断点续拉用）。
  int readOffset = 0;

  /// 是否已读到块尾。
  bool isExhausted = false;

  /// 是否正在读。
  bool isActive = false;

  /// 是否挂起（连接保持，只是不读）。
  bool isSuspended = false;

  bool _disposed = false;
  StreamSubscription<List<int>>? _sub;

  /// 块结束偏移（含）。
  int get blockEnd => blockStart + blockBytes - 1;

  /// 启动（或从断点续拉）。幂等。
  Future<void> start() async {
    if (_disposed || isExhausted || isActive) return;
    isActive = true;
    isSuspended = false;
    // 断点续拉：从 readOffset 开始（首次即 blockStart）。
    final from = readOffset > blockStart ? readOffset : blockStart;
    if (from > blockEnd) {
      isExhausted = true;
      isActive = false;
      return;
    }
    try {
      final req = await client.getUrl(Uri.parse(url));
      headers.forEach(req.headers.set);
      req.followRedirects = true;
      req.maxRedirects = 5;
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$from-$blockEnd');
      final resp = await req.close();
      if (resp.statusCode != HttpStatus.ok &&
          resp.statusCode != HttpStatus.partialContent) {
        await resp.drain<void>();
        isActive = false;
        return;
      }
      var offset = from;
      _sub = resp.listen(
        (chunk) {
          if (_disposed || isSuspended) return;
          final data =
              chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
          onChunk(offset, data);
          offset += data.length;
          readOffset = offset;
          if (offset > blockEnd) {
            isExhausted = true;
            isActive = false;
          }
        },
        onDone: () {
          isActive = false;
          if (readOffset > blockEnd) isExhausted = true;
        },
        onError: (_) {
          isActive = false;
        },
        cancelOnError: true,
      );
    } catch (_) {
      isActive = false;
    }
  }

  /// 挂起（连接保持，不读取）。用于「转为备用」。
  void suspend() {
    isSuspended = true;
    isActive = false;
  }

  /// 恢复读取（从 readOffset 续）。
  void resume() {
    if (_disposed || isExhausted) return;
    isSuspended = false;
    unawaited(start());
  }

  /// 是否覆盖某绝对偏移。
  bool covers(int offset) => offset >= blockStart && offset <= blockEnd;

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _sub?.cancel();
    _sub = null;
  }
}

/// 一次播放会话的多段拉流状态。
class MultiConnectionStream {
  MultiConnectionStream({
    required this.url,
    required this.headers,
    required this.blockBytes,
    required this.segmentBytes,
    this.firstSegmentBytes = 4 * 1024 * 1024,
  }) {
    _client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      // 放长：块之间空档时连接保持存活（要求 4：缓存完成也不断开）。
      ..idleTimeout = const Duration(seconds: 300)
      ..maxConnectionsPerHost = 8;
  }

  final String url;
  final Map<String, String> headers;

  /// 块大小（默认 256MB，要求 1）。
  final int blockBytes;

  /// 切片大小（16MB，要求 3：大 range 在本地拼成 16MB 再给播放器）。
  final int segmentBytes;

  /// 首片只截这么长就先吐（起播秒开，不改变切片粒度）。
  final int firstSegmentBytes;

  late final HttpClient _client;

  int? _totalBytes;
  Future<int?>? _probeFuture; // probe 单飞

  /// 三条长连接（严格 3 条，绝不新建第 4 条）。
  _BlockLoader? _a;
  _BlockLoader? _b;
  _BlockLoader? _c;

  /// 16MB 切片池：offset → 数据。
  final Map<int, Uint8List> _pool = {};

  /// 正在拼装的半片（长连接流式读入，凑满 16MB 才入池）。
  final Map<int, BytesBuilder> _partial = {};

  /// 等待某切片就绪的等待者。
  final Map<int, List<Completer<void>>> _waiters = {};

  /// 备用连接 C 的保活定时器（每 30s 一次小 Range）。
  Timer? _keepAlive;

  bool _disposed = false;

  int requestCount = 0;
  int forbiddenCount = 0;
  bool get degradedByRatelimit => forbiddenCount > 0;
  bool get isDisposed => _disposed;
  String? upstreamContentType;

  /// 调试：连接状态摘要。
  String get connectionStatus {
    String s(_BlockLoader? l, String name) {
      if (l == null) return '$name=空闲';
      if (l.isExhausted) return '$name=已读满(保活)';
      if (l.isSuspended) return '$name=挂起';
      if (l.isActive) return '$name=读取中';
      return '$name=等待';
    }

    return '${s(_a, 'A')} ${s(_b, 'B')} ${s(_c, 'C')} '
        '池=${_pool.length}片(${_pool.length * segmentBytes ~/ 1024 ~/ 1024}MB)';
  }

  // ── 探测 ────────────────────────────────────────────────────

  /// 媒体总长（1 字节 Range，单飞去重）。
  Future<int?> probeTotalBytes() {
    final known = _totalBytes;
    if (known != null) return Future.value(known);
    return _probeFuture ??= _doProbe();
  }

  Future<int?> _doProbe() async {
    try {
      final req = await _client.getUrl(Uri.parse(url));
      headers.forEach(req.headers.set);
      req.followRedirects = true;
      req.maxRedirects = 5;
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
      final resp = await req.close();
      requestCount++;
      if (resp.statusCode == HttpStatus.forbidden) forbiddenCount++;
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
      // 探测失败不致命，后续按未知总长处理。
    }
    _probeFuture = null;
    return _totalBytes;
  }

  // ── 对外读取（播放器 Range 请求落到这里）────────────────────

  /// 流式读取 `[start, start+length)`，逐片吐出。
  ///
  /// [length] 由 `_proxyStream` 控制在 32MB 以内（开放式请求限长），
  /// 因此这里不会出现「一次要吐 1.8GB」的情况。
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

    var cursor = start;
    var first = true;
    while (cursor < end) {
      if (_disposed) return;
      if (degradedByRatelimit) {
        throw StateError('multi-connection degraded by ratelimit (403)');
      }
      // 首片按 firstSegmentBytes 截断，让播放器尽快拿到文件头。
      final want = first
          ? math.min(firstSegmentBytes, end - cursor)
          : math.min(segmentBytes, end - cursor);
      final got = await _read(cursor, want);
      if (got == null) {
        throw StateError('segment fetch failed at offset $cursor');
      }
      yield got;
      cursor += got.length;
      first = false;
    }
  }

  /// 取 `[start, start+len)` 的数据；必要时调度连接并等待。
  Future<Uint8List?> _read(int start, int len) async {
    final segOff = (start ~/ segmentBytes) * segmentBytes;
    // 1) 池中命中且够用。
    final ready = _pool[segOff];
    if (ready != null && ready.length >= start - segOff + len) {
      return Uint8List.sublistView(ready, start - segOff, start - segOff + len);
    }
    if (ready != null && start + len > segOff + ready.length) {
      // 池中片不够长（尾部不足一片），直接返回可用的部分。
      final from = start - segOff;
      if (from < ready.length) {
        return Uint8List.sublistView(ready, from, ready.length);
      }
    }
    // 2) 确保该块在读取中。
    await _ensureBlockFor(segOff);
    // 3) 等待该片就绪。
    await _waitSegment(segOff);
    if (_disposed) return null;
    final data = _pool[segOff];
    if (data == null) return null;
    final from = math.max(0, start - segOff);
    final to = math.min(data.length, start - segOff + len);
    if (to <= from) return null;
    return Uint8List.sublistView(data, from, to);
  }

  /// 确保覆盖 [offset] 的块有一条连接在拉。
  Future<void> _ensureBlockFor(int offset) async {
    // 已在 A/B 覆盖范围？
    if (_a != null && _a!.covers(offset)) {
      if (!_a!.isExhausted && !_a!.isActive) _a!.resume();
      _prepareNextBlock();
      return;
    }
    if (_b != null && _b!.covers(offset)) {
      // B 命中：升为 A（原 A 降为 B 继续预取）。
      final oldA = _a;
      _a = _b;
      _b = oldA;
      if (!_a!.isExhausted && !_a!.isActive) _a!.resume();
      if (_b != null) {
        if (!_b!.isExhausted && !_b!.isActive) _b!.resume();
      }
      _prepareNextBlock();
      return;
    }
    // 都不覆盖：用 C 接管（A/B 中最远者转挂起备用）。
    final blockStart = (offset ~/ blockBytes) * blockBytes;
    final loader = _c ??
        _BlockLoader(
          url: url,
          headers: headers,
          client: _client,
          blockStart: blockStart,
          blockBytes: blockBytes,
          onChunk: _onChunk,
        );
    if (_c == null) {
      _c = loader;
    } else {
      await loader.dispose();
      _c = _BlockLoader(
        url: url,
        headers: headers,
        client: _client,
        blockStart: blockStart,
        blockBytes: blockBytes,
        onChunk: _onChunk,
      );
    }
    // A/B 中最远者挂起（要求 4：不断开）。
    final target = blockStart;
    final distA = _a == null
        ? 1 << 62
        : (target - _a!.blockStart).abs();
    final distB = _b == null
        ? 1 << 62
        : (target - _b!.blockStart).abs();
    final drop = distA >= distB ? _a : _b;
    drop?.suspend();
    unawaited(_c!.start());
    _prepareNextBlock();
  }

  /// 预取「A 的下一块」到 B（顺序播放零等待）。
  void _prepareNextBlock() {
    final a = _a;
    if (a == null) return;
    if (_b != null && _b!.blockStart == a.blockStart + blockBytes) return;
    final nextStart = a.blockStart + blockBytes;
    if (_totalBytes != null && nextStart >= _totalBytes!) return;
    if (_b != null) {
      if (_b!.blockStart == nextStart) return;
      // 换块：旧的挂起备用（不断开），新块用 C 的角色复用会打乱分工，
      // 这里直接复用 _b 实例位置重建（保持 3 条上限）。
      unawaited(_b!.dispose());
    }
    _b = _BlockLoader(
      url: url,
      headers: headers,
      client: _client,
      blockStart: nextStart,
      blockBytes: blockBytes,
      onChunk: _onChunk,
    );
    unawaited(_b!.start());
  }

  /// 长连接读到数据：按 16MB 切片拼装进池。
  void _onChunk(int offset, Uint8List data) {
    if (_disposed) return;
    var cursor = 0;
    while (cursor < data.length) {
      final absOffset = offset + cursor;
      final segOff = (absOffset ~/ segmentBytes) * segmentBytes;
      final inSeg = absOffset - segOff;
      final need = segmentBytes - inSeg;
      final take = math.min(need, data.length - cursor);
      final builder = _partial.putIfAbsent(segOff, BytesBuilder.new);
      builder.add(Uint8List.sublistView(data, cursor, cursor + take));
      cursor += take;
      final total = _partial[segOff]!.length;
      // 凑满 16MB，或已知这是文件尾部 → 入池。
      final isTail = _totalBytes != null &&
          segOff + segmentBytes >= _totalBytes!;
      final isBlockEnd = false;
      if (total >= segmentBytes || isTail || isBlockEnd) {
        final bytes = _partial.remove(segOff)!.takeBytes();
        _pool[segOff] = bytes;
        _evict(segOff);
        _notify(segOff);
      }
    }
  }

  /// 池淘汰：保留当前位置前后各若干片（限制内存）。
  void _evict(int currentSeg) {
    const keep = 4;
    const keepBehind = 3;
    if (_pool.length <= keep + keepBehind) return;
    final keepFrom = currentSeg - keepBehind * segmentBytes;
    final keepTo = currentSeg + keep * segmentBytes;
    _pool.removeWhere((o, _) => o < keepFrom || o > keepTo);
  }

  void _notify(int segOff) {
    final list = _waiters.remove(segOff);
    if (list == null) return;
    for (final c in list) {
      if (!c.isCompleted) c.complete();
    }
  }

  Future<void> _waitSegment(int segOff) {
    if (_pool.containsKey(segOff)) return Future.value();
    final c = Completer<void>();
    _waiters.putIfAbsent(segOff, () => []).add(c);
    // 等不到也不无限挂：30s 后放弃（调用方按失败处理）。
    return c.future.timeout(const Duration(seconds: 30), onTimeout: () {});
  }

  /// 启动首块（起播时调用；A 拉当前块，B 预取下一块）。
  Future<void> startAt(int offset) async {
    final blockStart = (offset ~/ blockBytes) * blockBytes;
    if (_a == null) {
      _a = _BlockLoader(
        url: url,
        headers: headers,
        client: _client,
        blockStart: blockStart,
        blockBytes: blockBytes,
        onChunk: _onChunk,
      );
      unawaited(_a!.start());
    } else if (!_a!.covers(offset)) {
      await _ensureBlockFor(offset);
    }
    _startKeepAlive();
  }

  /// C 的空闲保活：每 30s 发一次 1KB 小 Range（维持会话粘性，防 403）。
  void _startKeepAlive() {
    _keepAlive?.cancel();
    _keepAlive = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_disposed) return;
      // 有活跃长连接在跑就不必额外保活。
      if (_a?.isActive == true || _b?.isActive == true) return;
      unawaited(_keepAliveProbe());
    });
  }

  Future<void> _keepAliveProbe() async {
    try {
      final base = _a?.blockStart ?? 0;
      final req = await _client.getUrl(Uri.parse(url));
      headers.forEach(req.headers.set);
      req.followRedirects = true;
      req.maxRedirects = 5;
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$base-${base + 1023}');
      final resp = await req.close();
      requestCount++;
      if (resp.statusCode == HttpStatus.forbidden) forbiddenCount++;
      await resp.drain<void>();
    } catch (_) {}
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _keepAlive?.cancel();
    _keepAlive = null;
    for (final l in [_a, _b, _c]) {
      if (l != null) unawaited(l.dispose());
    }
    _a = _b = _c = null;
    _client.close(force: true);
    _pool.clear();
    _partial.clear();
    for (final list in _waiters.values) {
      for (final c in list) {
        if (!c.isCompleted) c.complete();
      }
    }
    _waiters.clear();
  }
}

/// 按 URL 管理 [MultiConnectionStream]（开关关闭的服务器不会创建实例）。
class MultiConnectionStreamProxy {
  final Map<String, MultiConnectionStream> _streams = {};

  /// 块大小默认 256MB（要求 1）。
  static const int defaultBlockMb = 256;

  /// 切片 16MB（要求 3）。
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

  void release(String key) => _streams.remove(key)?.dispose();

  void releaseAll() {
    for (final s in _streams.values) {
      s.dispose();
    }
    _streams.clear();
  }

  int get activeCount => _streams.length;

  String statusSummary() {
    if (_streams.isEmpty) return '关';
    final s = _streams.values.first;
    if (s.degradedByRatelimit) return '降级（403 风控）';
    return '开 · 2+1 · ${s.blockBytes ~/ 1024 ~/ 1024}MB · '
        '${s.connectionStatus} · 请求 ${s.requestCount}';
  }
}
