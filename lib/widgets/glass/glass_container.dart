import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/glass/scroll_glass_scope.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 液态玻璃面板（适配层）。
///
/// 开启时：以 liquid_glass_widgets 的真折射玻璃为底（磨砂/厚度/色散等
/// 参数由设置页滑杆经 GlassTheme 全局调节），叠加本层的半透明着色渐变、
/// 高光描边与悬浮投影；设置中关闭 `glassUi` 后降级为约 90% 透明的
/// 着色底（无模糊/折射），调用方 API 与旧版保持一致。
///
/// 714（W3）：**桌面端改回原生磨砂玻璃**。
///
/// 背景（真机 713/714 取证）：「窗口秒出但内容等 ~10 秒」的黑箱 =
/// Windows 首帧光栅化时 FXC 现场编译 liquid_glass_widgets 1.25.2 的
/// FragmentProgram（GLSL→HLSL→DXBC 两段翻译，单核打满、GPU 0%、每次
/// 冷启动重编）。而这套真折射管线在桌面端并**不是必需**——
/// v1.6.33（用户确认「首启很快」）的桌面玻璃本就是
/// [BackdropFilter] 模糊 + 饱和度矩阵（零 shader、驱动原生、瞬时就绪）。
///
/// 现在桌面三端回到那条路径：观感 = 原版磨砂玻璃（模糊 σ=20 + 饱和
/// 1.6，见 [GlassConfig.filter]），代价从「~10 秒编译」降到「0」。
/// 手机/TV/鸿蒙保持 1.25.2 真折射（酷安式水滴只在那里需要）。
/// 800：亮色玻璃的包内折射体默认预设 `ios27Light` 带 53% 白底
///（`glassColor: 0x87F8F8F8`），叠上外层白膜后胶囊/顶栏仍显白。显式传入
/// 适度白膜覆盖（16% 白，802 加回体感），保留折射/厚度/饱和度/rim 等全部光学参数。
final lg.LiquidGlassSettings kLightGlassPackageSettings =
    lg.GlassThemeSettings.ios27Light
        .copyWith(glassColor: const Color(0x29FFFFFF))
        .applyTo(const lg.LiquidGlassSettings());

/// 808：**强制原生磨砂作用域**（代码级定向，不是设置开关）。
///
/// 作用域内的 [GlassContainer] 跳过 `lg.GlassContainer` 折射管线、改走
/// 714 W3 的 `BackdropFilter` 原生磨砂分支（σ=20 + 饱和 1.6，驱动原生、
/// **零 FragmentProgram 编译**）。观感上保留磨砂模糊与着色/描边/投影，
/// 只丢折射细节。
///
/// 【为什么只给房间面板】3~4 秒的「首次开房间卡」是 Windows FXC 现场
/// 编译玻璃着色器的签名（只卡首次 = 编译结果被缓存；713 实测秒级到十
/// 秒级）。房间面板首开才画、变体与启动预热画的不完全一致，现场编译
/// 落在进房瞬间。定向降级后房间面板零编译；其他页面仍用折射（预热已
/// 覆盖，无现场编译）。
///
/// 非 Windows 不消费本作用域（移动端/鸿蒙保持折射观感）。
class NativeFrostedScope extends InheritedWidget {
  const NativeFrostedScope({super.key, required super.child});

  /// 作用域内为 true；无作用域返回 null。
  static bool? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NativeFrostedScope>() != null
          ? true
          : null;

  @override
  bool updateShouldNotify(NativeFrostedScope oldWidget) => false;
}

