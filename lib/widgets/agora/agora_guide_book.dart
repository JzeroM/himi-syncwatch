import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/widgets/agora/agora_book_cover.dart';
import 'package:himi_syncwatch/widgets/agora/agora_book_page.dart';
import 'package:himi_syncwatch/widgets/agora/agora_book_palette.dart';
import 'package:himi_syncwatch/widgets/agora/agora_book_quill.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import '../../core/ui_tokens.dart';

export 'agora_book_page.dart' show AgoraGuideStep, agoraGuideSteps;

Matrix4 agoraPageTurnTransform(double progress) {
  final p = progress.clamp(0.0, 1.0);
  final eased = Curves.easeInOutCubic.transform(p);
  final angle = eased * math.pi * 0.49;
  final lift = math.sin(math.pi * p);
  return Matrix4.identity()
    ..setEntry(3, 2, 0.00055)
    ..rotateY(angle)
    ..rotateZ(-0.012 * lift);
}

typedef AgoraBookExtraPageBuilder = Widget Function(
  BuildContext context,
  AgoraBookPalette palette,
  int index,
  int total,
);

class AgoraGuideBook extends StatefulWidget {
  const AgoraGuideBook({
    super.key,
    this.steps = agoraGuideSteps,
    this.extraPageBuilder,
    this.onImageTap,
    this.tone,
    this.resetSignal,
    this.onPagePosition,
  });

  final List<AgoraGuideStep> steps;
  final AgoraBookExtraPageBuilder? extraPageBuilder;
  final ValueChanged<String>? onImageTap;

  /// 721：页位信号（**连续值** 0..页数-1，封面=0）——翻页动画/拖拽进行
  /// 中逐帧上报，顶栏进度点据此连续滑动（「跟随翻页对应移动」）。
  final ValueChanged<double>? onPagePosition;

  /// 698 N48：书皮跟随背景色（海报色调源 heroToneProvider）。
  final Color? tone;

  /// 687：外部重置信号——值变化时书本**回到合上封面**。
  ///
  /// 【为什么用信号而不是换 key】换 key 会销毁重建整个 State：封面
  /// 6 处 `BoxShadow` 重新离屏渲染、4 页内容全部重建、颜色动画白跑
  /// 320ms。安卓真机切标签卡顿的主因就是这个。
  final ValueListenable<int>? resetSignal;

  @override
  State<AgoraGuideBook> createState() => _AgoraGuideBookState();
}

