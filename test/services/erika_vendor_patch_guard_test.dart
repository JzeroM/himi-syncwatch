import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// erika_flutter vendored 副本（third_party/erika_flutter）本地补丁守卫。
///
/// 2026-12 从 0.2.1 同步到 0.3.9、再到 0.4.0（上游 AimesSoft/liberika）时
/// 重打过两处补丁；0.4.0 另需裁掉新增的 web 平台/目录/依赖；
/// 后续重同步若被上游原样覆盖，本测试直接红（照抄 shader_diet_guard 的思路，
/// 补丁丢失在 CI 先暴露，别等真机）。
void main() {
  final vendorDir = Directory('third_party/erika_flutter');

  test('pubspec 保持 [PATCH himi] 平台裁剪（android/windows/linux/ohos/web 不注册）', () {
    final pubspec = File('${vendorDir.path}/pubspec.yaml');
    expect(pubspec.existsSync(), isTrue, reason: 'vendored 副本缺失？');
    final src = pubspec.readAsStringSync();
    expect(src, contains('[PATCH himi]'),
        reason: '平台裁剪补丁注释丢失——重同步后需按 pubspec 注释重打');
    // plugin.platforms 声明里不得出现 android / windows / linux / ohos。
    final pluginSection = src.split('flutter:').last;
    expect(pluginSection, isNot(contains('android:')),
        reason: 'android 平台被恢复：安卓引擎收敛只 MPV/MDK，从不用 Erika；'
            '恢复会把 37MB liberika_capi.so 打回每个安卓包（817 瘦身）');
    expect(pluginSection, isNot(contains('windows:')),
        reason: 'windows 平台被恢复：Windows 统一 MPV（646.1），从不用 Erika；'
            '恢复会把 erika_capi.dll 打回 Windows 包（817 瘦身）');
    expect(pluginSection, isNot(contains('linux:')),
        reason: 'linux 平台被恢复：上游 linux 插件要求 ERIKA_LIBRARY_DIR，本项目不启用');
    expect(pluginSection, isNot(contains('ohos:')),
        reason: 'ohos 平台被恢复：鸿蒙 700 拍板只用 MPV，Erika ohos 模块不注册');
    expect(pluginSection, isNot(contains('web:')),
        reason: 'web 平台被恢复：项目无 Web 目标；恢复会拉入 flutter_web_plugins/web');
    // linux/ 与 web 相关目录不得回来（升级时一并删除）。
    for (final dir in ['linux', 'web', 'lib/src/web']) {
      expect(Directory('${vendorDir.path}/$dir').existsSync(), isFalse,
          reason: '$dir 被恢复——vendored 约定是删除');
    }
    expect(File('${vendorDir.path}/lib/erika_flutter_web.dart').existsSync(),
        isFalse,
        reason: 'erika_flutter_web.dart 被恢复——Web 支持已整体裁剪');
    expect(src, isNot(contains('flutter_web_plugins')),
        reason: 'web 依赖被恢复——0.4.0 同步时须一并裁掉');
  });

  test('817：fvp pubspec 裁掉 ios 平台（iOS 单用 Erika，不打 mdk-sdk）', () {
    final fvpPubspec = File('third_party/fvp/pubspec.yaml');
    expect(fvpPubspec.existsSync(), isTrue);
    final src = fvpPubspec.readAsStringSync();
    final pluginSection = src.split('plugin:').last.split('# To add assets').first;
    expect(src, contains('[PATCH himi]'),
        reason: 'fvp 平台裁剪补丁丢失——升级 fvp 后需重打（移除 ios）');
    // android 必须保留（TV 双引擎需要 MDK）。
    expect(pluginSection, contains('android:'),
        reason: 'fvp android 被误删：TV 双引擎 MDK 需要它');
    // ios 不得出现（iOS 只用 Erika）。
    expect(pluginSection, isNot(contains('ios:')),
        reason: 'fvp ios 被恢复：iOS 单用 Erika，恢复会把 mdk-sdk 打回 ipa（817 瘦身）');
  });

  test('android/erika-native.gradle 保持 [HIMI PATCH]（不打包 libc++_shared）', () {
    final gradle = File('${vendorDir.path}/android/erika-native.gradle');
    expect(gradle.existsSync(), isTrue, reason: 'vendored 副本缺失？');
    final src = gradle.readAsStringSync();
    expect(src, contains('[HIMI PATCH]'),
        reason: 'libc++_shared 去重补丁丢失——重同步后需重打');
    expect(src, isNot(contains('include "lib/libc++_shared.so"')),
        reason: 'libc++_shared 被重新打包：fvp(mdk) 已提供唯一副本，'
            '重复会挂 mergeReleaseNativeLibs');
  });

  test('原生产物下载地址指向 AimesSoft/liberika（旧地址 404）', () {
    // 0.3.x 上游已自带新地址；若未来又同步到旧分支/回退，这里兜底。
    for (final rel in [
      'native/prepare_apple_prebuilt.sh',
      'ohos/src/main/cpp/CMakeLists.txt',
      'windows/build_erika_runtime.cmake',
      'android/erika-native.gradle',
    ]) {
      final src = File('${vendorDir.path}/$rel').readAsStringSync();
      expect(src.contains('AimesSoft/Erika/releases'), isFalse,
          reason: '$rel 使用旧仓库地址（AimesSoft/Erika 已改名 liberika，404）');
    }
  });

  test('native_artifacts 版本与 pubspec 一致且 ≥ 0.4.0', () {
    final props =
        File('${vendorDir.path}/native_artifacts.properties').readAsStringSync();
    final pubspec = File('${vendorDir.path}/pubspec.yaml').readAsStringSync();

    final nativeVersion = RegExp(r'ERIKA_NATIVE_VERSION=(\S+)')
        .firstMatch(props)
        ?.group(1);
    final pubspecVersion =
        RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec)?.group(1);
    expect(nativeVersion, isNotNull, reason: 'native_artifacts.properties 缺版本');
    expect(nativeVersion, pubspecVersion,
        reason: '原生产物版本与插件版本不一致（上游要求对齐）');

    // 0.4.0 起才有 iOS 倍速爆音修复 / setSubtitleLayout / httpProxy。
    final parts = nativeVersion!.split('.').map(int.parse).toList();
    const minParts = [0, 4, 0];
    for (var i = 0; i < 3; i++) {
      if (parts[i] != minParts[i]) {
        expect(parts[i], greaterThan(minParts[i]),
            reason: 'erika_flutter 低于 0.4.0：iOS 倍速爆音/字幕布局/httpProxy 不存在');
        break;
      }
    }
  });
}
