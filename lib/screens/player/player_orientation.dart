import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// 播放器横屏方向侧。
enum PlayerLandscapeSide { left, right }

/// 播放器横屏方向映射（纯逻辑，便于单测）。
class PlayerOrientation {
  const PlayerOrientation._();

  /// 引擎侧 `DeviceOrientation.landscapeLeft/Right` 在 iOS 与 Android 的
  /// 视觉方向相反：安卓「左」= iOS「右」。这里对 iOS 做 left/right 互换，
  /// 使两端横屏观感一致（修复 iOS 横屏反/倒）。
  static PlayerLandscapeSide effectiveSide(
    PlayerLandscapeSide side, {
    required bool isIOS,
  }) {
    if (!isIOS) return side;
    return side == PlayerLandscapeSide.left
        ? PlayerLandscapeSide.right
        : PlayerLandscapeSide.left;
  }
}

/// 横屏方向请求（按目标侧**单方向**强制）。
///
/// 引擎 `PlatformChannel.decodeOrientations` 把 `[landscapeLeft,
/// landscapeRight]` 双方向列表解码为 `SCREEN_ORIENTATION_USER_LANDSCAPE`
/// ——USER 系尊重系统旋转锁：系统关闭自动旋转时请求不生效，摇一摇 180°
/// 翻转与播放器按钮横屏全部失效。单方向列表解码为固定值
/// （`0x02 LANDSCAPE` / `0x08 REVERSE_LANDSCAPE`），旋转锁开启时也能
/// 强制旋转。
Future<void> requestPlayerLandscape(PlayerLandscapeSide side) {
  final effective = PlayerOrientation.effectiveSide(side, isIOS: Platform.isIOS);
  return SystemChrome.setPreferredOrientations([
    switch (effective) {
      PlayerLandscapeSide.left => DeviceOrientation.landscapeLeft,
      PlayerLandscapeSide.right => DeviceOrientation.landscapeRight,
    },
  ]);
}

/// 退出播放器后**强制回竖屏**（765）。
///
/// 【真机根因】此前 dispose 恢复的是宽容三方向列表
/// （`[portraitUp, landscapeLeft, landscapeRight]`）——解码为 USER 系
/// （Android）/ 近全向 mask（iOS），**没有强制力**：退出时手机横着拿
/// （看横屏视频必然横着）→ Android 锁转屏停横屏、iOS 停在横屏直到转动
/// 手机——「退出播放器不回竖屏」（用户真机反馈）。与播放器内切竖屏
/// （`_toggleOrientation`）同口径：单方向 `[portraitUp]` 立即转回。
///
/// 平台面：Android/iOS/鸿蒙手机同代码路径全中招；Windows 无方向概念、
/// TV 系统固定横屏（恢复被忽略，无感）。
Future<void> restorePortraitAfterPlayer() {
  return SystemChrome.setPreferredOrientations(
    const [DeviceOrientation.portraitUp],
  );
}
