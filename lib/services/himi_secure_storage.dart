import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'package:himi_syncwatch/core/app_close_gate.dart';
import 'package:himi_syncwatch/services/log_service.dart';

/// 713（G2+G1）：FlutterSecureStorage 全项目门面——类型上就是
/// [FlutterSecureStorage]（各存储点无感替换），语义上加三道防线：
///
/// 1. **G2 单飞串行化**：全部读写排进唯一 Future 链。flutter_secure_storage
///    的 Windows 实现每次 write 都是「全量读-解密-改-加密-写」且无锁，
///    并发写交错 = 写一半的 .dat 被另一路读到 = 解密失败 → 删文件 → 文件
///    被锁删不掉 → FATAL 风暴（真机 160552/191353/204456 三次损坏同机制）。
///    串行化后进程内竞态只剩零。
/// 2. **G1 非机密 key 路由**：[plainKeys] 里的 key 改存普通 JSON 文件
///    （tmp+rename 原子写，同 WindowBoundsStore）——评分缓存/设置/搜索历史/
///    Trakt 同步状态这类非机密数据不再进 .dat，天然容错（坏 = 当没有），
///    也不再参与损坏风暴。旧值一次性迁移（读到 legacy 即转存）。
/// 3. **H1 关闭门闩**：[AppCloseGate.seal] 后**平台通道类**操作一律短路
///    （读返回 null / 写丢弃）——关闭链上禁止再打通道，杜绝应答撞引擎拆除；
///    普通文件写（零通道）不受限。
///
/// 容错语义：存储异常 = 「当作没有」（读→null / 写→丢弃），与各存储点
/// 「损坏一律容错」的既有契约一致，绝不让损坏的 .dat 或缺失插件打崩调用方。
class HimiSecureStorage extends FlutterSecureStorage {
  HimiSecureStorage({
    this.plainKeys = const {},
    Future<String> Function()? dirPath,
    FlutterSecureStorage? backend,
  })  : _dirPath = dirPath,
        _backend = backend ?? const FlutterSecureStorage();

  /// 改存普通 JSON 文件的 key 集合（每个 key 一个 `himi_kv_<key>.json`）。
  final Set<String> plainKeys;

  final Future<String> Function()? _dirPath;
  final FlutterSecureStorage _backend;

  /// G2：全项目唯一串行队列（跨实例共享——.dat 本就是同一个）。
  static Future<void> _tail = Future<void>.value();

  /// 队列执行：所有门面操作（含文件 IO）串成一条链，读-改-写全程互斥。
  static Future<T> run<T>(Future<T> Function() op) {
    final result = _tail.then((_) => op());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// 测试复位。
  static void resetQueueForTest() => _tail = Future<void>.value();

  bool _isPlain(String key) => plainKeys.contains(key);

  Future<File> _fileFor(String key) async {
    final dirPath = _dirPath != null
        ? await _dirPath()
        : (await getApplicationSupportDirectory()).path;
    final safe = key.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
    return File('$dirPath${Platform.pathSeparator}himi_kv_$safe.json');
  }

  /// 同步原子写（tmp+rename）：写一半被杀也只损失本次值，不留半截文件。
  static void _atomicWriteSync(File target, String value) {
    final tmp = File('${target.path}.tmp');
    tmp.writeAsStringSync(value);
    tmp.renameSync(target.path);
  }

  void _warn(Object e) {
    try {
      LogService().log('Diag', 'HimiSecureStorage 存储异常（容错降级）: $e');
    } catch (_) {
      // 日志自身异常绝不外抛（容错语义不被二次破坏）。
    }
  }

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) {
    return run(() async {
      try {
        if (_isPlain(key)) {
          final file = await _fileFor(key);
          if (file.existsSync()) {
            return await file.readAsString();
          }
          // G1 一次性迁移：旧 .dat 里有值则转存文件后返回。
          if (AppCloseGate.isSealed) return null;
          final legacy = await _backend.read(key: key);
          if (legacy != null) {
            _atomicWriteSync(file, legacy);
          }
          return legacy;
        }
        if (AppCloseGate.isSealed) return null;
        return await _backend.read(key: key);
      } catch (e) {
        _warn(e);
        return null;
      }
    });
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) {
    return run(() async {
      try {
        if (_isPlain(key)) {
          if (value == null) {
            final file = await _fileFor(key);
            if (file.existsSync()) file.deleteSync();
            // 防复活：legacy 残值一并删（否则下次 read 回落到旧值）。
            if (!AppCloseGate.isSealed) {
              try {
                await _backend.delete(key: key);
              } catch (_) {}
            }
            return;
          }
          final file = await _fileFor(key);
          _atomicWriteSync(file, value);
          return;
        }
        if (AppCloseGate.isSealed) return;
        await _backend.write(key: key, value: value);
      } catch (e) {
        _warn(e);
      }
    });
  }

  @override
  Future<bool> containsKey({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) {
    return run(() async {
      try {
        if (_isPlain(key)) {
          final file = await _fileFor(key);
          if (file.existsSync()) return true;
          if (AppCloseGate.isSealed) return false;
          return await _backend.containsKey(key: key);
        }
        if (AppCloseGate.isSealed) return false;
        return await _backend.containsKey(key: key);
      } catch (e) {
        _warn(e);
        return false;
      }
    });
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) {
    return write(key: key, value: null);
  }

  @override
  Future<Map<String, String>> readAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) {
    return run(() async {
      final result = <String, String>{};
      try {
        if (!AppCloseGate.isSealed) {
          result.addAll(await _backend.readAll());
        }
        for (final key in plainKeys) {
          final file = await _fileFor(key);
          if (file.existsSync()) {
            result[key] = file.readAsStringSync();
          }
        }
      } catch (e) {
        _warn(e);
      }
      return result;
    });
  }

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) {
    return run(() async {
      try {
        for (final key in plainKeys) {
          final file = await _fileFor(key);
          if (file.existsSync()) file.deleteSync();
        }
        if (AppCloseGate.isSealed) return;
        await _backend.deleteAll();
      } catch (e) {
        _warn(e);
      }
    });
  }
}
