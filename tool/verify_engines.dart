import 'dart:async';
import 'dart:io';

/// 三引擎 HTTP 语义验证：模拟 Erika / MPV / MDK 对播放地址的真实请求序列。
///
/// 用法：dart run tool/verify_engines.dart <streamUrl>
///
/// 为什么需要：本地无法跑 iOS（需 macOS）、也无法跑安卓真机（无设备），
/// 但三种引擎取流都走 FFmpeg / libcurl 的标准 Range 语义。本脚本按各引擎
/// **实际的请求特征**逐条验证代理/直连链路是否都能正确响应。
///
/// | 引擎 | 平台 | 请求特征 |
/// |---|---|---|
/// | Erika | iOS | 开放式 `bytes=0-`；seek 用 `bytes=<off>-`；严格校 Content-Range |
/// | MPV | Android/Windows | 先 `bytes=0-1` 探 2 字节，再 `bytes=0-`，且会并发多个小 Range |
/// | MDK | Android TV | 有界 Range `bytes=0-1048575`；seek 用 `bytes=<off>-<off+1M>` |

String _fmt(int b) => b >= 1048576
    ? '${(b / 1048576).toStringAsFixed(1)}MB'
    : b >= 1024
        ? '${(b / 1024).toStringAsFixed(1)}KB'
        : '${b}B';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('用法: dart run tool/verify_engines.dart <streamUrl>');
    exit(2);
  }
  final source = args.first;
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..idleTimeout = const Duration(seconds: 60);
  var failed = 0;

  Future<int> probe(
    String name, {
    String? range,
    int? stopAfter,
    Set<int> expectStatus = const {200, 206},
    int minBytes = 1,
    int maxMs = 25000,
  }) async {
    final sw = Stopwatch()..start();
    try {
      final req = await client.getUrl(Uri.parse(source));
      req.followRedirects = true;
      req.maxRedirects = 5;
      if (range != null) req.headers.set(HttpHeaders.rangeHeader, range);
      final resp = await req.close();
      var n = 0;
      await for (final c in resp) {
        n += c.length;
        if (stopAfter != null && n >= stopAfter) break;
      }
      final ms = sw.elapsedMilliseconds;
      final ok = expectStatus.contains(resp.statusCode) &&
          n >= minBytes &&
          ms <= maxMs;
      print('${ok ? '  ✅' : '  ❌'} $name → ${resp.statusCode} '
          '${_fmt(n)} ${ms}ms');
      if (!ok) {
        print('      期望 status∈$expectStatus ≥${_fmt(minBytes)} ≤${maxMs}ms');
      }
      return ok ? 0 : 1;
    } catch (e) {
      print('  ❌ $name → 异常 $e');
      return 1;
    }
  }

  print('源: ${source.split('?').first}');
  print('');

  print('【Erika / iOS · FFmpeg 语义】');
  failed += await probe('起播 bytes=0-（读首 4MB）',
      range: 'bytes=0-', stopAfter: 4 * 1024 * 1024);
  failed += await probe('seek 到 10 分钟 bytes=600000000-（读 2MB）',
      range: 'bytes=600000000-', stopAfter: 2 * 1024 * 1024);

  print('');
  print('【MPV / Android·Windows · libcurl 语义】');
  failed += await probe('首探 bytes=0-1', range: 'bytes=0-1', minBytes: 2);
  failed += await probe('起播 bytes=0-（读首 4MB）',
      range: 'bytes=0-', stopAfter: 4 * 1024 * 1024);
  // 并发小 Range（MPV 会同时探测多个位置）
  final sw = Stopwatch()..start();
  try {
    final rs = await Future.wait([
      for (final off in [0, 65536, 131072, 196608])
        () async {
          final r = await client.getUrl(Uri.parse(source));
          r.followRedirects = true;
          r.headers.set(HttpHeaders.rangeHeader, 'bytes=$off-${off + 32767}');
          final rp = await r.close();
          var n = 0;
          await for (final c in rp) {
            n += c.length;
          }
          return n;
        }(),
    ]).timeout(const Duration(seconds: 30));
    final ok = rs.every((n) => n >= 32768);
    print('${ok ? '  ✅' : '  ❌'} 并发 4 个 32KB Range → $rs '
        '${sw.elapsedMilliseconds}ms');
    if (!ok) failed++;
  } catch (e) {
    print('  ❌ 并发小 Range 异常: $e');
    failed++;
  }

  print('');
  print('【MDK / Android TV · fvp 语义】');
  failed += await probe('起播 bytes=0-1048575（1MB 有界）',
      range: 'bytes=0-1048575', minBytes: 1048576);
  failed += await probe('seek bytes=300000000-300999999',
      range: 'bytes=300000000-300999999', minBytes: 1000000);

  print('');
  print(failed == 0 ? '✅ 三引擎语义全部通过' : '❌ 共 $failed 项失败');
  client.close(force: true);
  exit(failed == 0 ? 0 : 1);
}
