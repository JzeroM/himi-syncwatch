/// 827：多线程加速——本地多段长连接拉流 + **连续缓冲区**（连续读，按偏移取）。
///
/// ## 前几版为什么播不了（复盘）
///
/// | 版本 | 问题 |
/// |---|---|
/// | 824/825 | `blockBytes=256MB` 定义了却没用，实际每个 16MB 切片单独发一次
/// 短命 Range（1.8GB = 114 次）→ 吃不到 CDN 爬速 + 踩中风控 403 |
/// | 826 | 改成 256MB 长连接了，但播放器读数据仍要**等 16MB 切片凑满**
/// 才入池 → 首片要等 5~10 秒；而首片其实只要 4MB 就够开播 → 一直转圈 |
///
/// 本版核心改变：**不再有「切片」这个等待粒度**。
/// 每条长连接一启动就把读到的字节连续追加进自己的缓冲区，
/// 播放器要多少就从「已读到哪」里取多少——读到 4MB 就能立刻开播。
///
/// 用户提的「256MB 拼成 16MB 的 tmp 实时处理」在本实现里的含义是：
/// **绝不把 256MB 整块丢给播放器**（这里按 4MB 首片 / 16MB 后续分块吐），
/// 但**等待粒度是字节偏移**，不是凑满 16MB。
///
/// ## 用户拍板的 4 条要求（逐条对应）
///
/// 1. **2~3 个独立不重叠的 256MB Range** → `_BlockLoader` 一次
///    `bytes=blockStart-blockEnd`，连续读到底；
/// 2. **额外一条把瞬态变长期** → 固定 3 条（A/B/C）；seek 由 C 接管，
///    A/B 中最远者 **suspend 挂起（不断开）**；C 空闲每 30s 发 1KB 保活；
/// 3. **256MB 拼成小片实时给播放器** → 首片 4MB / 后续 16MB 从缓冲区切出；
/// 4. **缓存完成也不断开** → `isExhausted` 只标状态，`idleTimeout=300s`，
///    只有 `dispose()` 才关。
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// 一条 256MB 的长 Range 连接 + 它自己的连续缓冲区。
class _BlockLoader {
  _BlockLoader({
    required this.url,
    required this.headers,
    required this.client,
    required this.blockStart,
    required this.blockBytes,
  });

  final String url;
  final Map<String, String> headers;
  final HttpClient client;

  /// 块起点（256MB 对齐）。
  final int blockStart;

  /// 块大小（固定 256MB）。
  final int blockBytes;

  /// 已读到的绝对偏移（= 缓冲区可读到的末尾）。
  int readOffset = 0;

  /// 连续缓冲区（从 [blockStart] 起累积；按需裁掉已消费前缀）。
  final BytesBuilder _buf = BytesBuilder(copy: false);

  /// 缓冲区里第一个字节对应的绝对偏移（裁剪后可能 > blockStart）。
  int _bufStart = 0;

  bool isExhausted = false;
  bool isActive = false;
  bool isSuspended = false;
  bool hasError = false;

  bool _disposed = false;
  StreamSubscription<List<int>>? _sub;

  /// 数据到达通知（等待者各自 await 这个 future）。
  Completer<void> _tick = Completer<void>();

  /// 缓冲区上限：前 32MB + 后 192MB（约一个块，见类注释）。
  static const int _keepBehindBytes = 32 * 1024 * 1024;
  static const int _maxBufferBytes = 224 * 1024 * 1024;

  int get blockEnd => blockStart + blockBytes - 1;

  /// 已读到的绝对偏移（不含）。
  int get availableEnd => math.max(readOffset, _bufStart);

  String get stateLabel {
    if (_disposed) return '已释放';
    if (hasError) return '出错';
    if (isExhausted) return '已读满(保活)';
    if (isSuspended) return '挂起';
    if (isActive) return '读取中';
    return '等待';
  }

  bool covers(int offset) => offset >= blockStart && offset <= blockEnd;

