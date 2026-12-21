/// 827+：多线程加速——本地多段长连接拉流 + **免拷贝连续缓冲区**。
///
/// ## 前几版为什么播不了（复盘）
///
/// | 版本 | 问题 |
/// |---|---|
/// | 824/825 | `blockBytes=256MB` 定义了却没用，实际每个 16MB 切片单独发一次
/// 短命 Range（1.8GB = 114 次）→ 吃不到 CDN 爬速 + 踩中风控 403 |
/// | 826 | 改成 256MB 长连接了，但播放器读数据仍要**等 16MB 切片凑满**
/// 才入池 → 首片要等 5~10 秒；而首片其实只要 4MB 就够开播 → 一直转圈 |
/// | 827 | 连续缓冲区，按「已读偏移」取数，首片 4MB 即出。但仍有两个真机崩溃：
/// ① 读到被 suspend 的块**立即失败**（mkv 探测尾部会 suspend A 块，回读 22~34MB
/// 就拿不到数据）；② 读取用了 `_buf.toBytes()` **整缓冲区拷贝**（每次搬 224MB）→
/// 卡顿 + GC 抖动 |
///
/// ## 本版（827+）核心
///
/// 1. **免拷贝块链表缓冲**（`_ChunkBuffer`）：数据按到达顺序存成 `Uint8List`
///    片列表，读取只 `sublistView` 切需要的区间，**不整块复制**；
/// 2. **挂起块唤醒**：`waitUntil`/`readAvailable` 遇到 suspend 的块先 `resume()`
///    继续等，不再 `return false` 秒失败；
/// 3. **跨块不越界**：给播放器的每片 `want` 钳到当前块尾，避免跨块时永久等待；
/// 4. **背压**：阅读点前缓存超 192MB 就暂停拉取，达到「前 32MB + 后 192MB
///    = 224MB/块」的内存上限（要求 7）；
/// 5. **出错有界重试**：块出错复位重拉（指数退避），抗弱网抖动。
///
/// ## 用户拍板的 4 条要求（逐条对应）
///
/// 1. **2~3 个独立不重叠的 256MB Range** → `_BlockLoader` 一次
///    `bytes=blockStart-blockEnd`，连续读到底；
/// 2. **额外一条把瞬态变长期** → 固定 3 条（A/B/C）；seek 由 C 接管，
///    A/B 中最远者 **suspend 挂起（暂停拉取、不断开）**；C 空闲每 30s 发 1KB 保活；
/// 3. **256MB 拼成小片实时给播放器** → 首片 4MB / 后续 16MB 从缓冲区切出
///    （零拷贝子片）；
/// 4. **缓存完成也不断开** → `isExhausted` 只标状态，`idleTimeout=300s`，
///    只有 `dispose()` 才关。
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// 免拷贝连续缓冲区：按到达顺序存块，读取零拷贝切片，可裁剪已消费前缀。
///
/// 不变量：`start + buffered == end`，即 `[start, end)` 内字节连续无洞。
class _ChunkBuffer {
  final List<Uint8List> _chunks = <Uint8List>[];

  /// 首片首字节的绝对偏移。
  int _start = 0;

  int get start => _start;

  /// 已缓冲末尾（不含）的绝对偏移。
  int get end => _start + _length;

  int _length = 0;

  int get length => _length;

  bool get isEmpty => _chunks.isEmpty;

  /// 追加一片（[data] 就是上游 chunk，不复制）。
  void add(Uint8List data) {
    if (data.isEmpty) return;
    _chunks.add(data);
    _length += data.length;
  }

  /// 重置到空，并把起点设为 [absStart]。
  void reset(int absStart) {
    _chunks.clear();
    _length = 0;
    _start = absStart;
  }

  /// 取 `[absStart, absEnd)` 的零拷贝子片（跨片则逐片返回 sublistView）。
  List<Uint8List> slice(int absStart, int absEnd) {
    final res = <Uint8List>[];
    if (absEnd <= absStart) return res;
    if (absStart < _start || absEnd > end) return res; // 越界：调用方先保证就绪
    var cursor = _start;
    for (final c in _chunks) {
      final cStart = cursor;
      final cEnd = cursor + c.length;
      cursor = cEnd;
      if (cEnd <= absStart) continue; // 整片在前
      if (cStart >= absEnd) break; // 整片在后
      final from = (absStart > cStart ? absStart : cStart) - cStart;
      final to = (absEnd < cEnd ? absEnd : cEnd) - cStart;
      res.add(Uint8List.sublistView(c, from, to));
    }
    return res;
  }

