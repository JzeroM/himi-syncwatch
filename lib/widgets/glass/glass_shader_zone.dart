import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 832：Windows 玻璃档位分区——「仅首页胶囊带 shader，其余零 shader」。
///
/// 背景（用户拍板，按 liquid_glass_widgets 官方 Windows 定位执行）：
/// - **根层**（`app.dart` 的 `LiquidGlassWidgets.wrap`）用
///   `GlassAdaptiveScope` 把全 Windows 钉在 `GlassQuality.minimal`
///   （BackdropFilter 磨砂、零 FragmentProgram）——页面首开不再有
///   shader 现场编译的嫌疑面（714 取证的 FXC 停顿源头）；
/// - **首页胶囊子树**（desktop_shell 的 4 处）再包一层本 zone 钉回
///   `GlassQuality.standard`（官方 Windows 档位：轻量单 pass 真折射）。
///
/// 机制：`GlassAdaptiveScope` 取**最近祖先**、不叠加（`maybeOf` 只读最近
/// 一份 data），子树包一层即可完全覆盖根层 ceiling——包文档明确支持
/// 「无视外层 ceiling 强制子树质量」这一用法。
///
/// 非 Windows 平台直接透传 child（不插入任何 scope），行为零变化。
class GlassShaderZone extends StatelessWidget {
  const GlassShaderZone({
    super.key,
    required this.child,
    this.quality = lg.GlassQuality.standard,
  });

  final Widget child;

  /// 子树钉死的质量档（默认 standard = 官方 Windows 轻量 shader 真折射）。
  final lg.GlassQuality quality;

  /// 是否处于需要档位分区的平台（Windows）。
  ///
  /// 测试用 `debugDefaultTargetPlatformOverride` 切换；不看
  /// `Platform.isWindows`，保证 widget 测试可在 Linux host 上模拟。
  static bool get isPartitionPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  Widget build(BuildContext context) {
    if (!isPartitionPlatform) return child;
    return lg.GlassAdaptiveScope(
      minQuality: quality,
      maxQuality: quality,
      initialQuality: quality,
      allowStepUp: false,
      child: child,
    );
  }
}
