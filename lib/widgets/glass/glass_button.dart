import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/gestures.dart'
    show PointerEnterEvent, PointerExitEvent, PointerHoverEvent;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/utils/motion.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/pressable_scale.dart';

/// 测试注入：覆盖「桌面端」判定（null = 按运行平台判定）。
/// 测试跑在 Linux 上，不覆盖的话桌面专属动效无法在单测中触发。
@visibleForTesting
bool? debugGlassDesktopOverride;

/// 是否启用桌面专属交互（磁吸 + 指针跟随高光）：
/// 仅 Windows 桌面端且非 TV 模式；手机/TV 完全无感、零开销。
bool _desktopEffectsEnabled(bool tvMode) {
  final desktop =
      debugGlassDesktopOverride ?? (!kIsWeb && Platform.isWindows);
  return desktop && !tvMode;
}

/// 三级玻璃按钮（701）：主按钮 / 次按钮 / 文字按钮。
///
/// ## 三档视觉（统一圆角 [radius]、字号 [fontSize]、按压反馈）
///
/// | 级别 | 表面 | 文字 |
/// |---|---|---|
/// | [GlassButtonLevel.primary] | 实心主题色渐变 + 同色投影 | 白色加粗 |
/// | [GlassButtonLevel.secondary] | 玻璃描边（半透明底 + 高光描边） | 主题正文色 |
/// | [GlassButtonLevel.text] | 无表面（纯文字） | 主题色 |
///
/// ## 交互
///
/// - 按压反馈统一走 [PressableScale]（缩放 + 果冻形变，参数三档一致）
/// - **桌面磁吸**（仅 Windows 非 TV）：鼠标靠近按钮轻微向光标偏移
///   （≤ [maxMagnetPull] px），移开时带轻微过冲弹回
/// - **指针跟随高光**（仅 Windows 非 TV）：玻璃表面高光斑随光标移动
///   （`RadialGradient` 中心偏移）
/// - 手机 / TV 不挂 `MouseRegion`，无任何悬停开销
///
/// ## 用法
///
/// ```dart
/// GlassButton.primary(label: '播放', icon: Icons.play_arrow, onPressed: _play);
/// GlassButton.secondary(label: '详情', onPressed: _detail);
/// GlassButton.text(label: '更多', onPressed: _more);
/// // 自定义内容：
/// GlassButton(level: GlassButtonLevel.primary, onPressed: _go, child: Row(...));
/// ```
class GlassButton extends ConsumerWidget {
  /// 通用形态：内容完全自定义（文字样式由调用方负责）。
  const GlassButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.level = GlassButtonLevel.primary,
    this.padding = defaultPadding,
    this.height,
    this.borderRadius,
  })  : label = null,
        icon = null,
        textStyle = null,
        assert(child != null);

  /// 主按钮：实心主题色渐变。
  GlassButton.primary({
    super.key,
    required this.onPressed,
    required String this.label,
    this.icon,
    this.textStyle,
    this.padding = defaultPadding,
    this.height,
    this.borderRadius,
  })  : level = GlassButtonLevel.primary,
        child = null;

  /// 次按钮：玻璃描边。
  GlassButton.secondary({
    super.key,
    required this.onPressed,
    required String this.label,
    this.icon,
    this.textStyle,
    this.padding = defaultPadding,
    this.height,
    this.borderRadius,
  })  : level = GlassButtonLevel.secondary,
        child = null;

  /// 文字按钮：无表面、主题色文字。
  GlassButton.text({
    super.key,
    required this.onPressed,
    required String this.label,
    this.icon,
    this.textStyle,
    this.padding = defaultPadding,
    this.height,
    this.borderRadius,
  })  : level = GlassButtonLevel.text,
        child = null;

  /// 三档统一高度（逻辑像素）。
  static const double standardHeight = 44;

  /// 三档统一圆角。
  static const double radius = 14;

  /// 三档统一字号。
  static const double fontSize = 15;

  /// 默认内边距。
  static const EdgeInsets defaultPadding =
      EdgeInsets.symmetric(horizontal: 20, vertical: 10);

  /// 桌面磁吸最大位移（px）。
  static const double maxMagnetPull = 3;

  /// 点击回调；null = 禁用（半透明、无按压反馈）。
  final VoidCallback? onPressed;

  /// 按钮级别（三档视觉）。
  final GlassButtonLevel level;

  /// 自定义内容（与 [label] 二选一）。
  final Widget? child;

  /// 文字标签（与 [child] 二选一）。
  final String? label;

  /// 标签前置图标（仅 [label] 形态）。
  final IconData? icon;

  /// 标签文字样式覆盖（默认按级别取色）。
  final TextStyle? textStyle;

  /// 内边距。
  final EdgeInsets padding;

  /// 按钮高度（默认 [standardHeight]）。
  final double? height;

  /// 圆角覆盖（默认 [radius]）。
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final enabled = onPressed != null;
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    final hoverEffects = _desktopEffectsEnabled(tvMode);
    final radius = borderRadius ?? BorderRadius.circular(GlassButton.radius);

    // 三档统一文字样式。
    final TextStyle style = textStyle ??
        switch (level) {
          GlassButtonLevel.primary => const TextStyle(
              color: Colors.white,
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
            ),
          GlassButtonLevel.secondary => TextStyle(
              color: theme.colorScheme.onSurface,
              fontSize: fontSize,
              fontWeight: FontWeight.w500,
            ),
          GlassButtonLevel.text => TextStyle(
              color: theme.colorScheme.primary,
              fontSize: fontSize,
              fontWeight: FontWeight.w500,
            ),
        };

    final Widget content;
    if (child != null) {
      content = child!;
    } else {
      final labelRow = <Widget>[
        if (icon != null) Icon(icon, size: 18, color: style.color),
        if (icon != null && label != null) const SizedBox(width: 8),
        if (label != null) Text(label!, style: style),
      ];
      content = Row(mainAxisSize: MainAxisSize.min, children: labelRow);
    }

    // 三档表面：primary 实心渐变 / secondary 玻璃描边 / text 无表面。
    final BoxDecoration? decoration = switch (level) {
      GlassButtonLevel.primary => BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              theme.colorScheme.primary,
              Color.lerp(theme.colorScheme.primary, Colors.black, 0.28)!,
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: theme.colorScheme.primary.withValues(alpha: 0.30),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
      GlassButtonLevel.secondary => BoxDecoration(
          borderRadius: radius,
          color: Colors.white.withValues(alpha: 0.06),
          border: Border.all(color: GlassConfig.rimColor, width: 1),
        ),
      GlassButtonLevel.text => null,
    };

    Widget body = _HoverSurface(
      hoverEffects: hoverEffects,
      decoration: decoration,
      borderRadius: radius,
      padding: padding,
      height: height ?? GlassButton.standardHeight,
      child: content,
    );
    if (!enabled) {
      body = Opacity(opacity: 0.5, child: body);
    }
    return PressableScale(
      onTap: onPressed,
      enabled: enabled,
      // 三档统一按压反馈。
      pressedScale: 0.96,
      squash: 0.04,
      child: body,
    );
  }
}

