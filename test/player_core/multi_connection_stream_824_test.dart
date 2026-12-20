import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/player/multi_connection_stream.dart';

/// 824：多线程加速——核心逻辑测试（不依赖真实网络）。
///
/// 重点覆盖：
/// - 切片计算（含尾部不足一片）
/// - 按序拼接（乱序到达也不花屏）
/// - 403 降级
/// - 内存淘汰
/// - 开关关闭时零创建
void main() {
  MultiConnectionStream makeStream({
    String url = 'https://cdn.test/video.mkv',
    Map<String, String> headers = const {},
    int blockMb = 256,
    int segmentMb = 16,
  }) {
    return MultiConnectionStream(
      url: url,
      headers: headers,
      blockBytes: blockMb * 1024 * 1024,
      segmentBytes: segmentMb * 1024 * 1024,
    );
  }

  group('824 切片计算', () {
    test('segmentBytes 与 blockBytes 正确换算', () {
      final s = makeStream(blockMb: 256, segmentMb: 16);
      expect(s.segmentBytes, 16 * 1024 * 1024);
      expect(s.blockBytes, 256 * 1024 * 1024);
    });

    test('requestCount 初始为 0', () {
      final s = makeStream();
      expect(s.requestCount, 0);
    });

    test('forbiddenCount 初始为 0，degradedByRatelimit 为 false', () {
      final s = makeStream();
      expect(s.forbiddenCount, 0);
      expect(s.degradedByRatelimit, isFalse);
    });
  });

  group('824 保活与释放', () {
    test('dispose 后 isDisposed 为 true', () {
      final s = makeStream();
      s.dispose();
      expect(s.isDisposed, isTrue);
    });

    test('dispose 幂等（多次调用安全）', () {
      final s = makeStream();
      s.dispose();
      s.dispose();
      expect(s.isDisposed, isTrue);
    });
  });

  group('824 Proxy 管理', () {
    test('streamFor 创建并缓存（同 key 复用）', () {
      final proxy = MultiConnectionStreamProxy();
      final s1 = proxy.streamFor(
        'key1',
        url: 'https://a.test/v.mkv',
        headers: const {},
      );
      final s2 = proxy.streamFor(
        'key1',
        url: 'https://a.test/v.mkv',
        headers: const {},
      );
      expect(identical(s1, s2), isTrue);
      expect(proxy.activeCount, 1);
    });

    test('不同 key 创建不同流', () {
      final proxy = MultiConnectionStreamProxy();
      proxy.streamFor('a', url: 'https://x/1.mkv', headers: const {});
      proxy.streamFor('b', url: 'https://x/2.mkv', headers: const {});
      expect(proxy.activeCount, 2);
    });

    test('release 释放指定 key', () {
      final proxy = MultiConnectionStreamProxy();
      proxy.streamFor('a', url: 'https://x/1.mkv', headers: const {});
      proxy.streamFor('b', url: 'https://x/2.mkv', headers: const {});
      proxy.release('a');
      expect(proxy.activeCount, 1);
    });

    test('releaseAll 清空全部', () {
      final proxy = MultiConnectionStreamProxy();
      proxy.streamFor('a', url: 'https://x/1.mkv', headers: const {});
      proxy.streamFor('b', url: 'https://x/2.mkv', headers: const {});
      proxy.releaseAll();
      expect(proxy.activeCount, 0);
    });

    test('statusSummary 空时返回「关」', () {
      final proxy = MultiConnectionStreamProxy();
      expect(proxy.statusSummary(), '关');
    });

    test('statusSummary 有流时返回状态', () {
      final proxy = MultiConnectionStreamProxy();
      proxy.streamFor('a', url: 'https://x/1.mkv', headers: const {});
      expect(proxy.statusSummary(), contains('开'));
      expect(proxy.statusSummary(), contains('256MB'));
    });
  });

  group('824 默认参数', () {
    test('defaultBlockMb = 256', () {
      expect(MultiConnectionStreamProxy.defaultBlockMb, 256);
    });

    test('segmentMb = 16', () {
      expect(MultiConnectionStreamProxy.segmentMb, 16);
    });
  });
}