class GlassContainer extends ConsumerWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
    this.tint = GlassConfig.panelTint,
    this.fallbackColor = GlassConfig.fallbackColor,
    this.showShadow = true,
    this.popup = false,
    this.degradeWhileScrolling = false,
    this.solidSurface = false,
  });

  /// 桌面端是否改用原生磨砂玻璃（跳过 1.25.2 折射管线 = 零着色器编译）。
  ///
  /// 注入点（测试用）；缺省按平台判定。
  ///
  /// 784：**Windows 对齐手机**——不再走磨砂捷径，回归包折射管线（上游
  /// Windows 官方档位：`GlassQuality.standard` 轻量 shader 真玻璃，
  /// premium 由引擎自动封顶）。macOS/Linux 暂维持原生磨砂（本期范围外）；
  /// 测试环境（Linux host）因此仍走磨砂路径（widget 测试无 shader 运行环境）。
  static bool Function()? desktopNativeGlassOverride;

  static bool useDesktopNativeGlass() {
    final override = desktopNativeGlassOverride;
    if (override != null) return override();
    if (kIsWeb) return false;
    return Platform.isMacOS || Platform.isLinux;
  }

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final BorderRadius borderRadius;
  final Color tint;

  /// 关闭玻璃后的降级底色（弹层传 [GlassConfig.popupFallback]
  /// 保持 94% 不透明压住背景）。
  final Color fallbackColor;

  /// 是否绘制悬浮投影（顶栏等贴边胶囊传 false，避免黑影）。
  final bool showShadow;

  /// **播放器弹层深色磨砂**变体（仅播放器内的弹出面板使用）。
  ///
  /// 587 由 585 纯白 → 586 暖白 → 深色磨砂。与顶/底栏同族的近黑叠色
  /// （65%）+ 白描边 + 重投影，**走与全局玻璃同一条折射管线**（
  /// `glassUi` 开启时是真·实时折射模糊，关闭时降级为实色深底），
  /// 白字由调用方配套。旧实现（浅色分支）在关闭玻璃时也强制浅底、
  /// 且不参与折射管线，反而与全局降级不一致且完全盖死磨砂。
  final bool popup;

  /// 687：滚动中降级为纯色（停止 120ms 后恢复真折射）。
  ///
  /// 【为什么需要】真折射管线每帧都要重新采样背景纹理——列表滚动时
  /// 每个玻璃项每帧重采样，中低端设备明显掉帧、拖动发涩。滚动中用户
  /// 看不清折射细节，此时降级视觉几乎无差，却能省掉大部分 GPU 开销。
  ///
  /// 只在**列表内的玻璃项**打开（配合外层 [ScrollGlassScope]）；
  /// 顶栏/底栏/弹层等固定元素保持 true 折射。
  final bool degradeWhileScrolling;

  /// 703b：**内容层滚动卡片 = 零 shader 实底**（example 同款配方：
  /// 「Scrolling content cards use GlassSurfaceStyle.solid (zero shader
  /// cost)」，酷安同准则「玻璃只给浮层，内容层不用」）。
  ///
  /// 跳过包折射管线（滚动时不再逐帧重采样背景 → 中端 GPU 滚动流畅），
  /// 保留着色渐变/白纱/描边/投影观感（与玻璃态几乎无差）。
  /// 弹层/顶栏/操作条等**浮层不传**，保持真液态玻璃。
  final bool solidSurface;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsGlass =
        ref.watch(settingsProvider.select((s) => s.glassUi));
    // 滚动中降级：玻璃开关仍开着，但本帧按纯色渲染。
    final scrollingDegrade =
        degradeWhileScrolling && ScrollGlassIndicator.of(context);
    final glassEnabled = settingsGlass && !scrollingDegrade;
    // 703b：真折射 = 玻璃开 && 非滚动降级 && 非实底（内容层 solidSurface
    // 跳过包折射管线 = 零 shader，观感由本层渐变/白纱/描边/投影承担）。
    // 714（W3）：桌面端一律跳过折射管线——改用下方原生磨砂分支。
    // 808：作用域内强制原生磨砂（房间面板定向降级，见 NativeFrostedScope）。
    final forceNativeFrosted =
        defaultTargetPlatform == TargetPlatform.windows &&
            NativeFrostedScope.maybeOf(context) == true;
    final useDesktopNative =
        forceNativeFrosted || GlassContainer.useDesktopNativeGlass();
    final useRefraction =
        glassEnabled && !solidSurface && !useDesktopNative;
    // 795：亮色系 —— 浅色玻璃膜 / 白底弹层 / 深色细描边；暗色系保持原值。
    final hc = HimiColors.of(context);
    final light = !hc.isDark;
    // iOS 用更淡的默认着色（自定义 tint 不覆盖）→ 背景更透。
    final isDefaultTint = tint == GlassConfig.panelTint;
    // 799：暗色 Android/Windows 默认膜改用更透的 hc.glassTint（8%）；
    // iOS 保留包内更淡档（5%）。亮色两平台统一 hc.glassTint（8%）。
    final effectiveTint = isDefaultTint
        ? (light
            ? hc.glassTint
            : (defaultTargetPlatform == TargetPlatform.iOS
                ? GlassConfig.panelTintIos
                : hc.glassTint))
        : tint;
    final effectiveFallback = fallbackColor == GlassConfig.fallbackColor
        ? hc.fallbackColor
        : fallbackColor;

    Widget content = DecoratedBox(
      decoration: BoxDecoration(
        // 关闭玻璃时：弹层降级为实色底，普通容器降级为 fallbackColor。
        color: glassEnabled
            ? null
            : (popup
                ? (light ? hc.popupBg : GlassConfig.playerPanelBase)
                : effectiveFallback),
        gradient: glassEnabled
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                // 弹层：暗色系深色磨砂三段渐变；亮色系白底柔和渐变。
                colors: popup
                    ? (light
                        ? [
                            Colors.white,
                            hc.popupBg,
                            Color.lerp(hc.popupBg, hc.inputFill, 0.5)!,
                          ]
                        : const [
                            GlassConfig.playerPanelTop,
                            GlassConfig.playerPanelBase,
                            GlassConfig.playerPanelBottom,
                          ])
                    : (light && isDefaultTint
                        ? [
                            // 802：亮色玻璃「顶部高光 14% → 白膜 → 渐透」——
                            // 靠高光/折射/描边显玻璃质感，膜度回到可见体感。
                            Colors.white.withValues(alpha: 0.14),
                            effectiveTint,
                            effectiveTint.withValues(
                                alpha: effectiveTint.a * 0.58),
                          ]
                        : [
                            Color.lerp(effectiveTint, Colors.white, 0.06)!,
                            effectiveTint,
                            effectiveTint.withValues(
                                alpha: effectiveTint.a * 0.72),
                          ]),
              )
            : null,
        borderRadius: borderRadius,
        // 普通玻璃开启时不加本层白描边：包折射管线自带菲涅尔高光边缘，
        // 双描边会压灰、破坏 Kyant 镜片观感；纯色/实底态才需要边线定界。
        // 弹层必须靠描边定界，开关玻璃都保留（亮色系用深色细边）。
        border: popup
            ? Border.all(
                color: light ? hc.border : GlassConfig.playerPanelRim)
            : (useRefraction
                ? null
                : Border.all(color: light ? hc.border : GlassConfig.rimColor)),
      ),
      child: Builder(
        builder: (ctx) {
          final body = Padding(
            padding: padding ?? EdgeInsets.zero,
            child: child,
          );
          if (popup) return body;
          // 700（背景修正·规格 3）：卡片浮起——暗色系非弹层玻璃面统一叠
          // 6% 白纱（[kCardLiftVeil]）；亮色系不叠白纱（已是不透明白底）。
          return DecoratedBox(
            decoration: BoxDecoration(
              color: hc.cardVeil,
              borderRadius: borderRadius,
            ),
            child: body,
          );
        },
      ),
    );

    if (useRefraction) {
      // 真折射液态玻璃底（liquid_glass_widgets）：磨砂/厚度/色散等
      // 由设置页滑杆经 GlassTheme 全局调节（见 glass_tuning.dart）；
      // 原「模糊+饱和 BackdropFilter」由包内折射管线取代。
      content = lg.GlassContainer(
        shape: lg.LiquidRoundedSuperellipse(
          borderRadius: borderRadius.topLeft.x,
        ),
        settings: light ? kLightGlassPackageSettings : null,
        child: content,
      );
    } else if (useDesktopNative && glassEnabled) {
      // 714（W3）：桌面端原生磨砂玻璃——v1.6.33 同款路径。
      // [BackdropFilter] 模糊 + 饱和度矩阵由驱动原生完成（零 FragmentProgram
      // 编译），启动即就绪；观感 = Cocoa 风格毛玻璃（σ=20 / 饱和 1.6）。
      content = BackdropFilter(
        filter: GlassConfig.filter(),
        child: content,
      );
    }

    content = ClipRRect(borderRadius: borderRadius, child: content);

    // 悬浮投影画在裁剪层之外，避免被 ClipRRect 吃掉。
    // 弹层无论玻璃开关都要投影：深底浮在视频上靠投影分离层次。
    if ((glassEnabled || popup) && showShadow) {
      content = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: light
              ? [
                  BoxShadow(
                    color: hc.shadow,
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ]
              : (popup
                  ? GlassConfig.playerPanelShadow
                  : GlassConfig.panelShadow),
        ),
        child: content,
      );
    }

    if (margin != null) {
      content = Padding(padding: margin!, child: content);
    }
    return content;
  }
}