/// 三档按钮级别。
enum GlassButtonLevel {
  /// 主按钮：实心主题色渐变。
  primary,

  /// 次按钮：玻璃描边。
  secondary,

  /// 文字按钮：无表面。
  text,
}

/// 桌面磁吸 + 指针跟随高光表面（701）。
///
/// [hoverEffects] 为 false（手机 / TV）时**直接渲染静态表面**：不挂
/// `MouseRegion`、不挂 `AnimatedContainer`、不画高光——零开销。
class _HoverSurface extends StatefulWidget {
  const _HoverSurface({
    required this.hoverEffects,
    required this.decoration,
    required this.borderRadius,
    required this.padding,
    required this.height,
    required this.child,
  });

  final bool hoverEffects;
  final BoxDecoration? decoration;
  final BorderRadius borderRadius;
  final EdgeInsets padding;
  final double height;
  final Widget child;

  @override
  State<_HoverSurface> createState() => _HoverSurfaceState();
}

class _HoverSurfaceState extends State<_HoverSurface> {
  /// 光标在按钮内的局部坐标（悬停时）。
  Offset _local = Offset.zero;
  bool _hovering = false;

  void _onHover(PointerHoverEvent event) {
    setState(() {
      _local = event.localPosition;
      _hovering = true;
    });
  }

  void _onEnter(PointerEnterEvent event) {
    setState(() {
      _local = event.localPosition;
      _hovering = true;
    });
  }

  void _onExit(PointerExitEvent event) {
    if (_hovering) {
      setState(() {
        _hovering = false;
        _local = Offset.zero;
      });
    }
  }

  Size? get _size {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size : null;
  }

  /// 磁吸目标位移：向光标偏移（≤ [GlassButton.maxMagnetPull] px）。
  Offset get _magnetOffset {
    final size = _size;
    if (!_hovering || size == null || size.isEmpty) return Offset.zero;
    final dx = (_local.dx / size.width - 0.5) * 2 * GlassButton.maxMagnetPull;
    final dy = (_local.dy / size.height - 0.5) * 2 * GlassButton.maxMagnetPull;
    return Offset(
      dx.clamp(-GlassButton.maxMagnetPull, GlassButton.maxMagnetPull),
      dy.clamp(-GlassButton.maxMagnetPull, GlassButton.maxMagnetPull),
    );
  }

  /// 高光斑中心：跟随光标（-1..1 归一化）。
  Alignment get _highlightCenter {
    final size = _size;
    if (!_hovering || size == null || size.isEmpty) return Alignment.center;
    return Alignment(
      ((_local.dx / size.width) * 2 - 1).clamp(-1.0, 1.0),
      ((_local.dy / size.height) * 2 - 1).clamp(-1.0, 1.0),
    );
  }

  Widget _surface() {
    Widget inner = Padding(padding: widget.padding, child: widget.child);
    if (widget.hoverEffects && _hovering) {
      // 指针跟随高光（RadialGradient 偏移）：铺在表面之上、文字之下。
      final highlight = IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: _highlightCenter,
              radius: 0.75,
              colors: const [Color(0x2EFFFFFF), Color(0x00FFFFFF)],
            ),
          ),
        ),
      );
      inner = Stack(children: [
        Positioned.fill(
          child: ClipRRect(borderRadius: widget.borderRadius, child: highlight),
        ),
        inner,
      ]);
    }
    final decoration = widget.decoration;
    if (decoration != null) {
      inner = DecoratedBox(decoration: decoration, child: inner);
    }
    return SizedBox(height: widget.height, child: Center(widthFactor: 1, child: inner));
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.hoverEffects) {
      // 手机 / TV：静态表面，零悬停开销。
      return _surface();
    }
    final magnet = _magnetOffset;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: _onEnter,
      onHover: _onHover,
      onExit: _onExit,
      child: AnimatedContainer(
        // 悬停跟手；移开用带回弹曲线弹回。
        duration: Motion.of(context, const Duration(milliseconds: 120)),
        curve: _hovering ? Curves.easeOut : MotionCurve.pressOut,
        transform: Matrix4.translationValues(magnet.dx, magnet.dy, 0),
        child: _surface(),
      ),
    );
  }
}
