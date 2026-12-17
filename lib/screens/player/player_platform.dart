import 'package:flutter/foundation.dart';

/// 播放器平台差异开关（纯函数，测试用 debugDefaultTargetPlatformOverride 覆盖）。
class PlayerPlatform {
  PlayerPlatform._();

  /// 测试用 OHOS 覆盖：stock Flutter 没有 TargetPlatform.ohos，
  /// 无法用 [debugDefaultTargetPlatformOverride] 模拟。
  static bool? debugIsOhosOverride;

  /// 是否 HarmonyOS。
  static bool get isOhos =>
      debugIsOhosOverride ?? (!kIsWeb && defaultTargetPlatform.name == 'ohos');

  /// 手机形态：Android / iOS / HarmonyOS。
  static bool get isMobile =>
      isOhos ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Windows 取消音量/亮度垂直手势（改用控制条滑杆）。
  static bool get verticalVolumeBrightnessGesture =>
      defaultTargetPlatform != TargetPlatform.windows;

  /// 控制条音量/亮度滑杆（仅 Windows）。
  static bool get volumeBrightnessSliders =>
      defaultTargetPlatform == TargetPlatform.windows;

  /// 空格键播放/暂停（仅 Windows）。
  static bool get spaceKeyPlayPause =>
      defaultTargetPlatform == TargetPlatform.windows;

  /// 窗口全屏按钮（桌面三端）。
  static bool get windowFullscreenButton =>
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  /// 进入播放器时亮度跟随系统（手机/Windows，不强制覆盖系统亮度）。
  static bool get brightnessFollowsSystem =>
      isMobile || defaultTargetPlatform == TargetPlatform.windows;

  /// 进入播放器时的初始亮度。
  /// [current] 为当前实际亮度；[followSystem] 为真时采用当前值，否则采用 [fallback]。
  static double initialBrightness({
    required double current,
    required bool followSystem,
    double fallback = 0.8,
  }) {
    if (followSystem) {
      if (current.isNaN) return fallback;
      return current.clamp(0.0, 1.0);
    }
    return fallback;
  }

  /// 长按视频区临时 2× 倍速（手机 Android/iOS/HarmonyOS；TV/桌面不做）。
  static bool get mediaLongPressSpeedBoost => isMobile;

  /// 809：退出播放器后是否强制回竖屏——**只作用于手机形态**。
  ///
  /// 【809 真机回归】765 的 `restorePortraitAfterPlayer`（强制
  /// `[portraitUp]`）在 dispose 无条件调用，当时以为「TV 系统固定横屏、
  /// 请求被忽略无感」——实际 TV 版退出播放器**真的被转成竖屏**（盒子/TV
  /// 系统执行了该请求）。故按形态门控：手机（含鸿蒙平板）保留 765 修复；
  /// TV 模式与桌面一律不发竖屏请求。
  static bool shouldRestorePortraitAfterPlayer({required bool tvMode}) =>
      isMobile && !tvMode;
}
