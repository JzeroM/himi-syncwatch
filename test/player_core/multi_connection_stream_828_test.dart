import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/local_media_proxy.dart';
import 'package:himi_syncwatch/services/player/multi_connection_stream.dart';

/// 828：真机「有网速播不了 / 一直转圈 / 闪退」的回归守卫。
///
/// 真机日志铁证（himi_logs_30.log）：
/// - `[FATAL] Zone error: HttpException: No content even though contentLength
///   was specified to be greater than 0` × 101 → app 冷启动（闪退）；
/// - `mkv Expected element / Corrupt file` → 转圈、卡住。
///
/// 三条根因，逐条锁定：
/// - **Bug A**：`_proxyStream` 设了固定 `Content-Length`，流式吐不出对应字节时
///   `close()` 抛 FATAL → chunked 化 + 206 必带 `Content-Range`；
/// - **Bug B**：读到被 suspend 的块 `waitUntil` 立即 `return false`（mkv 探测
///   尾部会 suspend A 块，回读拿不到数据）→ 唤醒继续等 + 有界重试 + 跨块钳制；
/// - **Bug A 加固**：`await subscription`（`response.done`）没吞错误，播放器
///   seek 中断请求 → done 带 error → zone FATAL → `onError` 吞掉。

Uint8List _pattern(int n) {
  final b = Uint8List(n);
  for (var i = 0; i < n; i++) {
    b[i] = (i * 31 + (i >> 8) * 7 + 13) % 251;
  }
  return b;
}

/// 假上游：按 Range 吐固定字节图案，可注入中途断流。
class _FakeUpstream {
  _FakeUpstream(this.data);

  final Uint8List data;

  HttpServer? _server;
  final List<String> ranges = [];

  /// 设为某偏移后，起始 ≤ 该偏移的 Range 请求只回一半就关（模拟上游断流）。
  int? failFrom;

  /// 设为 true 后所有 Range 请求回 500（模拟上游故障）。
  bool failAll = false;

  int get port => _server!.port;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handle);
  }

  void _handle(HttpRequest req) {
    final range = req.headers.value(HttpHeaders.rangeHeader) ?? '';
    ranges.add(range);
    var start = 0;
    var end = data.length - 1;
    final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range);
    if (m != null) {
      start = int.parse(m.group(1)!);
      final e = m.group(2);
      if (e != null && e.isNotEmpty) end = int.parse(e);
    }
    if (failAll) {
      req.response.statusCode = HttpStatus.internalServerError;
      req.response.close();
      return;
    }
    if (start >= data.length) {
      req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      req.response.headers
          .set(HttpHeaders.contentRangeHeader, 'bytes */${data.length}');
      req.response.close();
      return;
    }
    end = end.clamp(0, data.length - 1);
    final slice = Uint8List.sublistView(data, start, end + 1);
    final isRange = range.isNotEmpty;
    req.response.statusCode =
        isRange ? HttpStatus.partialContent : HttpStatus.ok;
    req.response.headers
        .set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/${data.length}');
    req.response.contentLength = slice.length;
    if (failFrom != null && start <= failFrom!) {
      // 只发一半就硬关（上游断流）：客户端应能优雅收尾，不崩。
      final cut = slice.length ~/ 2;
      req.response.add(Uint8List.sublistView(slice, 0, cut));
      req.response.close().catchError((_) {});
    } else {
      req.response.add(slice);
      req.response.close().catchError((_) {});
    }
  }

  Future<void> stop() async {
    await _server?.close(force: true);
  }
}

/// 可控上游：用 StreamController 逐块喂响应（测「数据一到就吐，不等整片」）。
class _DripUpstream {
  _DripUpstream(this._body, this.total);