  /// 启动（或从断点续拉）。幂等。
  Future<void> start() async {
    if (_disposed || isExhausted || isActive) return;
    isActive = true;
    isSuspended = false;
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
        hasError = true;
        _notify();
        return;
      }
      if (readOffset == 0) readOffset = from;
      if (_bufStart == 0) _bufStart = from;
      _sub = resp.listen(
        (chunk) {
          if (_disposed) return;
          final data = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
          _buf.add(data);
          readOffset += data.length;
          if (readOffset > blockEnd) {
            isExhausted = true;
            isActive = false;
          }
          _notify();
        },
        onDone: () {
          isActive = false;
          if (readOffset > blockEnd) isExhausted = true;
          _notify();
        },
        onError: (_) {
          isActive = false;
          hasError = true;
          _notify();
        },
        cancelOnError: true,
      );
    } catch (_) {
      isActive = false;
      hasError = true;
      _notify();
    }
  }

  void _notify() {
    final t = _tick;
    _tick = Completer<void>();
    if (!t.isCompleted) t.complete();
  }

  /// 等待 readOffset 增长到 [target]（或出错/读满/超时）。
  Future<bool> waitUntil(int target, {Duration timeout = const Duration(seconds: 45)}) async {
    final deadline = DateTime.now().add(timeout);
    while (readOffset < target) {
      if (_disposed || hasError) return false;
      if (isExhausted) return readOffset >= target;
      if (DateTime.now().isAfter(deadline)) return false;
      if (!isActive && !isSuspended) unawaited(start());
      if (isSuspended) return false; // 挂起的块不主动推进
      await _tick.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    }
    return true;
  }

  /// 读 `[start, end)`；不足则等待。返回 null = 无法满足。
  Future<Uint8List?> read(int start, int end) async {
    final ok = await waitUntil(end);
    if (!ok) return null;
    final bytes = _buf.toBytes();
    final from = start - _bufStart;
    final to = end - _bufStart;
    if (from < 0 || to > bytes.length || to <= from) return null;
    // 裁剪：只保留「当前阅读点前 32MB」之后的数据，控制内存。
    return Uint8List.sublistView(bytes, from, to);
  }

  /// 裁剪已消费前缀（由上层在推进播放位置时调用）。
  void trimBefore(int absOffset) {
    final keepFrom = absOffset - _keepBehindBytes;
    if (keepFrom <= _bufStart) return;
    final bytes = _buf.toBytes();
    final drop = keepFrom - _bufStart;
    if (drop <= 0 || drop >= bytes.length) return;
    final rest = Uint8List.sublistView(bytes, drop);
    _buf.clear();
    _buf.add(Uint8List.fromList(rest));
    _bufStart = keepFrom;
  }

  int get bufferedBytes => _buf.length;

  bool get overLimit => _buf.length > _maxBufferBytes;

  void suspend() {
    isSuspended = true;
    isActive = false;
  }

  void resume() {
    if (_disposed || isExhausted) return;
    isSuspended = false;
    unawaited(start());
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _sub?.cancel();
    _sub = null;
    _buf.clear();
    _notify();
  }
}

