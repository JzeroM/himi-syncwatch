import 'dart:io';

import 'package:flutter/services.dart' show CachingAssetBundle, ByteData;
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/tls_ca_service.dart';

/// 700：TLS CA bundle 供给——修「mpv 0.42 tls-verify 默认开 + 内核无
/// CA 包 → 合法证书也验证失败 → https 流全打不开」。
class _DiskAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final f = File('assets/certs/cacert.pem');
    if (!f.existsSync()) {
      throw StateError('测试资产缺失: $key');
    }
    final bytes = f.readAsBytesSync();
    return ByteData.view(bytes.buffer, bytes.offsetInBytes, bytes.length);
  }
}

void main() {
  group('TlsCaService（700 https 流打不开修复）', () {
    late Directory tmp;

    setUp(() {
      TlsCaService.debugReset();
      tmp = Directory.systemTemp.createTempSync('tls_ca_test');
    });

    tearDown(() {
      TlsCaService.debugReset();
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('解包 CA 包到沙盒并返回可用路径', () async {
      final path = await TlsCaService.ensure(
          debugDir: tmp, bundle: _DiskAssetBundle());
      expect(path, isNotNull);
      final f = File(path!);
      expect(f.existsSync(), isTrue);
      expect(f.lengthSync(), greaterThan(50 * 1024));
      // 内容完整性：Mozilla 包头 + 证书块 + USERTrust 根
      //（ZeroSSL 中间证书的交叉签名根——测试服证书链验证依赖它）。
      final content = f.readAsStringSync();
      expect(content, contains('BEGIN CERTIFICATE'));
      expect(content, contains('USERTrust'));
    });

    test('幂等：已解包非空则复用（不重复写）', () async {
      final p1 = await TlsCaService.ensure(
          debugDir: tmp, bundle: _DiskAssetBundle());
      final f = File(p1!);
      final t1 = f.lastModifiedSync();
      // 清缓存后重入：文件已存在且非空 → 直接复用
      TlsCaService.debugReset();
      final p2 = await TlsCaService.ensure(
          debugDir: tmp, bundle: _DiskAssetBundle());
      expect(p2, p1);
      expect(f.lastModifiedSync(), t1);
    });

    test('损坏文件（空/过小）触发重解包', () async {
      final f = File('${tmp.path}/${TlsCaService.fileName}');
      f.writeAsBytesSync(const [1, 2, 3]);
      final path = await TlsCaService.ensure(
          debugDir: tmp, bundle: _DiskAssetBundle());
      expect(File(path!).lengthSync(), greaterThan(50 * 1024));
    });

    test('解包失败返回 null（调用方跳过，不比现状差）', () async {
      final path = await TlsCaService.ensure(
          debugDir: tmp, bundle: _BrokenBundle());
      expect(path, isNull);
    });

    test('钉住：prepare 必须下发 tls-ca-file（load 前）', () {
      final adapter =
          File('lib/services/player/mpv_player_adapter.dart').readAsStringSync();
      expect(adapter, contains("setProperty('tls-ca-file', caPath)"));
      // 必须在 user-agent 同一 try 块、load 之前（prepare 早于 open）
      final iCa = adapter.indexOf("'tls-ca-file'");
      final iUa = adapter.indexOf("'user-agent'");
      final iOpen = adapter.indexOf('player.open(');
      expect(iCa, greaterThan(0));
      expect(iCa, greaterThan(iUa));
      if (iOpen > 0) expect(iCa, lessThan(iOpen));
      // 共享路径（Android/鸿蒙同走 MpvPlayerAdapter.prepare）
      expect(adapter, contains('TlsCaService.ensure()'));
    });

    test('700 面包屑钉住：失败链每步 sync 落盘', () {
      final screen =
          File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(screen, contains("播放错误: \${event.newValue}', sync: true)"));
      expect(screen, contains("→ 调度同线路重载', sync: true)"));
      expect(screen, contains("同线路重载 begin', sync: true)"));
      expect(screen, contains("重载进 _loadStream', sync: true)"));
      final adapter =
          File('lib/services/player/mpv_player_adapter.dart').readAsStringSync();
      expect(adapter, contains("dispose begin', sync: true)"));
    });

    test('重试预算仍在：[2,5,10] 三次耗尽即中断（防空转）', () {
      final sched = File('lib/services/player/stream_reload_scheduler.dart')
          .readAsStringSync();
      expect(sched, contains('defaultDelaysSec = [2, 5, 10]'));
    });
  });
}

class _BrokenBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => throw StateError('broken');
}