  final Stream<List<int>> _body;
  final int total;
  HttpServer? _server;
  int get port => _server!.port;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen((req) {
      final range = req.headers.value(HttpHeaders.rangeHeader) ?? '';
      if (range == 'bytes=0-0') {
        // 探测请求：回 total。
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers
            .set(HttpHeaders.contentRangeHeader, 'bytes 0-0/$total');
        req.response.close();
        return;
      }
      // 主拉取：把 _body 逐块喂给响应（chunked，不设 contentLength）。
      req.response.statusCode = HttpStatus.partialContent;
      req.response.headers.set(
          HttpHeaders.contentRangeHeader, 'bytes 0-${total - 1}/$total');
      _body.listen(
        req.response.add,
        onDone: req.response.close,
        onError: (_) {
          req.response.close();
        },
      );
    });
  }

  Future<void> stop() async {
    await _server?.close(force: true);
  }
}

void main() {
  final proxySrc =
      File('lib/services/local_media_proxy.dart').readAsStringSync();
  final streamSrc =
      File('lib/services/player/multi_connection_stream.dart').readAsStringSync();

  group('Bug A 框架（治闪退）：chunked，绝不设固定 Content-Length', () {
    test('不再出现 contentLength = respLength', () {
      expect(proxySrc, isNot(contains('req.response.contentLength = respLength')));
    });

    test('206 必带 Content-Range（total 未知用 *）', () {
      expect(proxySrc, contains('contentRangeHeader'));
      expect(proxySrc, contains("total ?? '*'"));
    });

    test('response.done 的错误已吞掉（防 seek 中断冒泡 FATAL）', () {
      expect(proxySrc, contains('req.response.done.then((_) {}, onError: (_) {})'));
    });
  });

  group('Bug B 读取鲁棒（治卡住）', () {
    test('挂起块唤醒继续等，不 return false 秒失败', () {
      expect(streamSrc, contains('resume();'));
      // waitUntil 里不应再有「挂起即失败」的旧逻辑。
      expect(streamSrc, isNot(contains('if (isSuspended) return false')));
    });

    test('读取有界重试（复位重拉 + 退避）', () {
      expect(streamSrc, contains('_resetForRetry'));
      expect(streamSrc, contains('for (var attempt = 0; attempt < 3; attempt++)'));
    });

    test('跨块钳制：want 不越块尾', () {
      expect(streamSrc, contains('block.blockEnd + 1 - cursor'));
    });

    test('loader 复用（retarget），不 dispose 重建', () {
      expect(streamSrc, contains('void retarget('));
      expect(streamSrc, isNot(contains('_c!.dispose()')));
    });

    test('suspend 真省双流（暂停 _sub 不断开）+ 背压 192MB', () {
      expect(streamSrc, contains('_syncSub'));
      expect(streamSrc, contains('_maxAheadBytes = 192 * 1024 * 1024'));
    });
  });

  group('行为：假上游端到端（mpv/Erika/MDK 语义）', () {
    late _FakeUpstream up;
    late LocalMediaProxy proxy;
    late Uint8List data;
    late HttpClient client;

    setUp(() async {
      data = _pattern(6 * 1024 * 1024); // 6MB，跨首片 4MB + 续片
      up = _FakeUpstream(data);
      await up.start();
      proxy = LocalMediaProxy();
      await proxy.start();
      client = HttpClient();
    });

    tearDown(() async {
      client.close(force: true);
      proxy.stop();
      await up.stop();
    });

    Future<HttpClientResponse> fetch(String range) async {
      final target =
          'http://127.0.0.1:${up.port}/file.mkv';
      final streamUrl = '${proxy.baseUrl}/stream'
          '?u=${Uri.encodeQueryComponent(target)}';
      final req = await client.getUrl(Uri.parse(streamUrl));
      if (range.isNotEmpty) req.headers.set(HttpHeaders.rangeHeader, range);
      return req.close();
    }

    test('206 + Content-Range + 无 Content-Length + 数据逐字节正确', () async {
      final resp = await fetch('bytes=0-');
      expect(resp.statusCode, HttpStatus.partialContent);
      // Content-Range 必在。
      expect(resp.headers.value(HttpHeaders.contentRangeHeader), isNotNull);
      // 不设 Content-Length（chunked）——这是「No content…」FATAL 的根因。
      expect(resp.headers.value(HttpHeaders.contentLengthHeader), isNull);
      final body = await consolidate(resp);
      expect(body.length, data.length);
      for (var i = 0; i < body.length; i++) {
        if (body[i] != data[i]) {
          fail('byte $i mismatch: got ${body[i]} want ${data[i]}');
        }
      }
    });

    test('MPV 首探 bytes=0-1 + 开放式 bytes=0-，数据正确', () async {
      final probe = await fetch('bytes=0-1');
      expect(probe.statusCode, HttpStatus.partialContent);
      final pb = await consolidate(probe);
      expect(pb, equals(Uint8List.sublistView(data, 0, 2)));

      final resp = await fetch('bytes=0-');
      final body = await consolidate(resp);
      expect(body, equals(data));
    });

    test('MDK 有界 Range bytes=0-1048575，数据正确', () async {
      final resp = await fetch('bytes=0-1048575');
      expect(resp.statusCode, HttpStatus.partialContent);
      expect(resp.headers.value(HttpHeaders.contentRangeHeader),
          contains('/${data.length}'));
      final body = await consolidate(resp);
      expect(body, equals(Uint8List.sublistView(data, 0, 1048576)));
    });

    test('seek 有界 Range，数据正确', () async {
      final off = 3 * 1024 * 1024;
      final resp = await fetch('bytes=$off-${off + 65535}');
      expect(resp.statusCode, HttpStatus.partialContent);
      final body = await consolidate(resp);
      expect(body,
          equals(Uint8List.sublistView(data, off, off + 65536)));
    });

    test('上游故障（500）→ 干净 502，不挂不崩', () async {
      up.failAll = true;
      // 失败路径：快速返回干净 502（空体），绝不挂死、绝不 FATAL。
      // 注：空 502 带 Content-Length: 0 是正确一致的（0==0 不会崩）；
      // Bug A 的守卫是「206 流式响应不设 Content-Length」（上一个用例已验证）。
      final resp = await fetch('bytes=0-').timeout(const Duration(seconds: 8));
      expect(resp.statusCode, HttpStatus.badGateway);
      final body = await consolidate(resp).timeout(const Duration(seconds: 8));
      expect(body, isEmpty);
    }, timeout: const Timeout(Duration(seconds: 25)));
  });

  group('行为：跨块读取（小 blockBytes 强制块边界）', () {
    late _FakeUpstream up;
    late Uint8List data;
    late MultiConnectionStream stream;

    setUp(() async {
      data = _pattern(10 * 1024 * 1024); // 10MB
      up = _FakeUpstream(data);
      await up.start();
      // 4MB 块 → 边界在 4MB/8MB，读 10MB 必然跨块（Bug B 跨块钳制）。
      stream = MultiConnectionStream(
        url: 'http://127.0.0.1:${up.port}/file.mkv',
        headers: const {},
        blockBytes: 4 * 1024 * 1024,
        segmentBytes: 2 * 1024 * 1024,
        firstSegmentBytes: 1 * 1024 * 1024,
      );
    });

    tearDown(() async {
      stream.dispose();
      await up.stop();
    });

    test('整读 10MB 跨两个块边界，逐字节正确', () async {
      final out = BytesBuilder(copy: false);
      await for (final c in stream.streamRange(0, data.length)) {
        out.add(c);
      }
      final body = out.toBytes();
      expect(body.length, data.length);
      for (var i = 0; i < body.length; i++) {
        if (body[i] != data[i]) {
          fail('byte $i mismatch across blocks: got ${body[i]} want ${data[i]}');
        }
      }
    });

    test('seek 到第 2 块起点（4MB）续读正确', () async {
      final off = 4 * 1024 * 1024;
      final out = BytesBuilder(copy: false);
      await for (final c in stream.streamRange(off, 2 * 1024 * 1024)) {
        out.add(c);
      }
      final body = out.toBytes();
      expect(body,
          equals(Uint8List.sublistView(data, off, off + 2 * 1024 * 1024)));
    });
  });

  group('起播/续播提速：首字节不等整片（828）', () {
    test('源码：streamRange 用 readAvailable 流式，不等整片凑满', () {
      expect(streamSrc, contains('readAvailable'));
      expect(streamSrc, isNot(contains('readChunks(cursor, cursor + want)')));
      // readAvailable 只等最小进度（start + 1），不是等 cap 整片。
      expect(streamSrc, contains('waitUntil(start + 1)'));
    });

    test('行为：只喂 64KB 就吐（< 4MB），不等首片凑满', () async {
      // 上游用 controller 逐块喂，只喂 64KB（远小于首片 4MB）。
      final ctrl = StreamController<List<int>>();
      final total = 8 * 1024 * 1024;
      final up = _DripUpstream(ctrl.stream, total);
      await up.start();
      final stream = MultiConnectionStream(
        url: 'http://127.0.0.1:${up.port}/file.mkv',
        headers: const {},
        blockBytes: 256 * 1024 * 1024,
        segmentBytes: 16 * 1024 * 1024,
        firstSegmentBytes: 4 * 1024 * 1024,
      );
      final it = StreamIterator(stream.streamRange(0, total));
      // 只喂 64KB（远 < 4MB 首片）。
      ctrl.add(Uint8List(64 * 1024));
      // streamRange 应立刻吐出这 64KB，而不等 4MB 凑满（旧实现会等 4MB→超时）。
      final moved = await it.moveNext().timeout(const Duration(seconds: 5));
      expect(moved, isTrue, reason: '首字节应随数据到达即吐，不等整片');
      expect(it.current.length, 64 * 1024);
      expect(it.current.length, lessThan(4 * 1024 * 1024),
          reason: '首片应 < 4MB（证明没等整片凑满）');
      await it.cancel();
      stream.dispose();
      await up.stop();
      await ctrl.close();
    }, timeout: const Timeout(Duration(seconds: 20)));
  });

  group('续播/seek 提速：按读点下载（O(X)→O(1)）', () {
    test('源码：块从读点下载（readFrom），非 blockStart', () {
      expect(streamSrc, contains('readFrom'));
      expect(streamSrc, contains('readOffset = readFrom ?? blockStart'));
      expect(streamSrc, contains('_refetchFrom')); // 回退/空洞重拉兜底
    });

    test('行为：seek 到块中段，上游从读点拉（bytes=X-），非块起点', () async {
      final data = _pattern(10 * 1024 * 1024); // 10MB
      final up = _FakeUpstream(data);
      await up.start();
      // 4MB 块 → seek 到 5MB（块起点 4MB）。旧实现从 4MB 拉，读 5MB 要等 4→5MB。
      final stream = MultiConnectionStream(
        url: 'http://127.0.0.1:${up.port}/file.mkv',
        headers: const {},
        blockBytes: 4 * 1024 * 1024,
        segmentBytes: 2 * 1024 * 1024,
        firstSegmentBytes: 1 * 1024 * 1024,
      );
      const seekTo = 5 * 1024 * 1024; // 5242880
      final out = BytesBuilder(copy: false);
      await for (final c in stream.streamRange(seekTo, 1024 * 1024)) {
        out.add(c);
      }
      // 上游主拉取 Range 应从读点 5MB 开始，而非块起点 4MB。
      expect(up.ranges.any((r) => r.startsWith('bytes=$seekTo-')), isTrue,
          reason: '应从读点 5MB 下载（bytes=5242880-），而非块起点 4MB：${up.ranges}');
      // 数据正确（读点起 1MB）。
      expect(out.toBytes(),
          equals(Uint8List.sublistView(data, seekTo, seekTo + 1024 * 1024)));
      stream.dispose();
      await up.stop();
    });
  });
}

/// 把响应读成完整字节。
Future<Uint8List> consolidate(HttpClientResponse resp) async {
  final b = BytesBuilder(copy: false);
  await for (final c in resp) {
    b.add(c is Uint8List ? c : Uint8List.fromList(c));
  }
  return b.toBytes();
}