class _AgoraGuideBookState extends State<AgoraGuideBook>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flip;
  int _index = -1;
  int? _target;
  bool _forward = true;
  double _bookWidth = 320;
  double _dragDx = 0;
  int? _dragTarget;

  bool get _busy => _target != null;

  int get _pageCount =>
      widget.steps.length + (widget.extraPageBuilder == null ? 0 : 1);

  @override
  void initState() {
    super.initState();
    _flip = AnimationController(vsync: this);
    // 721：翻页动画/拖拽逐帧驱动页位信号（顶栏进度点连续跟随）。
    _flip.addListener(_notifyPosition);
    // 689：**首次构建直接把 begin 设成目标色**。
    //
    // `ColorTween(begin: null, end: X)` 会让 `TweenAnimationBuilder` 从
    // null 开始插值 → 每次进入声网页都白跑 320ms 颜色动画（整本书每帧
    // 重建 + `AgoraBookPalette.fromAccent` 每帧重算），这就是「切到声网
    // 标签卡一下」的**主要原因**。begin == end 时动画无变化，零开销。
    _accentTween = ColorTween(
      begin: _accentTarget,
      end: _accentTarget,
    );
    widget.resetSignal?.addListener(_handleReset);
  }

  @override
  void didUpdateWidget(AgoraGuideBook old) {
    super.didUpdateWidget(old);
    if (old.resetSignal != widget.resetSignal) {
      old.resetSignal?.removeListener(_handleReset);
      widget.resetSignal?.addListener(_handleReset);
    }
    // 687：只有主题色**真的变了**才重启动画。
    //
    // 旧实现每次 build 都新建 `ColorTween`，`TweenAnimationBuilder` 会
    // 从当前值再跑一遍 320ms → 整本书每帧重建、`AgoraBookPalette.
    // fromAccent` 每帧重算（切标签卡顿的第二个来源）。
    if (old.tone != widget.tone) {
      _accentTween = ColorTween(begin: _accent, end: _accentTarget);
    }
  }

  /// 687：外部重置 → 回到合上封面（**不销毁重建**）。
  void _handleReset() {
    if (!mounted) return;
    _flip.stop();
    setState(() {
      _index = -1;
      _target = null;
      _dragDx = 0;
      _dragTarget = null;
      _flip.value = 0;
    });
    _notifyPosition();
  }

  /// 721：当前页位（连续值）——封面=0、页 i=i；翻页中在起止页间插值。
  double get _pagePosition {
    double norm(int i) => i.clamp(0, _pageCount - 1).toDouble();
    final from = norm(_index);
    final target = _target;
    if (target == null) return from;
    final progress = _forward ? _flip.value : 1 - _flip.value;
    return from + (norm(target) - from) * progress;
  }

  void _notifyPosition() {
    widget.onPagePosition?.call(_pagePosition);
  }

  /// 当前主题色（动画中间值，供下次 `ColorTween` 的起点）。
  Color get _accent =>
      _accentTween.evaluate(AlwaysStoppedAnimation(1)) ??
      AgoraBookPalette.defaultAccent;

  /// 目标色（698 N48：背景色调源）。
  Color get _accentTarget => widget.tone ?? AgoraBookPalette.defaultAccent;

  /// 687：缓存的主题色 tween（避免每次 build 新建导致动画重跑）。
  late ColorTween _accentTween;

  @override
  void dispose() {
    widget.resetSignal?.removeListener(_handleReset);
    _flip.dispose();
    super.dispose();
  }

  void _openCover() {
    if (_busy || _pageCount == 0) return;
    _animateTo(0);
  }

  void _goToStep(int step) {
    if (_busy || step < -1 || step >= _pageCount) return;
    _animateTo(step);
  }

  void _animateTo(int target) {
    if (target == _index) return;
    final forward = target > _index;
    setState(() {
      _target = target;
      _forward = forward;
    });
    _flip.value = forward ? 0 : 1;
    _settle(complete: true);
  }

  Future<void> _settle({required bool complete}) async {
    final target = _target;
    if (target == null) return;
    final end = _forward ? (complete ? 1.0 : 0.0) : (complete ? 0.0 : 1.0);
    final distance = (end - _flip.value).abs();
    await _flip.animateTo(
      end,
      duration: Duration(
        milliseconds: (440 * distance).round().clamp(130, 440),
      ),
      curve: Curves.easeOutCubic,
    );
    if (!mounted) return;
    setState(() {
      if (complete) _index = target;
      _target = null;
      _flip.value = 0;
    });
    // 721：落定后再报一次（反翻落定时 _flip 值已到 0，listener 不触发）。
    _notifyPosition();
  }

  void _handleDragStart(DragStartDetails details) {
    if (_busy) return;
    _dragDx = 0;
    _dragTarget = null;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_busy && _dragTarget == null) return;
    // 698 N69：左右滑动翻页（水平语义）——左滑 dx<0 前进、右滑回翻。
    _dragDx += details.delta.dx;

    if (_dragTarget == null) {
      if (_dragDx < -10 && _index < _pageCount - 1) {
        _dragTarget = _index + 1;
        _forward = true;
      } else if (_dragDx > 10 && _index > -1) {
        _dragTarget = _index - 1;
        _forward = false;
      } else {
        return;
      }
      setState(() {
        _target = _dragTarget;
        _flip.value = _forward ? 0 : 1;
      });
    }

    // 归一用页宽。
    final extent = math.max(_bookWidth, 1);
    if (_forward) {
      _flip.value = (-_dragDx / extent).clamp(0.0, 1.0);
    } else {
      _flip.value = 1 - (_dragDx / extent).clamp(0.0, 1.0);
    }
  }

  void _handleDragEnd(DragEndDetails details) {
    final target = _dragTarget;
    if (target == null) return;
    final velocity = details.velocity.pixelsPerSecond.dx;
    final complete = _forward
        ? (_flip.value > 0.28 || velocity < -460)
        : (_flip.value < 0.72 || velocity > 460);
    _dragTarget = null;
    _settle(complete: complete);
  }

  void _handleDragCancel() {
    if (_dragTarget == null) return;
    _dragTarget = null;
    _settle(complete: false);
  }

  @override
  Widget build(BuildContext context) {
    if (_pageCount == 0) return const SizedBox.shrink();
    return TweenAnimationBuilder<Color?>(
      // 687：用缓存的 tween——同一实例不会重启动画。
      tween: _accentTween,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      builder: (context, accent, _) {
        // 698 N48：书皮跟随背景色（暗基调 + 背景色相派生 + 金点缀）。
        final palette = AgoraBookPalette.fromTone(widget.tone);
        // 687：整本书独立成层——翻页/重置时不牵连同级兄弟节点重绘。
        return RepaintBoundary(
          child: Column(
            key: const ValueKey('agoraGuideBook'),
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                // 698 N69：回归竖长书形态。
                aspectRatio: 0.72,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    _bookWidth = constraints.maxWidth;
                    return GestureDetector(
                      key: const ValueKey('agoraBookViewport'),
                      behavior: HitTestBehavior.opaque,
                      // 698 N69：回归左右滑动翻页。
                      onHorizontalDragStart: _handleDragStart,
                      onHorizontalDragUpdate: _handleDragUpdate,
                      onHorizontalDragEnd: _handleDragEnd,
                      onHorizontalDragCancel: _handleDragCancel,
                      child: IgnorePointer(
                        ignoring: _busy,
                        child: _buildBook(palette),
                      ),
                    );
                  },
                ),
              ),
              // 724：书→控制行间距收紧 6→4（配合书↔笔间距一起压缩）。
              const SizedBox(height: 4),
              _BookControls(
                cover: _index == -1,
                page: _index,
                total: _pageCount,
                busy: _busy,
                onPrevious: () => _goToStep(_index - 1),
                onNext: () => _goToStep(_index + 1),
                onSelect: _goToStep,
              ),
              if (widget.extraPageBuilder != null) ...[
                // 724：控制行→羽毛笔间距大幅收紧 26→8（拍板：缩书笔上下间距）。
                const SizedBox(height: 8),
                SizedBox(
                  width: math.min(_bookWidth * 0.74, 300),
                  child: AspectRatio(
                    aspectRatio: 246 / 72,
                    child: AgoraBookQuill(
                      palette: palette,
                      enabled: !_busy && _index != _pageCount - 1,
                      onTap: () => _goToStep(_pageCount - 1),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildBook(AgoraBookPalette palette) {
    final target = _target;
    if (target == null) {
      if (_index == -1) {
        // 689：封面有 7 处 BoxShadow（blur 30/26/14/10/6），每次切回
        // 声网页都会重建 → 独立图层，避免牵连整页重绘。
        return RepaintBoundary(
          child: AgoraBookCover(
            palette: palette,
            onOpen: _openCover,
          ),
        );
      }
      return AgoraBookShell(
        palette: palette,
        child: _page(context, _index, palette),
      );
    }

    final coverTransition = _index == -1 || target == -1;
    if (coverTransition) {
      final stepIndex = _index == -1 ? target : _index;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          if (stepIndex >= 0)
            Positioned.fill(
              child: AgoraBookShell(
                palette: palette,
                child: _page(context, stepIndex, palette),
              ),
            ),
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _flip,
              builder: (context, _) {
                return _TurnedSurface(
                  progress: _flip.value,
                  palette: palette,
                  curved: false,
                  edgeColor: palette.foil,
                  front: AgoraBookCover(
                    palette: palette,
                    onOpen: () {},
                  ),
                  back: AgoraBookCoverBack(palette: palette),
                );
              },
            ),
          ),
        ],
      );
    }

    final from = math.min(_index, target);
    final to = math.max(_index, target);
    return AgoraBookShell(
      palette: palette,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _page(context, to, palette),
          AnimatedBuilder(
            animation: _flip,
            builder: (context, _) {
              return _TurnedSurface(
                progress: _flip.value,
                palette: palette,
                curved: true,
                edgeColor: palette.paperLight,
                front: _page(context, from, palette),
                back: _PaperBack(palette: palette),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _page(BuildContext context, int index, AgoraBookPalette palette) {
    final total = _pageCount;
    if (index >= widget.steps.length) {
      return widget.extraPageBuilder!(context, palette, index, total);
    }
    return AgoraBookGuidePage(
      index: index,
      total: total,
      step: widget.steps[index],
      palette: palette,
      onImageTap: widget.onImageTap,
    );
  }
}

class _TurnedSurface extends StatelessWidget {
  const _TurnedSurface({
    required this.progress,
    required this.palette,
    required this.curved,
    required this.edgeColor,
    required this.front,
    required this.back,
  });

  final double progress;
  final AgoraBookPalette palette;
  final bool curved;
  final Color edgeColor;
  final Widget front;
  final Widget back;

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    final backOpacity = _smoothstep(0.58, 0.92, p);
    final fade = 1 - _smoothstep(0.94, 1, p);
    Widget content = Stack(
      fit: StackFit.expand,
      children: [
        front,
        if (backOpacity > 0)
          Opacity(
            opacity: backOpacity,
            child: back,
          ),
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          width: 2,
          child: IgnorePointer(
            child: Opacity(
              opacity: math.sin(math.pi * p) * 0.55,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      edgeColor.withValues(alpha: 0.8),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
    if (curved) {
      content = ClipPath(
        clipper: _PageTurnClipper(p),
        child: content,
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _FlipShadowPainter(palette, p),
            ),
          ),
        ),
        Positioned.fill(
          child: Opacity(
            opacity: fade,
            child: Transform(
              // 698 N69：回归书外翻（左缘轴 rotateY）。
              alignment: Alignment.centerLeft,
              transform: agoraPageTurnTransform(p),
              child: content,
            ),
          ),
        ),
      ],
    );
  }
}

class _PaperBack extends StatelessWidget {
  const _PaperBack({required this.palette});

  final AgoraBookPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.pageBack, palette.paperDark],
        ),
      ),
      child: CustomPaint(
        painter: _PaperBackPainter(palette),
      ),
    );
  }
}

class _PaperBackPainter extends CustomPainter {
  const _PaperBackPainter(this.palette);

  final AgoraBookPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..strokeWidth = 0.5
      ..color = palette.paperEdge.withValues(alpha: 0.24);
    for (var y = 13.0; y < size.height; y += 9) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    final random = math.Random(0xBAC4);
    for (var i = 0; i < 9; i++) {
      canvas.drawCircle(
        Offset(random.nextDouble() * size.width,
            random.nextDouble() * size.height),
        0.8 + random.nextDouble() * 2.4,
        Paint()..color = palette.mutedInk.withValues(alpha: 0.035),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PaperBackPainter oldDelegate) =>
      oldDelegate.palette != palette;
}

class _FlipShadowPainter extends CustomPainter {
  const _FlipShadowPainter(this.palette, this.progress);

  final AgoraBookPalette palette;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    final strength = math.sin(math.pi * p);
    if (strength <= 0.001) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            palette.ink.withValues(alpha: 0.18 * strength),
            palette.ink.withValues(alpha: 0.055 * strength),
            Colors.transparent,
          ],
          stops: const [0, 0.38, 0.84],
        ).createShader(rect),
    );
    canvas.drawRect(
      Rect.fromLTWH(size.width * 0.82, 0, size.width * 0.18, size.height),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.transparent,
            palette.ink.withValues(alpha: 0.12 * strength),
          ],
        ).createShader(
          Rect.fromLTWH(size.width * 0.82, 0, size.width * 0.18, size.height),
        ),
    );
  }

  @override
  bool shouldRepaint(covariant _FlipShadowPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.palette != palette;
}

