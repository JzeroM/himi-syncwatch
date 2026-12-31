import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 837 CI：Windows libmpv 的 FFmpeg 构建要兼容新版 Vulkan-Headers。
///
/// Arch 容器（ghcr.io/shinchiro/archlinux:latest）的 vulkan-headers 已把
/// VK_KHR_portability_subset 标为 permanently disabled 并从头文件删除，
/// FFmpeg n9.0.2 的 libavutil/hwcontext_vulkan.c 仍无条件引用
/// VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME → 编译报 undeclared。
///
/// build_windows.sh 必须注入 PATCH_COMMAND，用 #ifdef 包住该可选扩展条目，
/// 避免 Windows libmpv 冷构建失败。
void main() {
  final script = File('scripts/mpv/build_windows.sh').readAsStringSync();

  test('注入 FFmpeg portability 补丁脚本', () {
    expect(script, contains('patch_ffmpeg_portability.sh'));
    expect(script, contains('VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME'));
    expect(script, contains('#ifdef VK_KHR_PORTABILITY_SUBSET_EXTENSION_NAME'));
  });

  test('把 PATCH_COMMAND 写进 ffmpeg.cmake（幂等）', () {
    expect(
      script,
      contains(
          r'''grep -q 'patch_ffmpeg_portability' "$SRC/packages/ffmpeg.cmake"'''),
    );
    expect(
      script,
      contains(
          r'PATCH_COMMAND \${EXEC} sh $SRC/patch_ffmpeg_portability.sh'),
    );
  });
}
