import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/player/multi_connection_stream.dart';

/// 827：连续缓冲区版的守卫测试（逐条锁定用户拍板的 4 条要求）。
///
/// 演进史：
/// - 824/825：256MB 定义了却没用，实际 16MB 短命 Range → 403 风控；
/// - 826：长连接有了，但等 16MB 切片凑满才出数据 → 首片 5~10 秒，一直转圈；
/// - **827（本版）**：连续缓冲区，按「已读偏移」取数，首片 4MB 即出。
void main() {
  final src =
      File('lib/services/player/multi_connection_stream.dart').readAsStringSync();
  final proxySrc =
      File('lib/services/local_media_proxy.dart').readAsStringSync();

  group('827 要求 1：256MB 长 Range', () {
    test('块大小固定 256MB', () {
      expect(MultiConnectionStreamProxy.defaultBlockMb, 256);
    });

    test('长连接按整块发 Range（blockStart-blockEnd）', () {
      expect(src, contains(r'bytes=$from-$blockEnd'));
      // 不得出现「按切片发请求」的旧实现。
      expect(src, isNot(contains('_fetchExact')));
      expect(src, isNot(contains('_fetchSegment')));
    });
  });

  group('827 要求 2：连接数恒定 3 + 备用 C', () {
    test('只有 A/B/C 三个 loader', () {
      expect(src, contains('_BlockLoader? _a;'));
      expect(src, contains('_BlockLoader? _b;'));
      expect(src, contains('_BlockLoader? _c;'));
      expect(src, isNot(contains('_BlockLoader? _d;')));
    });

    test('seek 接管用 suspend（不断开）', () {
      final idx = src.indexOf('Future<_BlockLoader?> _blockFor');
      expect(idx, greaterThan(-1));
      final end = src.indexOf('void _prepareNext', idx);
      final body = src.substring(idx, end);
      expect(body, contains('suspend()'));
      expect(body, contains('_c = _BlockLoader('));
    });

    test('C 每 30s 小 Range 保活', () {
      expect(src, contains('Duration(seconds: 30)'));
      expect(src, contains('_keepAliveProbe'));
    });
  });

  group('827 要求 3：大块拆小片给播放器（按已读偏移，不等整片）', () {
    test('首片 4MB、后续 16MB', () {
      expect(MultiConnectionStreamProxy.segmentMb, 16);
      expect(MultiConnectionStreamProxy.firstSegmentMb, 4);
    });

    test('是连续缓冲区（免拷贝块链表），不是 16MB 切片池', () {
      // 827+：连续缓冲从 BytesBuilder 升级为免拷贝 _ChunkBuffer（零拷贝切片），
      // 但「连续缓冲、非切片池」的需求语义不变。
      expect(src, contains('final _ChunkBuffer _buf'));
      expect(src, contains('class _ChunkBuffer'));
      expect(src, contains('Uint8List.sublistView')); // 零拷贝切片
      expect(src, isNot(contains('_pool')));
      expect(src, isNot(contains('_partial')));
    });

    test('缓冲区内存上限 224MB = 前 32MB + 后 192MB（要求 7）', () {
      expect(src, contains('_keepBehindBytes = 32 * 1024 * 1024'));
      expect(src, contains('_maxAheadBytes = 192 * 1024 * 1024'));
      expect(src, contains('_maxBufferBytes = 224 * 1024 * 1024'));
    });

    test('按 readOffset 等待（waitUntil），不等整片凑满', () {
      expect(src, contains('Future<bool> waitUntil('));
      expect(src, contains('while (readOffset < target)'));
    });

    test('缓冲区有上限裁剪（前 32MB 保留）', () {
      expect(src, contains('_keepBehindBytes = 32 * 1024 * 1024'));
      expect(src, contains('_maxBufferBytes = 224 * 1024 * 1024'));
      expect(src, contains('void trimBefore('));
    });
  });

  group('827 要求 4：读满不断开', () {
    test('读满只标 isExhausted，不 cancel', () {
      expect(src, contains('isExhausted = true'));
      final idx = src.indexOf('void suspend()');
      final body = src.substring(idx, idx + 200);
      expect(body, contains('isSuspended = true'));
      expect(body, isNot(contains('cancel()')));
    });

    test('idleTimeout 300s 保持连接', () {
      expect(src, contains('idleTimeout = const Duration(seconds: 300)'));
    });
  });

  group('827 其他必需项', () {
    test('probe 单飞', () {
      expect(src, contains('_probeFuture ??='));
    });

    test('403 计数降级', () {
      expect(src, contains('forbiddenCount++'));
      expect(src, contains('degradedByRatelimit'));
    });

    test('调试状态含 A/B/C 与缓冲量', () {
      expect(src, contains("s(_a, 'A')"));
      expect(src, contains('缓冲='));
    });

    test('客户端断开后停上游（pauseFetching）', () {
      expect(src, contains('Future<void> pauseFetching()'));
      expect(proxySrc, contains('stream.pauseFetching()'));
    });
  });

  group('827 代理层', () {
    test('开放式请求限长 32MB', () {
      expect(proxySrc, contains('maxOpenEndedBytes = 32 * 1024 * 1024'));
    });

    test('断开检测用 Future 竞速', () {
      expect(proxySrc, contains('req.response.done.whenComplete'));
      expect(proxySrc, contains('Future.any'));
    });

    test('起播前启动首块', () {
      expect(proxySrc, contains('stream.startAt(start)'));
    });

    test('blockMb 参数已移除（固定 256MB）', () {
      expect(proxySrc, isNot(contains('blockMb:')));
    });
  });
}
