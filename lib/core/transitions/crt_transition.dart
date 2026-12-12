import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 706：**CRT 老电视**转场（仅播放器）——用户定制特效。
///
/// **766：收敛为只在退出播放器用**（拍板「CRT 老电视转场改成只在退出
/// 播放器用」）——路由进场不再播开机段（改纯淡入 150ms，见 router.dart），
/// 退出走 [_CrtFrameView] 关机段（player_screen `_crtClosing` 叠层）。
/// 开机段实现保留（`.open` 未接线，测试覆盖语义表）。
///
/// ## 进场（开机）约 520ms
///
/// | 段 | 时程 | 画面 | 白光 |
/// |---|---|---|---|
/// | 亮点 | 0–12% | 全黑 | 中央横点横向拉伸到满宽 |
/// | 亮线闪 | 12–20% | 全黑 | 满宽亮线亮度拉满 + 光晕 |
/// | 拉开 | 20–88% | `scaleY 0→1` 自中线上下展开 | 亮线随展开淡出 |
/// | 余辉 | 88–100% | 全幅 | 极淡白光一闪即逝 |
///
/// ## 退场（关机）约 380ms
///
/// | 段 | 时程 | 画面 | 白光 |
/// |---|---|---|---|
/// | 压扁 | 0–55% | `scaleY 1→0` 向中间收拢 | 画面高亮压缩感（亮屏） |
/// | 聚线 | 55–85% | 满宽亮线 + 强光晕 | 亮线 |
/// | 收灭 | 85–100% | 亮线收缩成中心一点 → 全黑 | 点灭 |
///
/// ## 设计约束
///
/// - **纯 Widget 层**（`Transform.scale` + 渐变光带），零 shader，任何机型同款；
/// - 系统「减少动画」→ 纯淡入 120ms（无障碍恒优先）；
/// - 播放器路由页面用 `.open`，反向用 `.close`（配合宿主「先播完再 pop」）。
class CrtTransition extends StatefulWidget {
  /// 进场（开机）。
  const CrtTransition.open({super.key, required this.child, this.tvMode = false})
      : opening = true;

  /// 退场（关机）。
  const CrtTransition.close({
    super.key,
    required this.child,
    this.tvMode = false,
  })  : opening = false,
        assert(true);

  final Widget child;

  /// TV 模式：动效幅度略收（老电视特效对电视屏过拟合）。
  final bool tvMode;

  /// true = 开机，false = 关机。
  final bool opening;

  /// 开机总时长。
  static const Duration openDuration = Duration(milliseconds: 520);

  /// 关机总时长。
  static const Duration closeDuration = Duration(milliseconds: 380);

  /// 减少动画时的淡入时长。
  static const Duration reducedDuration = Duration(milliseconds: 120);

  /// 开机各段分界（占总时长比例）。
  static const double openDotEnd = 0.12;
  static const double openLineEnd = 0.20;
  static const double openExpandEnd = 0.88;

  /// 关机各段分界。
  static const double closeSquashEnd = 0.55;
  static const double closeLineEnd = 0.85;

  @override
  State<CrtTransition> createState() => _CrtTransitionState();
}