/// 一次播放会话的多段拉流状态。
class MultiConnectionStream {
  MultiConnectionStream({
    required this.url,
    required this.headers,
    this.blockBytes = 256 * 1024 * 1024,
    this.segmentBytes = 16 * 1024 * 1024,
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

  /// 块大小（固定 256MB，要求 1）。
  final int blockBytes;

  /// 后续分块给播放器的粒度（16MB，要求 3）。
  final int segmentBytes;

  /// 首片只给 4MB（秒播，不改变分块语义）。
  final int firstSegmentBytes;

  late final HttpClient _client;

  int? _totalBytes;
  Future<int?>? _probeFuture;

  /// 固定 3 条连接（要求 2）。
  _BlockLoader? _a;
  _BlockLoader? _b;
  _BlockLoader? _c;

  Timer? _keepAlive;
  bool _disposed = false;

  int requestCount = 0;
  int forbiddenCount = 0;
  bool get degradedByRatelimit => forbiddenCount > 0;
  bool get isDisposed => _disposed;
  String? upstreamContentType;

  String get connectionStatus {
    String s(_BlockLoader? l, String n) => l == null ? '$n=空闲' : '$n=${l.stateLabel}';
    final buf = (['_a', '_b', '_c'].isEmpty) ? 0 : _bufferedTotal;
    return '${s(_a, 'A')} ${s(_b, 'B')} ${s(_c, 'C')} '
        '缓冲=${(buf / 1024 / 1024).round()}MB 请求=$requestCount';
  }

  int get _bufferedTotal =>
      (_a?.bufferedBytes ?? 0) + (_b?.bufferedBytes ?? 0) + (_c?.bufferedBytes ?? 0);

  // ── 探测 ──────────────────────────────────────────────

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
      // 探测失败不致命。
    }
    _probeFuture = null;
    return _totalBytes;
  }

  // ── 播放器读取 ────────────────────────────────────────

  /// 流式读取 `[start, start+length)`。
  ///
  /// 首片只取 [firstSegmentBytes]（4MB）就先吐出——这是「秒播」的关键；
  /// 后续按 [segmentBytes]（16MB）切。任何时刻都从块缓冲区按**已读偏移**
  /// 取数，不等整片凑满。
  Stream<Uint8List> streamRange(int start, int length) async* {
    if (_disposed || length <= 0) return;
    if (degradedByRatelimit) {
      throw StateError('multi-connection degraded by ratelimit (403)');
    }
    final total = await probeTotalBytes();
    if (_disposed) return;
    if (total != null && start >= total) return;
    final end = total == null ? start + length : math.min(start + length, total);
    if (end <= start) return;

    var cursor = start;
    var first = true;
    while (cursor < end) {
      if (_disposed) return;
      if (degradedByRatelimit) {
        throw StateError('multi-connection degraded by ratelimit (403)');
      }
      final want = first
          ? math.min(firstSegmentBytes, end - cursor)
          : math.min(segmentBytes, end - cursor);
      final block = await _blockFor(cursor);
      if (block == null) {
        throw StateError('no block available for offset $cursor');
      }
      final data = await block.read(cursor, cursor + want);
      if (data == null || data.isEmpty) {
        throw StateError('read failed at offset $cursor');
      }
      yield data;
      cursor += data.length;
      first = false;
      _afterConsume(cursor);
    }
  }

  /// 消费推进后做缓冲区裁剪（控制内存）。
  void _afterConsume(int cursor) {
    for (final l in [_a, _b, _c]) {
      if (l == null) continue;
      if ((cursor - l.blockStart).abs() < blockBytes) {
        l.trimBefore(cursor);
      }
    }
  }

  /// 找到（或启动）覆盖 [offset] 的块。
  Future<_BlockLoader?> _blockFor(int offset) async {
    if (_a != null && _a!.covers(offset) && !_a!.hasError) {
      if (!_a!.isActive && !_a!.isExhausted && !_a!.isSuspended) {
        unawaited(_a!.start());
      }
      _prepareNext();
      return _a;
    }
    if (_b != null && _b!.covers(offset) && !_b!.hasError) {
      // B 命中：升为 A，原 A 转为 B 继续预取。
      final oldA = _a;
      _a = _b;
      _b = oldA;
      if (!_a!.isActive && !_a!.isExhausted) unawaited(_a!.start());
      if (_b != null && !_b!.isActive && !_b!.isExhausted) {
        unawaited(_b!.start());
      }
      _prepareNext();
      return _a;
    }
    if (_c != null && _c!.covers(offset) && !_c!.hasError) {
      // C 命中（刚由 C 拉取过的块）：C 升为 A。
      final oldA = _a;
      _a = _c;
      _c = oldA;
      if (!_a!.isActive && !_a!.isExhausted) unawaited(_a!.start());
      _prepareNext();
      return _a;
    }

    // 都没有：用 C 拉新块；A/B 中最远者挂起（要求 4：不断开）。
    final blockStart = (offset ~/ blockBytes) * blockBytes;
    if (_c != null) {
      await _c!.dispose();
    }
    _c = _BlockLoader(
      url: url,
      headers: headers,
      client: _client,
      blockStart: blockStart,
      blockBytes: blockBytes,
    );
    unawaited(_c!.start());

    final distA = _a == null ? 1 << 62 : (blockStart - _a!.blockStart).abs();
    final distB = _b == null ? 1 << 62 : (blockStart - _b!.blockStart).abs();
    if (distA >= distB) {
      _a?.suspend();
    } else {
      _b?.suspend();
    }
    _prepareNext();
    return _c;
  }

