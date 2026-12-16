import 'dart:math' as math;

/// 803：播放器亮度调节的**统一处理语义**（三端同源，纯函数可单测）。
///
/// ## 为什么需要曲线
///
/// 屏幕亮度（背光）低段的人眼感知差异被压缩：同样是 5% 的步进，80%→85%
/// 一眼能看出，10%→15% 几乎无感。用户反馈「亮度调节没多大变化」的另一半
/// 原因就在这里（另一半是基准写错，见各端实现）。本曲线在低段放大暗部
/// 变化、高段趋近线性：
///
/// ```
/// 滑杆 t   应用值 curve(t)
/// 0.10     0.059
/// 0.20     0.128
/// 0.35     0.251
/// 0.50     0.387
/// 0.75     0.651
/// 1.00     1.000
/// ```
///
/// 公式：`curve(t) = t * (0.55 + 0.45 * t)`（ease-in，端点 0/1 不动）。
///
/// ## 为什么不作用于 mpv 视频亮度
///
/// Windows Qt 走 mpv `brightness`（-100~+100，0=原始），它本身就是**相对
/// 亮度**、线性且低段无压缩，再叠曲线会让「50% 滑杆 ≠ 原始画面」，反而
/// 违反直觉。所以两端共享的是「同一套语义」（0~100%、起点=当前真实值、
/// 拖动必有可见变化、失败落日志），曲线只作用于屏幕背光路径。
///
/// 镜像实现：Kotlin `AndroidNativePlayerHost`（原生播放器 UI）里有一份同
/// 公式副本，`test/services/brightness_curve_test.dart` 以源码契约钉住。
class PlayerBrightness {
  const PlayerBrightness._();

  /// 屏幕亮度感知曲线（0~1 → 0~1）。
  static double curve(double t) {
    final v = t.clamp(0.0, 1.0);
    return v * (0.55 + 0.45 * v);
  }

  /// 滑杆值（0~1）→ mpv 视频亮度（-100~+100，50% = 原始亮度 0）。
  static int mpvBrightness(double t) {
    final v = t.clamp(0.0, 1.0);
    return ((v * 2.0 - 1.0) * 100.0).round();
  }

  /// 系统/窗口亮度（0~1）→ 滑杆值（0~1）——曲线反解（闭式解）。
  ///
  /// 用于「起点 = 当前真实亮度」：解 `v*(0.55+0.45v) = a` 得
  /// `v = (-0.55 + sqrt(0.3025 + 1.8a)) / 0.9`（Kotlin 侧同式）。
  static double sliderFromApplied(double applied) {
    final a = applied.clamp(0.0, 1.0);
    final v = (-0.55 + math.sqrt(0.3025 + 1.8 * a)) / 0.9;
    return v.clamp(0.0, 1.0);
  }
}
