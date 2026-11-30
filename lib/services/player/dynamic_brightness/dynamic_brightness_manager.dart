import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// 699：**动态亮度增强**——HDR 输出上的高光动态抬升着色器管线
/// （移植自 ReShade「HDR Dynamic Up-Mapping」，见
/// `third_party/hdr_dynamic_up_mapping/`）。
///
/// 与 Anime4K 同构（guard / assets / pipeline），写同一个 mpv `glsl-shaders`
/// 槽位，与 Anime4K **单选互斥**（UI 走「增强着色器」单选）。
///
/// 【生效判定（699 定稿）】跟随「输出是否 HDR」生效，**不看片源类型**：
/// - HDR/DV 片源（自动 HDR 直出）→ 生效
/// - SDR 片源 + 开「SDR→HDR 直出」（输出变 PQ/HDR）→ 生效
/// - SDR 片源 + 未开直出（SDR 输出）→ **不应用**（抬升的高光装不下，
///   裁切发白，不是增强）
/// - 非 HDR 屏 → 整体跳过
///
/// 开关①（SDR→HDR 直出）与本着色器**解耦**：着色器不强制要求开关①，
/// 但 SDR 片源想被增强需开开关①（输出变 HDR 后条件自然满足）。
enum DynamicBrightnessSkipReason {
  none(''),
  off('关'),
  nonHdrDisplay('跳过：非 HDR 屏'),
  sdrOutput('跳过：SDR 输出（开直出后生效）');

  const DynamicBrightnessSkipReason(this.label);
  final String label;
}

/// 699 动态亮度增强守卫（纯函数，可单测）。
class DynamicBrightnessGuard {
  DynamicBrightnessGuard._();

  /// [enabled]：单选里选中了动态亮度增强；
  /// [displayHdr]：当前显示支持 HDR；
  /// [hdrOutput]：当前输出是否 HDR（= HDR 片源自动直出 || 开关①直出）。
  static DynamicBrightnessSkipReason check({
    required bool enabled,
    required bool displayHdr,
    required bool hdrOutput,
  }) {
    if (!enabled) return DynamicBrightnessSkipReason.off;
    if (!displayHdr) return DynamicBrightnessSkipReason.nonHdrDisplay;
    if (!hdrOutput) return DynamicBrightnessSkipReason.sdrOutput;
    return DynamicBrightnessSkipReason.none;
  }
}

/// SDR→HDR 直出（开关①）守卫——独立开关，语义不变（699 前后无变化）。
enum SdrToHdrDirectSkipReason {
  none(''),
  off('关'),
  nonHdrDisplay('跳过：非 HDR 屏'),
  hdrContent('跳过：片源原生 HDR');

  const SdrToHdrDirectSkipReason(this.label);
  final String label;
}

/// 开关①（SDR→HDR 直出）守卫（纯函数，可单测）。
class SdrToHdrDirectGuard {
  SdrToHdrDirectGuard._();

  static SdrToHdrDirectSkipReason check({
    required bool directOn,
    required bool displayHdr,
    required bool isHdrContent,
  }) {
    if (!directOn) return SdrToHdrDirectSkipReason.off;
    if (!displayHdr) return SdrToHdrDirectSkipReason.nonHdrDisplay;
    if (isHdrContent) return SdrToHdrDirectSkipReason.hdrContent;
    return SdrToHdrDirectSkipReason.none;
  }
}

/// 着色器资产解包：Flutter assets → 真实文件路径（mpv `glsl-shaders`
/// 只吃文件路径）。
class DynamicBrightnessAssets {
  DynamicBrightnessAssets._();

  /// 资产版本（换着色器/改名时递增，触发重新解包）。
  static const String assetVersion = 'v2';

  static Future<String> Function()? debugDirOverride;