class _PageTurnClipper extends CustomClipper<Path> {
  const _PageTurnClipper(this.progress);

  final double progress;

  @override
  Path getClip(Size size) {
    final bend = math.sin(math.pi * progress.clamp(0.0, 1.0));
    if (bend < 0.01) {
      return Path()..addRect(Offset.zero & size);
    }
    return Path()
      ..moveTo(0, 0)
      ..lineTo(size.width - 1, 0)
      ..quadraticBezierTo(
        size.width + 2.2 * bend,
        size.height * 0.38,
        size.width - 1.2 * bend,
        size.height * 0.64,
      )
      ..quadraticBezierTo(
        size.width + 1.6 * bend,
        size.height * 0.84,
        size.width - 1,
        size.height,
      )
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant _PageTurnClipper oldClipper) =>
      oldClipper.progress != progress;
}

class _BookControls extends StatelessWidget {
  const _BookControls({
    required this.cover,
    required this.page,
    required this.total,
    required this.busy,
    required this.onPrevious,
    required this.onNext,
    required this.onSelect,
  });

  final bool cover;
  final int page;
  final int total;
  final bool busy;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    if (cover) {
      return SizedBox(
        height: 38,
        child: Center(
          child: Text(
            '共 $total 步 · 左右滑动阅读',
            style: TextStyle(color: HimiText.t62(context), fontSize: 11),
          ),
        ),
      );
    }

    return SizedBox(
      height: 38,
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('agoraBookPrev'),
            tooltip: '上一页',
            onPressed: !busy ? onPrevious : null,
            iconSize: 18,
            color: HimiText.secondary(context),
            disabledColor: HimiText.t24(context),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < total; i++)
                  GestureDetector(
                    key: ValueKey('agoraBookDot_$i'),
                    onTap: busy ? null : () => onSelect(i),
                    child: Container(
                      width: i == page ? 16 : 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i == page
                            ? (HimiColors.of(context).isDark
                                ? const Color(0xFFD8B26B)
                                : const Color(0xFF8A5A12))
                            : HimiText.t38(context),
                        borderRadius: BorderRadius.circular(UiTokens.radiusPill),
                      ),
                    ),
                  ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    '左右滑动翻页',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: HimiText.t54(context), fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('agoraBookNext'),
            tooltip: '下一页',
            onPressed: !busy && page < total - 1 ? onNext : null,
            iconSize: 18,
            color: HimiText.secondary(context),
            disabledColor: HimiText.t24(context),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}

double _smoothstep(double edge0, double edge1, double value) {
  final t = ((value - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}
