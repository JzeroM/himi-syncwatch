import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:himi_syncwatch/utils/motion.dart';
import 'package:himi_syncwatch/widgets/horizontal_row_coordinator.dart';

/// 首页横向栏：桌面（鼠标）悬停时左右显示翻页箭头。
///
/// - 未悬停 / 内容不足一屏 → 两箭头都隐藏；
/// - 悬停在最左 → 只显示右箭头；在最右 → 只显示左箭头；中间 → 两边都显示；
/// - 箭头叠在栏上（不占布局），点击按视口宽 ~0.8 翻页。
///
/// 手机/TV 无鼠标悬停，箭头不出现，触摸拖动 / 焦点滚动行为不变。
class HoverScrollRow extends StatefulWidget {
  const HoverScrollRow({
    super.key,
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
    this.clipBehavior = Clip.none,
    this.controller,
    this.arrowAnchorHeight,
  });

  final double height;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final EdgeInsetsGeometry padding;

  /// TV 焦点框 1.06 放大溢出内容盒，默认 `Clip.none` 不裁上下边。
  final Clip clipBehavior;

  /// 外部滚动控制器（如详情页选中集自动定位）。为空则内部自建并负责释放；
  /// 非空时复用且不释放（由持有者管理）。
  final ScrollController? controller;

  /// 箭头垂直居中的锚定高度（一般传海报/缩略图区域高度）。箭头中心落在
  /// `arrowAnchorHeight / 2`；为空则锚定整行高度（与旧行为一致，居中在行中心）。
  /// 行高常含下方文字区，直接居中会偏低，故按图区高度对齐更贴近卡片视觉中心。
  final double? arrowAnchorHeight;

  @override
  State<HoverScrollRow> createState() => _HoverScrollRowState();
}

class _HoverScrollRowState extends State<HoverScrollRow> {
  late final ScrollController _controller =
      widget.controller ?? ScrollController();
  late final bool _ownsController = widget.controller == null;
  bool _hovered = false;
  bool _showLeft = false;
  bool _showRight = false;

  /// 688：互斥回正协调器（仅在首页作用域内存在）。
  HorizontalRowCoordinator? _coordinator;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_recompute);
    // 688：接入互斥回正——用户滚本栏时其余栏滑回开头。
    //
    // 【为什么只对自建 controller 生效】外部传入 controller 的栏（如
    // 详情页选集行）有自动定位逻辑，回正会打断它。
    //
    // 【为什么不能在 initState 里查 InheritedWidget】会抛
    // `dependOnInheritedWidgetOfExactType() called before initState
    // completed`——必须推迟到首帧后。
    if (_ownsController) {
      _controller.addListener(_onRowScroll);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _coordinator = HorizontalRowCoordinatorScope.maybeOf(context);
        _coordinator?.register(_controller);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _recompute());
  }

  /// 688：本栏被用户滚动 → 其余栏回正。
  void _onRowScroll() {
    if (!_controller.hasClients) return;
    // 只在用户主动滚动时激活（程序性 jumpTo 不触发）
    if (!_controller.position.isScrollingNotifier.value) return;
    // 690：**本栏正在被程序性回正**时忽略。
    //
    // `animateTo` 会创建 `DrivenScrollActivity`，它同样把
    // `isScrollingNotifier` 置 true——不加这道判断，回正动画会被误判成
    // 「用户滚动这一栏」，于是它反向激活自己、去回正用户正在滑的那一栏
    // → 真机现象「前一条还没回正到位，当前栏滑不动」。
    if (_coordinator?.isRestoring(_controller) ?? false) return;
    _coordinator?.activate(_controller, reduced: Motion.reduced(context));
  }

  @override
  void didUpdateWidget(covariant HoverScrollRow old) {
    super.didUpdateWidget(old);
    if (old.itemCount != widget.itemCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _recompute());
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_recompute);
    if (_ownsController) {
      _controller.removeListener(_onRowScroll);
      _coordinator?.unregister(_controller);
      _controller.dispose();
    }
    super.dispose();
  }

  bool get _canScroll =>
      _controller.hasClients && _controller.position.maxScrollExtent > 0.5;

  void _recompute() {
    if (!mounted) return;
    final canScroll = _canScroll;
    final offset = canScroll ? _controller.offset : 0.0;
    final maxExtent = canScroll ? _controller.position.maxScrollExtent : 0.0;
    final showLeft = _hovered && canScroll && offset > 1.0;
    final showRight = _hovered && canScroll && offset < maxExtent - 1.0;
    if (showLeft != _showLeft || showRight != _showRight) {
      setState(() {
        _showLeft = showLeft;
        _showRight = showRight;
      });
    }
  }

  void _onHover(bool hovered) {
    if (_hovered == hovered) return;
    _hovered = hovered;
    _recompute();
  }

  void _scrollBy(double direction) {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final page = position.viewportDimension * 0.8;
    final target = (_controller.offset + direction * page)
        .clamp(0.0, position.maxScrollExtent);
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  Widget _arrow({required bool left}) {
    // 箭头中心对齐锚定高度的一半；默认锚定整行（=行中心，与旧行为一致）。
    // 用绝对 top 而非 Align：Align 的 Alignment 按"剩余空间"折算，会连带
    // 箭头自高产生偏差。
    const arrowSize = 34.0;
    final anchor = widget.arrowAnchorHeight ?? widget.height;
    final top = (anchor / 2 - arrowSize / 2)
        .clamp(0.0, (widget.height - arrowSize).clamp(0.0, double.infinity));
    return Positioned(
      left: left ? 4 : null,
      right: left ? null : 4,
      top: top,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: ValueKey(left ? 'scrollArrowLeft' : 'scrollArrowRight'),
          behavior: HitTestBehavior.opaque,
          onTap: () => _scrollBy(left ? -1 : 1),
          child: Container(
            width: arrowSize,
            height: arrowSize,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.55),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
            ),
            child: Icon(
              left ? Icons.arrow_back_ios_new : Icons.arrow_forward_ios,
              size: 15,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 708 桌面：竖滚轮映射为横向滚动（触控板横扫 dx 优先）。
    return Listener(
      onPointerSignal: (signal) {
        if (signal is! PointerScrollEvent) return;
        if (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS) {
          return;
        }
        final delta = signal.scrollDelta.dx != 0
            ? signal.scrollDelta.dx
            : signal.scrollDelta.dy;
        if (delta == 0) return;
        final max = _controller.position.maxScrollExtent;
        final next = (_controller.offset + delta).clamp(0.0, max);
        if (next != _controller.offset) {
          _controller.jumpTo(next);
        }
      },
      child: MouseRegion(
      onEnter: (_) => _onHover(true),
      onExit: (_) => _onHover(false),
      child: SizedBox(
        width: double.infinity,
        height: widget.height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) {
                  _recompute();
                  return false;
                },
                child: ListView.builder(
                  controller: _controller,
                  clipBehavior: widget.clipBehavior,
                  scrollDirection: Axis.horizontal,
                  padding: widget.padding,
                  itemCount: widget.itemCount,
                  itemBuilder: widget.itemBuilder,
                ),
              ),
            ),
            if (_showLeft) _arrow(left: true),
            if (_showRight) _arrow(left: false),
          ],
        ),
      ),
      ),
    );
  }
}
