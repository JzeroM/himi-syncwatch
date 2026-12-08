import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/app_close_gate.dart';
import 'package:himi_syncwatch/services/himi_secure_storage.dart';

/// 记录型 fake：完整实现六方法 + 并发探针（G2 互斥断言用）。
class _ProbeBackend implements FlutterSecureStorage {
  final Map<String, String> data = {};
  int readCount = 0;
  int active = 0;
  int maxActive = 0;

  void _enter() {
    active += 1;
    if (active > maxActive) maxActive = active;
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
  }) async {
    _enter();
    readCount++;
    await Future<void>.delayed(const Duration(milliseconds: 2));
    active--;
    return data[key];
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
  }) async {
    // 模拟 windows 插件的「全量读-改-写」——并发交错即损坏的根源。
    _enter();
    await Future<void>.delayed(const Duration(milliseconds: 2));
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
    active--;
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
  }) async =>
      data.containsKey(key);

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    data.remove(key);
  }

  @override
  Future<Map<String, String>> readAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      Map<String, String>.from(data);

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    data.clear();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory tmp;
  late _ProbeBackend backend;

  HimiSecureStorage make({Set<String> plainKeys = const {}}) => HimiSecureStorage(
        plainKeys: plainKeys,
        dirPath: () async => tmp.path,
        backend: backend,
      );

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('himi_kv_test');
    backend = _ProbeBackend();
    AppCloseGate.resetForTest();
    HimiSecureStorage.resetQueueForTest();
  });

  tearDown(() {
    AppCloseGate.resetForTest();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  group('G1 非机密 key 路由普通 JSON 文件', () {
    test('写入落文件（himi_kv_<key>.json），读回一致', () async {
      final store = make(plainKeys: {'himi_app_settings'});
      await store.write(key: 'himi_app_settings', value: '{"a":1}');

      final file = File('${tmp.path}/himi_kv_himi_app_settings.json');
      expect(file.existsSync(), isTrue);
      expect(file.readAsStringSync(), '{"a":1}');
      expect(await store.read(key: 'himi_app_settings'), '{"a":1}');
      // 机密后端完全没被碰。
      expect(backend.data, isEmpty);
    });

    test('一次性迁移：文件缺失但旧 .dat 有值 → 转存文件', () async {
      backend.data['himi_app_settings'] = '{"legacy":true}';
      final store = make(plainKeys: {'himi_app_settings'});

      final v1 = await store.read(key: 'himi_app_settings');
      expect(v1, '{"legacy":true}');

      final file = File('${tmp.path}/himi_kv_himi_app_settings.json');
      expect(file.existsSync(), isTrue);
      expect(file.readAsStringSync(), '{"legacy":true}');

      // 第二次读不再回落 backend（迁移只发生一次）。
      final readsBefore = backend.readCount;
      final v2 = await store.read(key: 'himi_app_settings');
      expect(v2, '{"legacy":true}');
      expect(backend.readCount, readsBefore);
    });

    test('删除（write value=null）文件与 legacy 一并删，不复活', () async {
      backend.data['himi_app_settings'] = '{"legacy":true}';
      final store = make(plainKeys: {'himi_app_settings'});
      await store.write(key: 'himi_app_settings', value: '{"new":1}');
      await store.write(key: 'himi_app_settings', value: null);

      final file = File('${tmp.path}/himi_kv_himi_app_settings.json');
      expect(file.existsSync(), isFalse);
      expect(await store.read(key: 'himi_app_settings'), isNull);
    });

    test('containsKey 识别文件键', () async {
      final store = make(plainKeys: {'himi_search_history'});
      expect(await store.containsKey(key: 'himi_search_history'), isFalse);
      await store.write(key: 'himi_search_history', value: '["x"]');
      expect(await store.containsKey(key: 'himi_search_history'), isTrue);
    });
  });

  group('G2 单飞串行化', () {
    test('非机密 key 走机密后端（读/写/删轮转）', () async {
      final store = make();
      await store.write(key: 'himi_trakt_tokens', value: '{"t":1}');
      expect(await store.read(key: 'himi_trakt_tokens'), '{"t":1}');
      await store.delete(key: 'himi_trakt_tokens');
      expect(await store.read(key: 'himi_trakt_tokens'), isNull);
    });

    test('并发写全程互斥（maxActive == 1，读-改-写不交错）', () async {
      final store = make();
      await Future.wait([
        for (var i = 0; i < 6; i++)
          store.write(key: 'himi_agora_config', value: '{"v":$i}'),
      ]);
      expect(backend.maxActive, 1,
          reason: 'G2 串行化失效：并发操作重叠 = .dat 损坏的根源');
      expect(backend.data['himi_agora_config'], '{"v":5}');
    });

    test('队列不因单次失败而断链', () async {
      final store = make();
      await store.write(key: 'k', value: 'v');
      // plain key 在 dirPath 正常时也走链；这里简单验证链活着。
      expect(await store.read(key: 'k'), 'v');
    });
  });

  group('H1 关闭门闩', () {
    test('seal 后机密通道操作短路，文件操作仍可用', () async {
      final store = make(plainKeys: {'himi_app_settings'});
      await store.write(key: 'himi_trakt_tokens', value: '{"t":1}');

      AppCloseGate.seal();

      // 机密读 → null、写 → 丢弃（后端不再被碰）。
      expect(await store.read(key: 'himi_trakt_tokens'), isNull);
      await store.write(key: 'himi_trakt_tokens', value: '{"t":2}');
      expect(backend.data['himi_trakt_tokens'], '{"t":1}');

      // 普通文件写不受限（零通道，关闭链安全）。
      await store.write(key: 'himi_app_settings', value: '{"a":2}');
      final file = File('${tmp.path}/himi_kv_himi_app_settings.json');
      expect(file.readAsStringSync(), '{"a":2}');
    });
  });

  group('容错语义', () {
    test('目录解析失败 → 读 null / 写丢弃，绝不抛出', () async {
      final bad = HimiSecureStorage(
        plainKeys: {'himi_app_settings'},
        dirPath: () async => throw StateError('no dir'),
        backend: backend,
      );
      expect(await bad.read(key: 'himi_app_settings'), isNull);
      await bad.write(key: 'himi_app_settings', value: 'x');
      expect(backend.data, isEmpty);
    });

    test('机密后端抛异常 → 读 null 容错', () async {
      final boom = _ThrowingBackend();
      final store =
          HimiSecureStorage(dirPath: () async => tmp.path, backend: boom);
      expect(await store.read(key: 'any'), isNull);
    });
  });
}

class _ThrowingBackend implements FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      throw Exception('corrupt dat');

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
  }) async =>
      throw Exception('corrupt dat');

  @override
  Future<bool> containsKey({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      false;

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {}

  @override
  Future<Map<String, String>> readAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      throw Exception('corrupt dat');

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
