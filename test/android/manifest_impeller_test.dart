import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 703 拍板：Android 渲染后端守卫（「都开 Impeller，播放器问题再解决」）。
///
/// 需求：导航水滴的原生抬起透镜（彩边/双位移折射）硬依赖 Impeller 的
/// `ImageFilter.isShaderFilterSupported`，Skia 下整条路径静默跳过。
/// 故安卓开 Impeller（iOS 唯一后端、鸿蒙走 `--enable-impeller` 构建 flag）。
///
/// 落地：Manifest meta-data 是**单一事实源**——
/// - 引擎 `FlutterLoader` 读到 `true` → Impeller；
/// - fvp 插件 `FvpPlugin` 读同一 meta-data → `SurfaceProducer`（Impeller）。
/// 两边同源，杜绝「引擎 Impeller + 插件 SurfaceTexture」的黑屏错配
/// （v1.1.61 RK3528 盒子回归的根因）。播放器回归出问题再逐个解决（拍板）。
void main() {
  const manifestPath = 'android/app/src/main/AndroidManifest.xml';
  const fvpPluginPath = 'third_party/fvp/android/src/main/java/'
      'com/mediadevkit/fvp/FvpPlugin.java';

  group('AndroidManifest Impeller 配置（单一事实源）', () {
    test('EnableImpeller meta-data = flavor 占位符（709 双包事实源）', () {
      final xml = File(manifestPath).readAsStringSync();
      final match = RegExp(
        '<meta-data\\s+'
        'android:name="io\\.flutter\\.embedding\\.android\\.EnableImpeller"\\s+'
        'android:value="([^"]+)"',
        multiLine: true,
      ).firstMatch(xml);

      expect(
        match,
        isNotNull,
        reason: '必须显式声明：它是引擎与 fvp 的共同事实源，'
            '删除后插件按 false 注册 SurfaceTexture，会与引擎错配黑屏',
      );
      expect(
        match!.group(1),
        r'${enableImpeller}',
        reason: '709：TV/手机分离——按 flavor 解析（phone=true/Impeller、'
            'tv=false/回落 Skia）。fvp 读同一键 → 两边一起翻转，成对不'
            '错配（v1.1.61 RK3528 黑屏的根因就是两边不一致）',
      );
    });

    test('Gradle 双 flavor 占位符与 ABI（phone=开/仅64；tv=关/32+64）', () {
      final g = File('android/app/build.gradle').readAsStringSync();
      expect(g, contains('manifestPlaceholders = [enableImpeller: "true"]'),
          reason: 'phone 包 Impeller 开（703 拍板保持）');
      expect(g, contains('manifestPlaceholders = [enableImpeller: "false"]'),
          reason: 'tv 包关 Impeller 回落 Skia（703 前老后端，盒子有验证）');
      expect(g, contains('abiFilters "armeabi-v7a", "arm64-v8a"'),
          reason: 'TV 版 32+64 双包');
      expect(g, contains('flavorDimensions = ["edition"]'));
    });

    test('fvp 插件从 meta-data 读取 Impeller（与引擎同源）', () {
      final java = File(fvpPluginPath).readAsStringSync();
      expect(
        java,
        contains(
            'io.flutter.embedding.android.EnableImpeller'),
        reason: '插件必须读同一 meta-data key',
      );
      expect(
        java,
        contains('createSurfaceProducer'),
        reason: 'Impeller 下必须用 SurfaceProducer',
      );
      expect(
        java,
        isNot(contains('impeller = true;')),
        reason: '不能硬编码：硬编码会与引擎来源脱钩，回退时可能错配',
      );
    });

    test('ImpellerBackend = opengles（703d 安卓卡/鸿蒙顺 → 后端开销主因）', () {
      final xml = File(manifestPath).readAsStringSync();
      final match = RegExp(
        '<meta-data\\s+'
        'android:name="io\\.flutter\\.embedding\\.android\\.ImpellerBackend"\\s+'
        'android:value="([^"]+)"',
        multiLine: true,
      ).firstMatch(xml);
      expect(match, isNotNull,
          reason: '必须显式声明后端（引擎 switch_defs.h：opengles/vulkan）');
      expect(match!.group(1), 'opengles',
          reason: '703d：切 opengles 对齐鸿蒙体感；如回 vulkan 须真机验证');
    });
  });

  /// 698 N76 实战教训：注释里写 `--enable-impeller` 会让
  /// `ManifestMerger2` 解析失败（XML 注释禁止连续 `--`），CI build-android
  /// 直接挂。文件仍是合法文本，普通字符串断言抓不到，必须专门守卫。
  test('XML 注释不含连续 "--"（Manifest 合并解析守卫）', () {
    final xml = File(manifestPath).readAsStringSync();
    final comments = RegExp(r'<!--([\s\S]*?)-->').allMatches(xml);
    expect(comments, isNotEmpty);
    for (final c in comments) {
      expect(
        c.group(1)!.contains('--'),
        isFalse,
        reason: 'XML 注释禁止连续 --（如 --enable-impeller= 写法）',
      );
    }
  });

  group('鸿蒙 Impeller 配置（buildinfo.json5 事实源）', () {
    test('enable_impeller = true（水滴抬起透镜需要）', () {
      // 鸿蒙 flutter build hap 无 --enable-impeller flag；事实源是
      // buildinfo.json5（flutter_ohos 只在显式传 flag 时才改写它）。
      final json = File('ohos/entry/src/main/resources/rawfile/buildinfo.json5')
          .readAsStringSync();
      expect(json, contains('"name": "enable_impeller"'));
      expect(RegExp(r'"name":\s*"enable_impeller"\s*,\s*"value":\s*"true"')
          .hasMatch(json), isTrue,
          reason: '703 拍板「都开 Impeller」：鸿蒙侧保持 true');
    });
  });
}