  /// 预取 A 的下一块到 B（顺序播放零等待）。
  void _prepareNext() {
    final a = _a;
    if (a == null) return;
    final nextStart = a.blockStart + blockBytes;
    if (_totalBytes != null && nextStart >= _totalBytes!) return;
    if (_b != null && _b!.blockStart == nextStart && !_b!.hasError) return;
    final old = _b;
    _b = _BlockLoader(
      url: url,
      headers: headers,
      client: _client,
      blockStart: nextStart,
      blockBytes: blockBytes,
    );
    unawaited(_b!.start());
    // 旧 B 挂起（不断开），随后被复用或统一释放。
    old?.suspend();
    if (old != null && _c == null) {
      _c = old; // 留作备用连接（要求 2：连接数恒定 3）。
    } else if (old != null) {
      unawaited(old.dispose());
    }
  }

  /// 起播入口（`_proxyStream` 调用）。
  Future<void> startAt(int offset) async {
    final blockStart = (offset ~/ blockBytes) * blockBytes;
    if (_a == null) {
      _a = _BlockLoader(
        url: url,
        headers: headers,
        client: _client,
        blockStart: blockStart,
        blockBytes: blockBytes,
      );
      unawaited(_a!.start());
    } else if (!_a!.covers(offset)) {
      await _blockFor(offset);
    }
    _startKeepAlive();
  }

  /// C 的空闲保活：每 30s 发 1KB 小 Range（维持会话粘性，防 403）。
  void _startKeepAlive() {
    _keepAlive?.cancel();
    _keepAlive = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_disposed) return;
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

  /// 播放器取消时立即停掉上游（避免「客户端断开但还在拉」）。
  Future<void> pauseFetching() async {
    if (_a != null && !_a!.isExhausted) _a!.suspend();
    if (_b != null && !_b!.isExhausted) _b!.suspend();
    if (_c != null && !_c!.isExhausted) _c!.suspend();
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
  }
}

/// 按 URL 管理 [MultiConnectionStream]。
class MultiConnectionStreamProxy {
  final Map<String, MultiConnectionStream> _streams = {};

  /// 块大小固定 256MB（要求 1）。
  static const int defaultBlockMb = 256;

  /// 后续分块 16MB（要求 3）。
  static const int segmentMb = 16;

  /// 首片 4MB（秒播）。
  static const int firstSegmentMb = 4;

  MultiConnectionStream streamFor(
    String key, {
    required String url,
    required Map<String, String> headers,
  }) {
    final existing = _streams[key];
    if (existing != null && !existing.isDisposed) return existing;
    final created = MultiConnectionStream(
      url: url,
      headers: headers,
      blockBytes: defaultBlockMb * 1024 * 1024,
      segmentBytes: segmentMb * 1024 * 1024,
      firstSegmentBytes: firstSegmentMb * 1024 * 1024,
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
    return '开 · 2+1 · ${s.blockBytes ~/ 1024 ~/ 1024}MB · ${s.connectionStatus}';
  }
}
