import 'dart:io';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:path_provider/path_provider.dart';

/// 700：mpv TLS CA bundle 供给（修「新内核播放任何 https 流都打不开」）。
///
/// 【真因】mpv 2026-05-28（ee3d72ce）把 `tls-verify` 默认值翻成 **true**。
/// 旧内核默认关 → 从不需要 CA bundle，一直侥幸正常；新内核（含 dovi_split
/// 的 0.42 线）严格验证 → 找不到 CA bundle（mpv 报 `outdated CA bundle`）
/// → **合法证书（ZeroSSL DV 实证）也验证失败** → 流打不开 → 后续错误
/// 路径连锁闪退（700 安卓真机回归）。
///
/// 【修法】Mozilla CA 包（`assets/certs/cacert.pem`，公开证书包）解包到
/// 应用沙盒，mpv 创建期/prepare 写 `tls-ca-file=<绝对路径>`：
/// - 安卓 stream_curl → `CURLOPT_CAINFO`
/// - 鸿蒙 stream_lavf → `ca_file`（FFmpeg mbedtls）
/// Windows（shinchiro libmpv 自带 CA）无需处理，但统一设置无害。
///
/// 【为什么不 tls-verify=no】服务器证书合法（curl.se 在线验证 ZeroSSL DV
/// 链通过），恢复验证通过才是正解——全局关验证是安全倒退。
class TlsCaService {
  TlsCaService._();

  /// 解包后的 bundle 路径缓存（每次播放 prepare 都会取，避免重复 IO）。
  static String? _cached;

  /// 沙盒内文件名（带 bundle 版本号：更新 CA 包时改名触发重解包）。
  static const String fileName = 'cacert-2026-12.pem';

  /// 解包 CA 包到应用沙盒并返回绝对路径；失败返回 null（调用方跳过设置，
  /// mpv 退回自带默认——不比现状差）。
  ///
  /// 幂等：已解包且非空即复用。测试可注入 [debugDir] / [bundle]。
  static Future<String?> ensure({
    Directory? debugDir,
    AssetBundle? bundle,
  }) async {
    final cached = _cached;
    if (cached != null && debugDir == null) return cached;
    try {
      final dir = debugDir ?? await getApplicationSupportDirectory();
      final file = File('${dir.path}/$fileName');
      if (!await file.exists() || await file.length() < 50 * 1024) {
        final data = await (bundle ?? rootBundle).load('assets/certs/cacert.pem');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      }
      if (debugDir == null) _cached = file.path;
      return file.path;
    } catch (e) {
      // 解包失败不致命：记日志由调用方决定跳过（mpv 退回默认行为）。
      return null;
    }
  }

  /// 测试复位缓存。
  static void debugReset() => _cached = null;
}
