import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/edition.dart';
import 'package:himi_syncwatch/screens/settings/general_settings_screen.dart';
import 'package:himi_syncwatch/services/update/update_service.dart';

/// 709：TV / 手机彻底分离守卫。
///
/// 覆盖：edition 常量、模式由包定（删开关删检测）、Impeller 占位符 +
/// 双 flavor、产物矩阵、更新按 edition 过滤（含旧命名回退）、白屏加固。
void main() {
  group('edition 常量', () {
    test('缺省 = phone（本地 flutter run 默认手机版）', () {
      expect(kEdition, 'phone');
      expect(kPhoneEdition, isTrue);
      expect(kTvEdition, isFalse);
    });
  });

  group('模式由包定（删运行时开关/检测）', () {
    test('设置页 TV 开关恒隐藏（两包都不显示）', () {
      expect(GeneralSettingsScreen.showTvModeSwitch(), isFalse,
          reason: '709：模式由安装包决定，运行时开关已删');
    });

    test('main 不再跑 TV 自动检测，改为 EDITION 强制写入', () {
      final src = File('lib/main.dart').readAsStringSync();
      expect(src, isNot(contains('TvDetectionService().isTelevision()')),
          reason: '自动识别调用已移除');
      expect(src, contains('kTvEdition && !settingsNotifier.snapshot.tvMode'),
          reason: 'tv 包启动强制 TV 模式');
      expect(src, contains('kPhoneEdition && settingsNotifier.snapshot.tvMode'),
          reason: 'phone 包启动强制非 TV（旧存档迁移）');
    });
  });

  group('Impeller 按 flavor（phone=开 / tv=关→Skia）', () {
    test('Manifest EnableImpeller = 占位符（单一事实源仍成立）', () {
      final xml = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(
        RegExp(
          'android:name="io\\.flutter\\.embedding\\.android\\.EnableImpeller"'
          '\\s+android:value="([^"]+)"',
          multiLine: true,
        ).firstMatch(xml)?.group(1),
        r'${enableImpeller}',
        reason: '709：按 flavor 解析（fvp 插件读同一键，两边一起翻转）',
      );
    });

    test('仓库 build.gradle：phone=true / tv=false + abiFilters', () {
      final g = File('android/app/build.gradle').readAsStringSync();
      expect(g, contains('flavorDimensions = ["edition"]'));
      expect(g, contains('manifestPlaceholders = [enableImpeller: "true"]'));
      expect(g, contains('manifestPlaceholders = [enableImpeller: "false"]'));
      expect(g, contains('abiFilters "arm64-v8a"'), reason: '手机版仅 64 位');
      expect(g, contains('abiFilters "armeabi-v7a", "arm64-v8a"'),
          reason: 'TV 版 32+64 双包');
    });

    test('CI patch 脚本幂等注入 flavor（flutter create 模板覆盖后补回）', () {
      final sh = File('scripts/patch_android.sh').readAsStringSync();
      expect(sh, contains("if 'flavorDimensions' not in t"));
      expect(sh, contains('enableImpeller: "true"'));
      expect(sh, contains('enableImpeller: "false"'));
    });

    test('703 Impeller 守卫已随动（不再锁字面量 true）', () {
      final t = File('test/android/manifest_impeller_test.dart')
          .readAsStringSync();
      expect(t, contains(r'${enableImpeller}'),
          reason: '守卫改锁占位符 + 双 flavor 断言');
      expect(t, isNot(contains("match!.group(1),\n        'true'")),
          reason: '旧的锁 true 断言必须移除');
    });
  });

  group('CI 产物矩阵', () {
    final ci = File('.github/workflows/release.yml').readAsStringSync();

    test('双 flavor 构建 + EDITION dart-define', () {
      expect(ci, contains(r'--flavor "$flavor"'));
      expect(ci, contains(r'--dart-define=EDITION="$flavor"'));
      // 711：phone 仅 arm64 / tv 32+64 由 --target-platform 控制
      //（flavor 的 abiFilters 与 --split-per-abi 互斥，已条件化）。
      expect(ci, contains('phone:android-arm64'),
          reason: '手机版只构 arm64');
      expect(ci, contains('tv:android-arm,android-arm64'),
          reason: 'TV 版构 32+64 双 ABI');
      expect(ci, contains(r'--target-platform "$platforms"'));
      // flavor 必须在 split-per-abi 时让出 abiFilters（AGP 互斥硬检查）
      final gradle = File('android/app/build.gradle').readAsStringSync();
      expect(gradle, contains('project.hasProperty("split-per-abi")'),
          reason: 'abiFilters 条件化——split 构建否则报 Conflicting configuration');
    });

    test('构建成功必须继续走产物校验（不掉进无条件 exit 1）', () {
      // 711 真机回归：循环化后成功路径 break 出来直接落到 `exit 1`，
      // 双 flavor 全构建成功（phone 377s / tv 87s）整步仍红。
      // 原单次版靠 `exit 0` 短路，循环版必须显式 build_failed 分支。
      final idx = ci.indexOf('- name: Run flutter build apk');
      // 818：构建步之后紧跟「瘦身」步（其中自带 exit 1 用于 apksigner 缺失），
      // 断言窗口收紧到构建步自身结束处，避免把瘦身步误判为构建步内的裸 exit。
      final end = ci.indexOf('- name: 瘦身（删除该端用不到的原生库并重签）');
      final block = ci.substring(idx, end);
      expect(block, contains('build_failed=0'));
      expect(block, contains(r'if [ "$build_failed" = "1" ]; then'),
          reason: 'exit 1 必须包在失败分支里');
      expect(block, contains('✅ 双 flavor 构建完成'),
          reason: '成功路径要落到后续重命名/校验');
      // 成功时不得无条件 exit（找到诊断 grep 后的裸 exit 1 = 回归）
      final diagIdx = block.lastIndexOf('exit 1');
      final okMsgIdx = block.indexOf('✅ 双 flavor 构建完成');
      expect(diagIdx, lessThan(okMsgIdx),
          reason: '唯一的 exit 1 应在失败分支内、成功打印之前');
    });

    test('产物带 edition 命名 + 三包校验 + 32 位 libmpv 校验', () {
      expect(ci, contains(r'himi-sync-${VERSION}-${edition}-${abi}.apk'));
      expect(ci, contains('phone-arm64-v8a'));
      expect(ci, contains('tv-arm64-v8a'));
      expect(ci, contains('tv-armeabi-v7a'));
      expect(ci, contains('lib/armeabi-v7a/libmpv.so'),
          reason: 'TV 32 位包必须含 32 位 libmpv（依赖链断裂即 CI 红）');
      // 711：重命名正则必须先认 abi 在前的官方命名
      //（app-<abi>-<flavor>-release.apk），否则掉进无 flavor 分支 →
      // 产物名错 → 三包校验报「缺产物」。
      expect(ci, contains(r'^app-(armeabi-v7a|arm64-v8a|x86_64)-(phone|tv)-release\.apk$'),
          reason: 'abi 在前的命名是 Flutter 官方顺序');
      // 多余产物（target-platform 没生效多出的 x86_64）也要拦
      expect(ci, contains('多余产物'), reason: '产物数必须恰好 3');
    });
  });

  group('更新按 edition 过滤（含旧命名回退）', () {
    test('新命名解析 edition + abi', () {
      final a = parseRemoteAsset('himi-sync-1.6.55-tv-armeabi-v7a.apk');
      expect(a, isNotNull);
      expect(a!.edition, 'tv');
      expect(a.abi, 'armeabi-v7a');
      expect(a.version, '1.6.55');

      final b = parseRemoteAsset('himi-sync-1.6.55-phone-arm64-v8a.apk');
      expect(b!.edition, 'phone');
      expect(b.abi, 'arm64-v8a');
    });

    test('历史命名（无 edition）回退 phone（老用户升级链不断）', () {
      final old = parseRemoteAsset('himi-sync-1.2.30-arm64-v8a.apk');
      expect(old, isNotNull);
      expect(old!.edition, 'phone', reason: '709 前发布的全是手机版');
    });

    test('latestAssetFor 按 edition 过滤：tv 包绝不会选中 phone 资产', () {
      final assets = [
        parseRemoteAsset('himi-sync-1.6.55-phone-arm64-v8a.apk')!,
        parseRemoteAsset('himi-sync-1.6.55-tv-arm64-v8a.apk')!,
        parseRemoteAsset('himi-sync-1.6.55-tv-armeabi-v7a.apk')!,
      ];
      final forTv = latestAssetFor(
        assets: assets,
        target: UpdateTarget.android,
        supportedAbis: const ['arm64-v8a'],
        edition: 'tv',
      );
      expect(forTv!.edition, 'tv');
      expect(forTv.abi, 'arm64-v8a', reason: 'arm64 盒子选 tv-64');

      final v7a = latestAssetFor(
        assets: assets,
        target: UpdateTarget.android,
        supportedAbis: const ['armeabi-v7a'],
        edition: 'tv',
      );
      expect(v7a!.abi, 'armeabi-v7a', reason: '32 位盒子选 tv-32');

      final forPhone = latestAssetFor(
        assets: assets,
        target: UpdateTarget.android,
        supportedAbis: const ['arm64-v8a'],
        edition: 'phone',
      );
      expect(forPhone!.edition, 'phone', reason: '手机版只升 phone 资产');
    });

    test('版本比较仍跨 edition（同版本号三包视为同版本）', () {
      final assets = [
        parseRemoteAsset('himi-sync-1.6.54-tv-arm64-v8a.apk')!,
        parseRemoteAsset('himi-sync-1.6.55-tv-arm64-v8a.apk')!,
      ];
      final picked = latestAssetFor(
        assets: assets,
        target: UpdateTarget.android,
        supportedAbis: const ['arm64-v8a'],
        edition: 'tv',
      );
      expect(picked!.version, '1.6.55', reason: '取最高版本的 tv 资产');
    });
  });

  group('白屏加固（启动链 3s 超时降级）', () {
    final src = File('lib/main.dart').readAsStringSync();

    test('关键 await 全部带 timeout（防挂起卡首帧）', () {
      // 710：启动链改**并行 + guard 包装**（Future.wait），每项仍独立
      // 3s 超时降级——断言从「裸调用 .timeout」改为「guard 包装 + 统一
      // 超时体」。
      for (final item in [
        "guard('EmbyAuthService.init', () => authService.init())",
        "guard('AgoraConfigNotifier.load', () => agoraNotifier.load())",
        "guard('SettingsNotifier.load', () => settingsNotifier.load())",
        'DeviceProfileService.instance.probe()',
        'LiquidGlassWidgets.initialize(',
      ]) {
        expect(src, contains(item), reason: '$item 必须有超时兜底');
      }
      // 766：initialize 起带 warmUpMode 参数（多行调用），.timeout 兜底
      // 语义不变——正则钉「initialize(...) 后必接 .timeout」。
      expect(
        RegExp(r'LiquidGlassWidgets\.initialize\([^;]*\)\.timeout')
            .hasMatch(src),
        isTrue,
        reason: 'LiquidGlassWidgets.initialize() 必须有 3s 超时兜底',
      );
      // guard 体内统一 3s 超时（并行段所有项共用）
      expect(
        src,
        contains('await run().timeout(const Duration(seconds: 3))'),
        reason: 'guard 必须给每项 3s 超时',
      );
      expect(
        src,
        contains('Future.wait(['),
        reason: '710 启动项并行（首帧提速）',
      );
      expect(
          src.contains("guard('设备能力评估'") &&
              src.contains('DeviceProfileService.instance.probe()'),
          isTrue,
          reason: 'probe 由 guard 包装（统一 3s 超时）');
    });
  });
}