  /// 裁掉 [absKeepFrom] 之前的字节（只挪索引/切片，不整体复制）。
  void trimBefore(int absKeepFrom) {
    if (absKeepFrom <= _start) return;
    if (absKeepFrom >= end) {
      // 全部裁掉（异常兜底，正常消费不会走到这）。
      _chunks.clear();
      _length = 0;
      _start = absKeepFrom < end ? end : absKeepFrom;
      return;
    }
    while (_chunks.isNotEmpty) {
      final c = _chunks.first;
      final cEnd = _start + c.length;
      if (cEnd <= absKeepFrom) {
        _start = cEnd;
        _length -= c.length;
        _chunks.removeAt(0);
      } else {
        final drop = absKeepFrom - _start;
        if (drop > 0) {
          _chunks[0] = Uint8List.sublistView(c, drop);
          _start = absKeepFrom;
          _length -= drop;
        }
        break;
      }
    }
  }
}

/// 一条 256MB 的长 Range 连接 + 它自己的免拷贝连续缓冲区。
class _BlockLoader {
  _BlockLoader({
    required this.url,
    required this.headers,
    required this.client,
    required int blockStart,
    required this.blockBytes,
    int? readFrom,
    this.onTotal,
  })  : _blockStart = blockStart,
        readOffset = readFrom ?? blockStart;

  final String url;
  final Map<String, String> headers;
  final HttpClient client;

  /// 块起点（256MB 对齐）；`retarget` 可重定向（Opt #3：复用连接）。
  int _blockStart;

  /// 块大小（固定 256MB）。
  final int blockBytes;

  /// 已读到的绝对偏移（= 缓冲区可读到的末尾）。**初始为「读点」**——从读点
  /// 下载（而非块起点），治续播/seek 到块中段要等 `blockStart→X` 全下完的
  /// O(X) 延迟（续播到 400MB 曾要先下 144MB ≈ 48s）。
  int readOffset;

  /// 块响应的 Content-Range 带 total 时回调（起播提速：免单独探测）。
  final void Function(int? total)? onTotal;

  /// 免拷贝连续缓冲区。
  final _ChunkBuffer _buf = _ChunkBuffer();

  /// 消费点（播放器已读到的绝对偏移）——用于裁剪与背压。
  int _consumePoint = 0;

  bool isExhausted = false;
  bool isActive = false;
  bool isSuspended = false;
  bool hasError = false;

  /// 出错次数（Opt #4：退避重试）。
  int errorCount = 0;

  bool _disposed = false;
  bool _throttled = false;
  StreamSubscription<List<int>>? _sub;
  Completer<void> _tick = Completer<void>();

  /// 保留「阅读点前 32MB」之后的数据（要求 7：前 32MB）。
  static const int _keepBehindBytes = 32 * 1024 * 1024;

  /// 阅读点前最多再缓存 192MB（要求 7：后 192MB）；超过即背压暂停拉取。
  static const int _maxAheadBytes = 192 * 1024 * 1024;

  /// 单块缓冲上限 224MB（要求 7：32 + 192）。
  static const int _maxBufferBytes = 224 * 1024 * 1024;

  int get blockStart => _blockStart;

  int get blockEnd => _blockStart + blockBytes - 1;

  /// 缓冲字节数。
  int get bufferedBytes => _buf.length;

  bool get overLimit => _buf.length > _maxBufferBytes;

  String get stateLabel {
    if (_disposed) return '已释放';
    if (hasError) return '出错';
    if (isExhausted) return '已读满(保活)';
    if (isSuspended) return '挂起';
    if (_throttled) return '背压暂停';
    if (isActive) return '读取中';
    return '等待';
  }

  bool covers(int offset) => offset >= _blockStart && offset <= blockEnd;

