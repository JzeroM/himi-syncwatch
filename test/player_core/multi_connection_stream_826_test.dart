import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/player/multi_connection_stream.dart';

/// 826：严格按用户 4 条要求重写后的守卫测试。
///
/// 1. 256MB 长 Range（不是 16MB 短命 range）
/// 2. 3 条连接恒定（2 长 + 1 备用）
/// 3. 16MB 本地切片（大 range 拼小片给播放器）
/// 4. 读满不断开（挂起保活）
void main() {
  final src =
      File('lib/services/player/multi_connection_stream.dart').readAsStringSync();

  group('826 要求 1：256MB 长 Range', () {
    test('块大小默认 256MB', () {
      expect(MultiConnectionStreamProxy.defaultBlockMb, 256);
    });

    test('长连接按整块发 Range（blockStart-blockEnd），不是单片', () {
      // _BlockLoader 里必须用 blockEnd 构造 Range。
      expect(src, contains(r"bytes=$from-$blockEnd"));
      // 不得再出现「按切片发请求」的旧实现（_fetchSegment/_fetchExact）。
      expect(src, isNot(contains('_fetchExact')));
      expect(src, isNot(contains('_fetchSegment')));
    });
  });

  group('826 要求 2：连接数恒定 3', () {
    test('只有 A/B/C 三个 loader 字段', () {
      expect(src, contains('_BlockLoader? _a;'));
      expect(src, contains('_BlockLoader? _b;'));
      expect(src, contains('_BlockLoader? _c;'));
      expect(src, isNot(contains('_BlockLoader? _d;')));
    });

    test('备用 C 负责 seek 接管（_ensureBlockFor 用 _c）', () {
      final idx = src.indexOf('Future<void> _ensureBlockFor');
      expect(idx, greaterThan(-1));
      // 只看 seek 接管那一段（到 _prepareNextBlock 之前）。
      final end = src.indexOf('void _prepareNextBlock', idx);
      final body = src.substring(idx, end);
      expect(body, contains('_c ='));
      expect(body, contains('suspend()'),
          reason: '最远的那条必须挂起而不是断开（要求 4）');
      // A/B 只允许 suspend（不断开）；dispose 只出现在重建 C 自身实例时。
      expect(body, contains('_c = _BlockLoader('),
          reason: 'C 是独立实例，seek 时重建它自己');
    });
  });

  group('826 要求 3：16MB 切片中转', () {
    test('切片 16MB，且首片单独 4MB', () {
      expect(MultiConnectionStreamProxy.segmentMb, 16);
      expect(src, contains('firstSegmentBytes = 4 * 1024 * 1024'));
    });

    test('长连接读到的数据按切片入池（_onChunk → _pool）', () {
      expect(src, contains('void _onChunk(int offset, Uint8List data)'));
      final idx = src.indexOf('void _onChunk');
      final body = src.substring(idx, idx + 1400);
      expect(body, contains('_pool[segOff] = bytes'));
    });
  });

  group('826 要求 4：读满不断开', () {
    test('块读满只标记 isExhausted，不关闭', () {
      expect(src, contains('isExhausted = true'));
      // suspend 只置标志位，不 cancel 订阅。
      final idx = src.indexOf('void suspend()');
      final body = src.substring(idx, idx + 200);
      expect(body, contains('isSuspended = true'));
      expect(body, isNot(contains('cancel()')));
    });

    test('idleTimeout 放大以保持连接存活', () {
      expect(src, contains('idleTimeout = const Duration(seconds: 300)'));
    });

    test('C 每 30s 小 Range 保活', () {
      expect(src, contains('Duration(seconds: 30)'));
      expect(src, contains('_keepAliveProbe'));
    });
  });

  group('826 其他必需项', () {
    test('probe 单飞（_probeFuture ??=）', () {
      expect(src, contains('_probeFuture ??='));
      expect(src, contains('_doProbe'));
    });

    test('403 计数与降级', () {
      expect(src, contains('forbiddenCount++'));
      expect(src, contains('degradedByRatelimit'));
    });

    test('debug 状态含 A/B/C 与池大小', () {
      expect(src, contains("s(_a, 'A')"));
      expect(src, contains('池='));
    });
  });

  group('826 代理层：开放式请求限长', () {
    final proxy =
        File('lib/services/local_media_proxy.dart').readAsStringSync();

    test('bytes=X- 限长 32MB（防拉全量占满连接）', () {
      expect(proxy, contains('maxOpenEndedBytes = 32 * 1024 * 1024'));
    });

    test('客户端断开用 Future 竞速检测', () {
      expect(proxy, contains('req.response.done.whenComplete'));
      expect(proxy, contains('Future.any'));
    });

    test('起播前启动首块', () {
      expect(proxy, contains('stream.startAt(start)'));
    });
  });
}