/// 页面顶栏背景玻璃条，配合 `extendBodyBehindAppBar` 与透明 AppBar 使用。
///
/// 开启液态玻璃时走包内真折射管线；关闭后仍保留普通磨砂模糊
/// （[BackdropFilter] + 饱和度增强），与其他面板关闭后的纯色降级不同。
class GlassBackdrop extends ConsumerWidget {
  const GlassBackdrop({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glassEnabled = ref.watch(settingsProvider.select((s) => s.glassUi));

    final hc = HimiColors.of(context);
    final light = !hc.isDark;
    Widget surface() => DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              // 799：亮/暗顶栏统一走各自 glassTint → glassTintSoft（8%→5%）。
              colors: [hc.glassTint, hc.glassTintSoft],
            ),
            border: Border(
              bottom: BorderSide(
                  color: light ? hc.border : GlassConfig.rimColor, width: 1),
            ),
          ),
          child: const SizedBox.expand(),
        );

    if (!glassEnabled || GlassContainer.useDesktopNativeGlass()) {
      // 714（W3）：桌面端走原生磨砂（同 GlassContainer）；关闭玻璃时
      // 也保留磨砂（该组件关闭后本就与面板的实色降级不同）。
      return ClipRect(
        child: BackdropFilter(
          filter: GlassConfig.filter(),
          child: surface(),
        ),
      );
    }

    return ClipRect(
      child: lg.GlassContainer(
        shape: const lg.LiquidRoundedSuperellipse(borderRadius: 0),
        settings: light ? kLightGlassPackageSettings : null,
        child: surface(),
      ),
    );
  }
}

/// 面板高光描边：外圈亮线（顶部更亮、向下渐隐）+ 内圈暗线，模拟玻璃厚度折射。
class GlassRimPainter extends CustomPainter {
  const GlassRimPainter(this.borderRadius);

  final BorderRadius borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;

    // 外圈亮边
    final highlight = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [GlassConfig.highlightTop, GlassConfig.highlightBottom],
      ).createShader(rect);
    canvas.drawRRect(borderRadius.toRRect(rect).deflate(0.5), highlight);

    // 内圈玻璃厚度暗线
    final inner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = GlassConfig.innerRimColor;
    canvas.drawRRect(borderRadius.toRRect(rect).deflate(1.5), inner);
  }

  @override
  bool shouldRepaint(covariant GlassRimPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius;
}