  /// 确保着色器已解包，返回目录路径（幂等）。
  static Future<String> ensureUnpacked({
    AssetBundle? bundle,
  }) async {
    final AssetBundle b = bundle ?? rootBundle;
    final String dirPath;
    if (debugDirOverride != null) {
      dirPath = await debugDirOverride!();
    } else {
      final base = await getApplicationSupportDirectory();
      dirPath =
          '${base.path}${Platform.pathSeparator}dynamic_brightness$assetVersion';
    }
    final dir = Directory(dirPath);
    final marker = File('${dirPath}${Platform.pathSeparator}.ok');
    if (await marker.exists()) return dirPath;
    await dir.create(recursive: true);
    const name = DynamicBrightnessPipeline.shaderFile;
    final data =
        await b.load('third_party/hdr_dynamic_up_mapping/glsl/$name');
    await File('${dirPath}${Platform.pathSeparator}$name')
        .writeAsBytes(data.buffer.asUint8List(), flush: true);
    await marker.writeAsString('ok');
    return dirPath;
  }
}

/// apply 结果（调试面板状态行直接消费）。
class DynamicBrightnessApplyResult {
  const DynamicBrightnessApplyResult({
    required this.statusLabel,
    this.applied = false,
    this.error,
  });

  final String statusLabel;
  final bool applied;
  final String? error;
}

/// 699 动态亮度增强管线——守卫 → 解包 → 写 `glsl-shaders` → 回读校验。
class DynamicBrightnessPipeline {
  DynamicBrightnessPipeline._();

  /// mpv 着色器链分隔符（与 Anime4K 一致）。
  static String get listSeparator => Platform.isWindows ? ';' : ':';

  /// 着色器文件名（解包后写入 glsl-shaders）。
  static const String shaderFile = 'dynamic_brightness.glsl';

  /// 应用动态亮度增强；守卫拦截时返回跳过标签（**不写**属性）。
  ///
  /// 调用方只在单选选中本着色器时调用（未选中时 `glsl-shaders` 归
  /// Anime4K/off 管，本管线不碰）。
  static Future<DynamicBrightnessApplyResult> apply({
    required bool enabled,
    required bool displayHdr,
    required bool hdrOutput,
    required Future<void> Function(String name, String value) setProperty,
    Future<String?> Function(String name)? readProperty,
    List<String> Function()? recentErrors,
    AssetBundle? bundle,
  }) async {
    final skip = DynamicBrightnessGuard.check(
      enabled: enabled,
      displayHdr: displayHdr,
      hdrOutput: hdrOutput,
    );
    if (skip != DynamicBrightnessSkipReason.none) {
      return DynamicBrightnessApplyResult(statusLabel: skip.label);
    }
    try {
      final dir = await DynamicBrightnessAssets.ensureUnpacked(bundle: bundle);
      final value = '$dir${Platform.pathSeparator}$shaderFile';
      await setProperty('glsl-shaders', value);
      const base = '动态亮度增强';
      if (readProperty == null) {
        return DynamicBrightnessApplyResult(
            statusLabel: '✓ $base', applied: true);
      }
      String? mounted;
      try {
        mounted = await readProperty('glsl-shaders');
      } catch (_) {
        mounted = null;
      }
      if (mounted == null) {
        return DynamicBrightnessApplyResult(
            statusLabel: '✓ $base（已写入）', applied: true);
      }
      if (mounted.trim().isEmpty) {
        return DynamicBrightnessApplyResult(
          statusLabel: '⚠ $base 写入未生效',
          error: 'glsl-shaders 回读为空（mpv 未接受）',
        );
      }
      // 着色器已挂载，但可能编译失败。
      final errs = recentErrors?.call() ?? const <String>[];
      String? shaderErr;
      for (final e in errs.reversed) {
        if (_isShaderError(e)) {
          shaderErr = e;
          break;
        }
      }
      if (shaderErr != null) {
        return DynamicBrightnessApplyResult(
          statusLabel: '⚠ $base 编译失败',
          error: shaderErr,
        );
      }
      return DynamicBrightnessApplyResult(
        statusLabel: '✓ $base 已挂载渲染中',
        applied: true,
      );
    } catch (e) {
      return DynamicBrightnessApplyResult(
        statusLabel: '✗ 失败：$e',
        error: '$e',
      );
    }
  }

  static bool _isShaderError(String e) {
    final s = e.toLowerCase();
    return s.contains('shader') ||
        s.contains('glsl') ||
        s.contains('compile') ||
        s.contains('spir-v') ||
        s.contains('spirv') ||
        s.contains('glslang');
  }
}
