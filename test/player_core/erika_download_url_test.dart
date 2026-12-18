import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 609：erika 预编译包下载地址（上游仓库改名 Erika → liberika）。
///
/// 2026-12 升级 0.3.9 后：改名已在上游原生修复（URL 补丁退役），
/// ①② 保留为防回退回归守卫；③④ 更新为「重同步流程留档 + 0.3.9 SHA 钉死」。
void main() {
  final windowsCmake = File(
    'third_party/erika_flutter/windows/build_erika_runtime.cmake',
  ).readAsStringSync();
  final ohosCmake = File(
    'third_party/erika_flutter/ohos/src/main/cpp/CMakeLists.txt',
  ).readAsStringSync();
  final androidGradle = File(
    'third_party/erika_flutter/android/erika-native.gradle',
  ).readAsStringSync();

  group('① 三处下载地址都指向 liberika', () {
    test('Windows CMake', () {
      expect(
        windowsCmake,
        contains('https://github.com/AimesSoft/liberika/releases/download/'),
      );
      expect(
        windowsCmake,
        isNot(contains('https://github.com/AimesSoft/Erika/releases/download/')),
      );
    });

    test('OHOS CMake', () {
      expect(
        ohosCmake,
        contains('https://github.com/AimesSoft/liberika/releases/download/'),
      );
      expect(
        ohosCmake,
        isNot(contains('https://github.com/AimesSoft/Erika/releases/download/')),
      );
    });

    test('Android gradle', () {
      expect(
        androidGradle,
        contains('https://github.com/AimesSoft/liberika/releases/download/'),
      );
      expect(
        androidGradle,
        isNot(contains('https://github.com/AimesSoft/Erika/releases/download/')),
      );
    });
  });

  group('② 全仓库不再有旧下载地址（防同步上游时回退）', () {
    test('构建脚本里不得出现 AimesSoft/Erika/releases/download', () {
      final hits = <String>[];
      for (final dir in const ['third_party', 'plugins', 'android', 'ohos']) {
        final d = Directory(dir);
        if (!d.existsSync()) continue;
        for (final f in d.listSync(recursive: true)) {
          if (f is! File) continue;
          final name = f.path;
          if (!(name.endsWith('.cmake') ||
              name.endsWith('.gradle') ||
              name.endsWith('.txt') ||
              name.endsWith('.yml') ||
              name.endsWith('.yaml'))) {
            continue;
          }
          try {
            final content = f.readAsStringSync();
            if (content.contains('AimesSoft/Erika/releases/download')) {
              hits.add(name);
            }
          } catch (_) {
            // 二进制/不可读文件跳过。
          }
        }
      }
      expect(hits, isEmpty, reason: '旧地址会 404：$hits');
    });
  });

  group('③ 重同步说明（防误回退）', () {
    // 609 时代三处补丁注释随 0.3.9 上游原生修复而退役；改名知识与重同步
    // 流程现记录在根 pubspec 的 dependency_overrides 注释（[PATCH himi] 清单
    // 在 third_party/erika_flutter/pubspec.yaml，由 erika_vendor_patch_guard_test 钉）。
    test('根 pubspec 记录 vendored 重同步流程', () {
      final rootPubspec = File('pubspec.yaml').readAsStringSync();
      expect(rootPubspec, contains('重同步流程'),
          reason: '重同步说明丢失——下次升级会重蹈 609 地址/补丁回退');
      expect(rootPubspec, contains('AimesSoft/liberika'),
          reason: '改名知识丢失——Erika→liberika 改名历史需留档');
    });
  });

  group('④ 原生产物 SHA 钉死（0.3.9 内容校验）', () {
    // 0.3.9 升级时原生产物整体换新，SHA 从 0.2.1 时代值同步为 0.3.9 值；
    // 此处钉死防止同版本内产物被静默替换。升级 erika_flutter 时同步更新。
    test('native_artifacts.properties 仍声明 windows/ohos SHA', () {
      final props = File(
        'third_party/erika_flutter/native_artifacts.properties',
      ).readAsStringSync();
      expect(
        props,
        contains(
          'ERIKA_WINDOWS_X64_SHA256=e5841cc3c117abc1ad83d99818304afe449d734f38598e96053fbc9bd58a6908',
        ),
      );
      expect(
        props,
        contains(
          'ERIKA_OPENHARMONY_ARM64_SHA256=c2eae11d3142bec9169ebc9fd33f14077b9dc2d9b29a6744ef07dae2f765defb',
        ),
      );
    });
  });
}