  /// 启动（或从断点续拉）。幂等；挂起中不启动（避免双连接）。
  Future<void> start() async {
    if (_disposed || isExhausted || isActive || isSuspended) return;
    isActive = true;
    hasError = false;
    final from = readOffset > _blockStart ? readOffset : _blockStart;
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
      if (_disposed) {
        await resp.drain<void>();
        isActive = false;
        return;
      }
      if (resp.statusCode != HttpStatus.ok &&
          resp.statusCode != HttpStatus.partialContent) {
        await resp.drain<void>();
        isActive = false;
        hasError = true;
        errorCount++;
        _notify();
        return;
      }
      // 起播提速：从块响应的 Content-Range 取 total，回填给上层（免单独探测）。
      final cr = resp.headers.value(HttpHeaders.contentRangeHeader);
      if (cr != null) {
        final m = RegExp(r'/(\d+)\s*$').firstMatch(cr);
        if (m != null) onTotal?.call(int.tryParse(m.group(1) ?? ''));
      }
      if (_buf.isEmpty) {
        _buf.reset(from);
        readOffset = from;
      }
      _sub = resp.listen(
        (chunk) {
          if (_disposed) return;
          final data = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
          if (data.isEmpty) return;
          _buf.add(data);
          readOffset += data.length;
          if (readOffset > blockEnd) {
            isExhausted = true;
            isActive = false;
          }
          _applyThrottle();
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
          errorCount++;
          _notify();
        },
        cancelOnError: true,
      );
      _syncSub();
    } catch (_) {
      isActive = false;
      hasError = true;
      errorCount++;
      _notify();
    }
  }

  void _notify() {
    final t = _tick;
    _tick = Completer<void>();
    if (!t.isCompleted) t.complete();
  }

  /// 挂起/背压共同决定底层订阅是否暂停（suspend 真省双流，不断开）。
  void _syncSub() {
    final sub = _sub;
    if (sub == null) return;
    final shouldPause = isSuspended || _throttled;
    if (shouldPause && !sub.isPaused) sub.pause();
    if (!shouldPause && sub.isPaused) sub.resume();
  }

  /// 背压：阅读点前缓存超 192MB 暂停拉取，回落后恢复（要求 7）。
  void _applyThrottle() {
    final ahead = readOffset - _consumePoint;
    final want = ahead > _maxAheadBytes;
    if (want != _throttled) {
      _throttled = want;
      _syncSub();
    }
  }

  /// 等待 readOffset 增长到 [target]（或出错/读满/超时）。
  ///
  /// 【Bug B 修复】遇到**挂起**的块先唤醒继续等（不能 `return false` 秒失败），
  /// 否则 mkv 探测尾部 suspend 了 A 块后，回读 22~34MB 拿不到数据 → 崩。
  Future<bool> waitUntil(int target,
      {Duration timeout = const Duration(seconds: 45)}) async {
    final deadline = DateTime.now().add(timeout);
    while (readOffset < target) {
      if (_disposed || hasError) return false;
      if (isExhausted) return readOffset >= target;
      if (DateTime.now().isAfter(deadline)) return false;
      if (isSuspended) {
        // 唤醒：这次读取确实需要它，resume 继续拉。
        resume();
      } else if (_throttled) {
        // 读点超前到背压区之外：放行拉取。
        _throttled = false;
        _syncSub();
        if (!isActive) unawaited(start());
      } else if (!isActive) {
        unawaited(start());
      }
      await _tick.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    }
    return true;
  }

  /// 【828 提速：起播/续播】等到 [start] 之后至少有 1 字节，就返回已就绪区间
  /// `[start, min(readOffset, start+cap))` 的零拷贝子片——**不等 cap 凑满**。
  ///
  /// 数据一到就吐，首字节秒出（起播/续播不再等 4MB/16MB 整片）。这是「起播
  /// 和续播很慢」的根治：旧 `readChunks` 等 `waitUntil(start+cap)` 整片凑满
  /// 才返回，首字节要等 4MB（CDN 爬速 0.55MB/s 时约 7 秒）。
  /// 出错有界重试（复位重拉 + 退避，Opt #4）。
  Future<List<Uint8List>> readAvailable(int start, int cap) async {
    if (_disposed || cap <= 0) return const [];
    for (var attempt = 0; attempt < 3; attempt++) {
      if (_disposed) return const [];
      if (isSuspended) resume();
      if (hasError) {
        if (attempt >= 2) return const [];
        await Future<void>.delayed(Duration(milliseconds: 100 * (1 << attempt)));
        _resetForRetry();
        continue;
      }
      // 回退/空洞：按读点下载后，回退读到缓冲起点之前会留洞 → 从 start 重拉。
      if (start < _buf.start) {
        _refetchFrom(start);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        continue;
      }
      // 只等最小进度（1 字节），不等 cap 凑满——首字节秒出。
      await waitUntil(start + 1);
      final hi = math.min(readOffset, start + cap);
      if (hi > start) {
        final pieces = _buf.slice(start, hi);
        if (pieces.isNotEmpty) return pieces;
      }
      // 没有新数据：真到块尾/EOF 则停，否则退避后重试。
      if (isExhausted) return const [];
      if (attempt < 2) {
        await Future<void>.delayed(Duration(milliseconds: 100 * (1 << attempt)));
      }
    }
    return const [];
  }

  /// 出错复位：清错、从 readOffset 续拉。
  void _resetForRetry() {
    if (_disposed) return;
    hasError = false;
    isSuspended = false;
    isActive = false;
    _throttled = false;
    unawaited(start());
  }

  /// 回退/空洞重拉：从 [absStart] 重新下载（治按读点下载后回退读不到的洞）。
  void _refetchFrom(int absStart) {
    if (_disposed) return;
    _sub?.cancel();
    _sub = null;
    _buf.reset(absStart);
    readOffset = absStart;
    _consumePoint = absStart;
    isExhausted = false;
    isActive = false;
    isSuspended = false;
    hasError = false;
    _throttled = false;
    unawaited(start());
  }

  /// 裁剪已消费前缀（由上层在推进播放位置时调用）。
  void trimBefore(int absOffset) {
    _consumePoint = absOffset > _consumePoint ? absOffset : _consumePoint;
    _buf.trimBefore(absOffset - _keepBehindBytes);
    _applyThrottle(); // 消费推进后解除背压
  }

  void suspend() {
    isSuspended = true;
    isActive = false;
    _syncSub(); // 暂停拉取但不断开（真省双流）
  }

  void resume() {
    if (_disposed || isExhausted) return;
    isSuspended = false;
    if (_sub != null) {
      _throttled = false;
      _syncSub();
      isActive = true;
      _notify();
    } else if (!isActive) {
      unawaited(start());
    }
  }

  /// 重定向到新块（Opt #3：复用连接 + 对象，不 dispose 重建）。
  /// [readFrom] = 读点（从读点下载，治续播 O(X)）；默认从块起点。
  void retarget(int newBlockStart, {int? readFrom}) {
    if (_disposed) return;
    if (newBlockStart == _blockStart && !hasError) return;
    _sub?.cancel();
    _sub = null;
    final rp = readFrom ?? newBlockStart;
    _buf.reset(rp);
    readOffset = rp;
    _consumePoint = rp;
    isExhausted = false;
    isActive = false;
    isSuspended = false;
    hasError = false;
    _throttled = false;
    _blockStart = newBlockStart;
    _notify();
    unawaited(start());
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _sub?.cancel();
    _sub = null;
    _buf.reset(0);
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
  Completer<int?>? _totalCompleter;

  /// 固定 3 条连接（要求 2）。
  _BlockLoader? _a;
  _BlockLoader? _b;
  _BlockLoader? _c;

  Timer? _keepAlive;
  bool _disposed = false;

  int requestCount = 0;
  int forbiddenCount = 0;

  /// Opt #5：容忍一次瞬态 403（`>=2` 才判风控），配合退避。
  bool get degradedByRatelimit => forbiddenCount >= 2;
  bool get isDisposed => _disposed;
  String? upstreamContentType;

  String get connectionStatus {
    String s(_BlockLoader? l, String n) =>
        l == null ? '$n=空闲' : '$n=${l.stateLabel}';
    return '${s(_a, 'A')} ${s(_b, 'B')} ${s(_c, 'C')} '
        '缓冲=${(_bufferedTotal / 1024 / 1024).round()}MB 请求=$requestCount';
  }

  int get _bufferedTotal =>
      (_a?.bufferedBytes ?? 0) +
      (_b?.bufferedBytes ?? 0) +
      (_c?.bufferedBytes ?? 0);

  // ── 探测 ──────────────────────────────────────────────

  Future<int?> probeTotalBytes() {
    final known = _totalBytes;
    if (known != null) return Future.value(known);
    return _probeFuture ??= _doProbe();
  }

  /// 设置 total（块响应或探测回填）。首个来源完成 [totalReady]。
  void _setTotal(int? t) {
    if (t == null || _totalBytes != null) return;
    _totalBytes = t;
    final c = _totalCompleter;
    if (c != null && !c.isCompleted) c.complete(t);
  }

  /// total 就绪即返回（起播提速）：块响应本就带 total，回填后**免单独探测**；
  /// 兜底并发探测，谁先回填谁完成；超时回 null（`Content-Range` 用 `*`）。
  Future<int?> totalReady() {
    if (_totalBytes != null) return Future.value(_totalBytes);
    final c = _totalCompleter ??= Completer<int?>();
    unawaited(probeTotalBytes()); // 兜底探测（并行）
    return c.future
        .timeout(const Duration(seconds: 6), onTimeout: () => _totalBytes);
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
        if (m != null) _setTotal(int.tryParse(m.group(1) ?? ''));
      } else if (resp.statusCode == HttpStatus.ok && resp.contentLength > 0) {
        _setTotal(resp.contentLength);
      }
      await resp.drain<void>();
    } catch (_) {
      // 探测失败不致命。
    }
    _probeFuture = null;
    return _totalBytes;
  }

  // ── 播放器读取 ────────────────────────────────────────

  /// 流式读取 `[start, start+length)`（零拷贝子片，**数据一到就吐**）。
  ///
  /// 【828 提速：起播/续播】首字节秒出——内层循环用 `readAvailable` 逐段吐，
  /// **不等整片（4MB/16MB）凑满**。4MB/16MB 只是软节奏上限（每步最多推进这么多），
  /// 不再是等待阈值。任何时刻都从块缓冲区按**已读偏移**取数；每片 `want` 钳到
  /// 当前块尾，绝不跨块等待。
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
      final block = await _blockFor(cursor);
      if (block == null) {
        throw StateError('no block available for offset $cursor');
      }
      // 跨块钳制：want 不越过块尾（否则 waitUntil 永久等待）。
      final wantRaw = first
          ? math.min(firstSegmentBytes, end - cursor)
          : math.min(segmentBytes, end - cursor);
      final want = math.min(wantRaw, block.blockEnd + 1 - cursor);
      if (want <= 0) {
        throw StateError('block $cursor misaligned');
      }
      final segEnd = cursor + want;
      final segStart = cursor;
      // 内层循环：数据一到就吐，不等 segEnd 凑满（起播/续播秒出）。
      while (cursor < segEnd) {
        final pieces = await block.readAvailable(cursor, segEnd - cursor);
        if (pieces.isEmpty) {
          // 读不到新数据：出错则报，否则（EOF/边界）跳出本段。
          if (block.hasError) {
            throw StateError('read failed at offset $cursor');
          }
          break;
        }
        for (final p in pieces) {
          if (p.isEmpty) continue;
          yield p;
          cursor += p.length;
        }
        _afterConsume(cursor);
      }
      if (cursor == segStart) {
        throw StateError('read failed at offset $cursor'); // 完全没推进
      }
      first = false;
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

  /// 找到（或复用/启动）覆盖 [offset] 的块。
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

    // 都没有：用 C 拉新块（从读点 offset 下载，治续播 O(X)）；A/B 中最远者挂起。
    final blockStart = (offset ~/ blockBytes) * blockBytes;
    if (_c != null) {
      // Opt #3：retarget 复用 C 的连接 + 对象，不 dispose 重建。
      _c!.retarget(blockStart, readFrom: offset);
    } else {
      _c = _BlockLoader(
        url: url,
        headers: headers,
        client: _client,
        blockStart: blockStart,
        blockBytes: blockBytes,
        readFrom: offset,
        onTotal: _setTotal,
      );
      unawaited(_c!.start());
    }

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
    if (_b != null) {
      // Opt #3：复用 B 重定向到下一块（预取从块起点）。
      _b!.retarget(nextStart);
    } else {
      _b = _BlockLoader(
        url: url,
        headers: headers,
        client: _client,
        blockStart: nextStart,
        blockBytes: blockBytes,
        onTotal: _setTotal,
      );
      unawaited(_b!.start());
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
        readFrom: offset,
        onTotal: _setTotal,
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