class _CrtTransitionState extends State<CrtTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.opening
          ? CrtTransition.openDuration
          : CrtTransition.closeDuration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced != _reduced) {
      _reduced = reduced;
      _controller.duration = reduced
          ? CrtTransition.reducedDuration
          : (widget.opening
              ? CrtTransition.openDuration
              : CrtTransition.closeDuration);
    }
    if (!_controller.isAnimating && _controller.value == 0) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_reduced) {
      // 无障碍：纯淡入，不缩放/不闪光。
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: _controller,
          curve: Curves.easeOut,
        ),
        child: widget.child,
      );
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value.clamp(0.0, 1.0);
        final frame = widget.opening ? _openFrame(t) : _closeFrame(t);
        return _CrtFrameView(frame: frame, child: child!);
      },
      child: widget.child,
    );
  }

  /// 开机进度 → 帧参数。
  _CrtFrame _openFrame(double t) {
    const dotEnd = CrtTransition.openDotEnd;
    const lineEnd = CrtTransition.openLineEnd;
    const expandEnd = CrtTransition.openExpandEnd;
    // 画面纵向开合：前 20% 全收（只看得见亮线），20%→88% 上下拉开。
    double scaleY;
    if (t < lineEnd) {
      scaleY = 0.0;
    } else if (t < expandEnd) {
      final p = (t - lineEnd) / (expandEnd - lineEnd);
      scaleY = Curves.easeOutCubic.transform(p);
    } else {
      scaleY = 1.0;
    }
    // 亮线：0→12% 横向拉出；12%→88% 随拉开淡出；末尾余辉。
    double lineOpacity;
    double lineWidth;
    if (t < dotEnd) {
      final p = t / dotEnd;
      lineWidth = (0.12 + 0.88 * Curves.easeOut.transform(p)).clamp(0.0, 1.0);
      // 首帧即要有可见亮点（t=0 也不能是 0 透明）。
      lineOpacity = (0.45 + 0.55 * p).clamp(0.0, 1.0);
    } else if (t < expandEnd) {
      final p = (t - lineEnd) / (expandEnd - lineEnd);
      lineWidth = 1.0;
      lineOpacity = (1 - p).clamp(0.0, 1.0);
    } else {
      // 余辉：极淡白光一闪即逝。
      final p = (t - expandEnd) / (1 - expandEnd);
      lineWidth = 1.0;
      lineOpacity = (1 - p) * 0.30;
    }
    // 亮线粗细：亮点段极细，拉满后 3px 上下。
    final lineThickness = t < dotEnd ? 1.2 + 2.0 * (t / dotEnd) : 3.0;
    // 画面亮屏闪光（CRT 接通瞬间过曝）：12%→35% 由亮到正常。
    final brightness = t < lineEnd
        ? 0.0
        : t < 0.35
            ? (1 - (t - lineEnd) / (0.35 - lineEnd)) * 0.55
            : 0.0;
    return _CrtFrame(
      scaleY: scaleY,
      lineOpacity: lineOpacity,
      lineWidth: lineWidth,
      lineThickness: lineThickness,
      flash: brightness,
      dotPhase: t < dotEnd ? t / dotEnd : 1.0,
    );
  }

  /// 关机进度 → 帧参数（反向三步）。
  _CrtFrame _closeFrame(double t) {
    const squashEnd = CrtTransition.closeSquashEnd;
    const lineEnd = CrtTransition.closeLineEnd;
    double scaleY;
    if (t < squashEnd) {
      final p = t / squashEnd;
      scaleY = 1 - Curves.easeInCubic.transform(p);
    } else if (t >= lineEnd) {
      scaleY = 0.0;
    } else {
      scaleY = 0.0;
    }
    // 亮线：压扁中逐步显现（画面压缩高亮）；聚线后满亮；末段横向收灭。
    double lineOpacity;
    double lineWidth;
    if (t < squashEnd) {
      final p = t / squashEnd;
      // 越压越亮；接近压扁时最亮。
      lineOpacity = Curves.easeIn.transform(p) * 0.85;
      lineWidth = 0.15 + 0.85 * Curves.easeOut.transform(p);
    } else if (t < lineEnd) {
      final p = (t - squashEnd) / (lineEnd - squashEnd);
      lineOpacity = 1.0;
      lineWidth = 1.0 - 0.35 * p;
    } else {
      // 收灭：横向收缩到中心一点。
      final p = (t - lineEnd) / (1 - lineEnd);
      lineOpacity = (1 - p).clamp(0.0, 1.0);
      lineWidth = 0.65 * (1 - Curves.easeInCubic.transform(p));
    }
    final lineThickness = t < squashEnd ? 2.0 + 2.5 * (t / squashEnd) : 4.5;
    // 压缩高亮：压扁段整体提亮（CRT 关电时的白闪）。
    final flash = t < squashEnd
        ? Curves.easeIn.transform(t / squashEnd) * 0.35
        : (t < lineEnd ? 0.35 * (1 - (t - squashEnd) / (lineEnd - squashEnd)) : 0.0);
    return _CrtFrame(
      scaleY: scaleY,
      lineOpacity: lineOpacity,
      lineWidth: lineWidth,
      lineThickness: lineThickness,
      flash: flash,
      dotPhase: 0,
    );
  }
}

/// 帧参数包（纯数据，便于单测）。
class _CrtFrame {
  const _CrtFrame({
    required this.scaleY,
    required this.lineOpacity,
    required this.lineWidth,
    required this.lineThickness,
    required this.flash,
    required this.dotPhase,
  });

  /// 画面纵向缩放（0 = 一条线，1 = 全幅）。
  final double scaleY;

  /// 白光不透明度。
  final double lineOpacity;

  /// 白光横向宽度比例（0→1）。
  final double lineWidth;

  /// 白光粗细（逻辑像素）。
  final double lineThickness;

  /// 全屏白闪强度（0→1）。
  final double flash;

  /// 亮点段进度（0→1，1 = 已拉伸为满宽亮线）。
  final double dotPhase;
}

class _CrtFrameView extends StatelessWidget {
  const _CrtFrameView({required this.frame, required this.child});

  final _CrtFrame frame;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scaleY = frame.scaleY;
    // 画面：沿中线上下开合（开机从 0 拉开 / 关机收到 0）。
    final content = scaleY <= 0.001
        ? const SizedBox.expand(child: ColoredBox(color: Colors.black))
        : Transform.scale(
            scaleY: scaleY,
            alignment: Alignment.center,
            child: child,
          );

    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        content,
        // 白光带（横穿屏幕中线；随开合淡出/显现）。
        if (frame.lineOpacity > 0.001)
          Center(
            child: IgnorePointer(
              child: FractionallySizedBox(
                widthFactor: frame.lineWidth.clamp(0.0, 1.0),
                child: Container(
                  key: const ValueKey('crtScanLine'),
                  height: frame.lineThickness,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(
                      alpha: frame.lineOpacity.clamp(0.0, 1.0),
                    ),
                    borderRadius: BorderRadius.circular(frame.lineThickness),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.white.withValues(
                          alpha: frame.lineOpacity.clamp(0.0, 1.0) * 0.85,
                        ),
                        blurRadius: 18 * math.max(0.3, frame.lineOpacity),
                        spreadRadius: 4,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        // 全屏白闪（开机过曝 / 关机压缩高亮）。
        if (frame.flash > 0.001)
          IgnorePointer(
            child: ColoredBox(
              color: Colors.white.withValues(
                alpha: frame.flash.clamp(0.0, 1.0),
              ),
            ),
          ),
      ],
    );
  }
}
