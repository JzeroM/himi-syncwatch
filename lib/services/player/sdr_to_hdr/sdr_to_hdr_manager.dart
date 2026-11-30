import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// 698：SDR→HDR 增强——播放器侧的「显示/内容守卫」与着色器管线。
///
/// 与 Anime4K 同构（guard / assets / pipeline），写同一个 mpv `glsl-shaders`
/// 槽位，与 Anime4K **单选互斥**（UI 走「增强着色器」单选）。
///
/// 关键守卫（与计划书一致，除「未开直出」外一律静默）：
/// - 显示不支持 HDR → 跳过（SDR 屏上强行输出 HDR 会发灰）
/// - 片源原生 HDR/DV → 跳过（无需再上映射）
/// - `sdrToHdrUpMapping` 开启但 `sdrToHdr`（直出）未开 → 跳过（上映射需 PQ 输入）
enum SdrToHdrSkipReason {
  none(''),
  off('关'),
  noDirect('跳过：未开 SDR→HDR 直出'),
  nonHdrDisplay('跳过：非 HDR 屏'),
  hdrContent('跳过：片源原生 HDR');

  const SdrToHdrSkipReason(this.label);
  final String label;
}

/// 698 SDR→HDR 上映射守卫（纯函数，可单测）。
///
/// [displayHdr]：当前显示是否支持 HDR（复用 `_queryDisplayHdr` / 鸿蒙
/// `display.hdrFormats`）；[isHdrContent]：片源是否本身 HDR/DV；
/// [directOn]：① 直出开关（`sdrToHdr`）；[upMappingOn]：② 上映射开关。
class SdrToHdrGuard {
  SdrToHdrGuard._();

  /// 上映射着色器的守卫判定（注意 `directOn` 是**前置**）。
  static SdrToHdrSkipReason checkUpMapping({
    required bool directOn,
    required bool upMappingOn,
    required bool displayHdr,
    required bool isHdrContent,
  }) {
    if (!upMappingOn) return SdrToHdrSkipReason.off;
    if (!directOn) return SdrToHdrSkipReason.noDirect;
    if (!displayHdr) return SdrToHdrSkipReason.nonHdrDisplay;
    if (isHdrContent) return SdrToHdrSkipReason.hdrContent;
    return SdrToHdrSkipReason.none;
  }

  /// 直出的守卫判定（无「未开直出」一说——本身就是开关）。
  static SdrToHdrSkipReason checkDirect({
    required bool directOn,
    required bool displayHdr,
    required bool isHdrContent,
  }) {
    if (!directOn) return SdrToHdrSkipReason.off;
    if (!displayHdr) return SdrToHdrSkipReason.nonHdrDisplay;
    if (isHdrContent) return SdrToHdrSkipReason.hdrContent;
    return SdrToHdrSkipReason.none;
  }
}

/// 着色器资产解包：Flutter assets → 真实文件路径（mpv `glsl-shaders`
/// 只吃文件路径）。
class SdrToHdrAssets {
  SdrToHdrAssets._();

  /// 资产版本（换着色器时递增，触发重新解包）。
  static const String assetVersion = 'v1';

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
          '${base.path}${Platform.pathSeparator}sdr_to_hdr$assetVersion';
    }
    final dir = Directory(dirPath);
    final marker = File('${dirPath}${Platform.pathSeparator}.ok');
    if (await marker.exists()) return dirPath;
    await dir.create(recursive: true);
    const name = 'sdr_to_hdr.glsl';
    final data =
        await b.load('third_party/hdr_dynamic_up_mapping/glsl/$name');
    await File('${dirPath}${Platform.pathSeparator}$name')
        .writeAsBytes(data.buffer.asUint8List(), flush: true);
    await marker.writeAsString('ok');
    return dirPath;
  }
}

/// apply 结果（调试面板状态行直接消费）。
class SdrToHdrApplyResult {
  const SdrToHdrApplyResult({
    required this.statusLabel,
    this.applied = false,
    this.error,
  });

  final String statusLabel;
  final bool applied;
  final String? error;
}

/// 698 SDR→HDR 上映射管线——守卫 → 解包 → 写 `glsl-shaders` → 回读校验。
class SdrToHdrPipeline {
  SdrToHdrPipeline._();

  /// mpv 着色器链分隔符（与 Anime4K 一致）。
  static String get listSeparator => Platform.isWindows ? ';' : ':';

  /// 着色器文件名（解包后写入 glsl-shaders）。
  static const String shaderFile = 'sdr_to_hdr.glsl';

  /// 应用当前配置；拦截/关闭时返回 [SdrToHdrSkipReason] 标签（**不写**属性，
  /// 由调用方决定是否清空 `glsl-shaders`——避免与 Anime4K 的链冲突）。
  static Future<SdrToHdrApplyResult> apply({
    required bool directOn,
    required bool upMappingOn,
    required bool displayHdr,
    required bool isHdrContent,
    required Future<void> Function(String name, String value) setProperty,
    Future<String?> Function(String name)? readProperty,
    List<String> Function()? recentErrors,
    AssetBundle? bundle,
  }) async {
    final skip = SdrToHdrGuard.checkUpMapping(
      directOn: directOn,
      upMappingOn: upMappingOn,
      displayHdr: displayHdr,
      isHdrContent: isHdrContent,
    );
    if (skip != SdrToHdrSkipReason.none) {
      return SdrToHdrApplyResult(statusLabel: skip.label);
    }
    try {
      final dir = await SdrToHdrAssets.ensureUnpacked(bundle: bundle);
      final value =
          '$dir${Platform.pathSeparator}$shaderFile';
      await setProperty('glsl-shaders', value);
      const base = 'SDR→HDR 上映射';
      if (readProperty == null) {
        return SdrToHdrApplyResult(statusLabel: '✓ $base', applied: true);
      }
      String? mounted;
      try {
        mounted = await readProperty('glsl-shaders');
      } catch (_) {
        mounted = null;
      }
      if (mounted == null) {
        return SdrToHdrApplyResult(
            statusLabel: '✓ $base（已写入）', applied: true);
      }
      if (mounted.trim().isEmpty) {
        return SdrToHdrApplyResult(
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
        return SdrToHdrApplyResult(
          statusLabel: '⚠ $base 编译失败',
          error: shaderErr,
        );
      }
      return SdrToHdrApplyResult(
        statusLabel: '✓ $base 已挂载渲染中',
        applied: true,
      );
    } catch (e) {
      return SdrToHdrApplyResult(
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
