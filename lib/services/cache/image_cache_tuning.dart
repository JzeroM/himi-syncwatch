/// 700（流畅度）：图片内存缓存调优。
///
/// Flutter 默认 `imageCache` 上限 1000 张 / 100MB——海报墙快速滚动时
/// 大量海报图被反复「解码→驱逐→再解码」，是滑动掉帧的隐形来源之一。
/// 媒体类应用图多且大，按设备内存分档放宽上限，让海报尽量留在缓存里。
///
/// 只调内存缓存；磁盘缓存仍归 [HimiImageCacheManager]。
library;

import 'dart:io';

import 'package:flutter/painting.dart';

/// 探测设备物理内存（MB）。Linux 系内核（安卓/鸿蒙/桌面）读
/// `/proc/meminfo` 的 `MemTotal`；读不到/解析失败回 0（→ 最低档）。
///
/// 测试注入：[debugMemTotalReader]。
int Function()? debugMemTotalReader;

int estimateTotalMemoryMb() {
  final reader = debugMemTotalReader;
  if (reader != null) return reader();
  try {
    final line = File('/proc/meminfo')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('MemTotal'), orElse: () => '');
    final kb = int.tryParse(
            RegExp(r'MemTotal:\s*(\d+)').firstMatch(line)?.group(1) ?? '') ??
        0;
    return kb ~/ 1024;
  } catch (_) {
    return 0;
  }
}

/// 上限分档（按设备物理内存近似值，MB 为单位传入）。
///
/// 返回 `(最大张数, 最大字节数)`：
/// - ≤3GB（低端机）：保守放宽——2000 张 / 256MB，避免挤压运行内存；
/// - 4~6GB（主流机）：3000 张 / 384MB；
/// - >6GB（大内存）：5000 张 / 512MB。
(int, int) imageCacheLimits(int totalMemoryMb) {
  if (totalMemoryMb <= 3072) return (2000, 256 * 1024 * 1024);
  if (totalMemoryMb <= 6144) return (3000, 384 * 1024 * 1024);
  return (5000, 512 * 1024 * 1024);
}

/// 应用到全局 [PaintingBinding.instance.imageCache]。
///
/// [totalMemoryMb] 由调用方探测（测试可注入确定值）；探测失败传 0 →
/// 走最低档（只放宽不收紧，永远不会低于默认 100MB）。
void applyImageCacheTuning(int totalMemoryMb) {
  final (count, bytes) = imageCacheLimits(totalMemoryMb);
  PaintingBinding.instance.imageCache.maximumSize = count;
  PaintingBinding.instance.imageCache.maximumSizeBytes = bytes;
}
