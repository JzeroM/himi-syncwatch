import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:himi_syncwatch/utils/motion.dart';

/// FLIP 平滑重排（701）：数据重排（筛选/排序/换源）时子项平滑滑到
/// 新位置，而非闪变重建。
///
/// ## 原理（FLIP：First → Last → Invert → Play）
///
/// 1. **First**：重排前记录各子项全局位置（`didUpdateWidget` 时采集，
///    此刻 RenderObject 仍是上一帧布局）
/// 2. **Last**：新布局完成
/// 3. **Invert**：子项渲染对象在**同一帧的 paint 期**用「旧位置 − 新位置」
///    反演平移，画回旧位置——**没有闪变帧**
/// 4. **Play**：反演位移在 [duration] 内沿 [curve] 收敛到 0
///
/// 子项身份靠 **Key** 识别（内部以 `GlobalObjectKey` 包裹），元素/
/// State/RenderObject 在重排中全程保留——「平滑移动」而不是销毁重建。
///
/// ## 用法
///
/// ```dart
/// // 列表（全宽子项，一行一个）：
/// FlipReorder(
///   runSpacing: 12,
///   children: [for (final m in items) SizedBox(width: double.infinity, key: ValueKey(m.id), child: RowTile(m))],
/// )
/// // 网格（定宽子项）：
/// FlipReorder(
///   spacing: 12, runSpacing: 12,
///   children: [for (final m in items) SizedBox(width: 160, key: ValueKey(m.id), child: PosterCard(m))],
/// )
/// ```
///
/// 约束：子项**必须带唯一 Key**（assert 强制）；无 Key 的子项无法参与
/// FLIP 身份识别。
class FlipReorder extends StatefulWidget {
  const FlipReorder({
    super.key,
    required this.children,
    this.duration = const Duration(milliseconds: 320),
    this.curve = MotionCurve.soft,
    this.direction = Axis.horizontal,
    this.spacing = 0,
    this.runSpacing = 0,
    this.alignment = WrapAlignment.start,
    this.runAlignment = WrapAlignment.start,
    this.crossAxisAlignment = WrapCrossAlignment.start,
  });

  /// 子项列表——每项必须带唯一 Key。
  final List<Widget> children;

  /// 重排过渡时长（[Duration.zero] = 直接落位）。
  final Duration duration;

  /// 重排过渡曲线。
  final Curve curve;

  /// 排布方向（[Axis.horizontal]：一行排不下换行——全宽子项即竖向列表）。
  final Axis direction;

  /// 同行/列内子项间距。
  final double spacing;

  /// 行/列间距。
  final double runSpacing;

  /// 主轴对齐。
  final WrapAlignment alignment;

  /// 行/列对齐。
  final WrapAlignment runAlignment;

  /// 交叉轴对齐。
  final WrapCrossAlignment crossAxisAlignment;

  @override
  State<FlipReorder> createState() => FlipReorderState();
}

class FlipReorderState extends State<FlipReorder>
    with SingleTickerProviderStateMixin {
  /// 子项身份：child.key → GlobalObjectKey 包裹（实例常驻，元素不重建）。
  final Map<Key, _FlipKey> _keys = {};

  /// 待反演的旧位置（采集后供下一次 build 分发给各子项，一次性）。
  Map<Key, Rect>? _pendingOldRects;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late CurvedAnimation _progress = CurvedAnimation(
    parent: _controller,
    curve: widget.curve,
  );

  @override
  void didUpdateWidget(covariant FlipReorder old) {
    super.didUpdateWidget(old);
    _controller.duration = widget.duration;
    if (old.curve != widget.curve) {
      _progress.dispose();
      _progress = CurvedAnimation(parent: _controller, curve: widget.curve);
    }
    // 子项身份序列没变 → 无重排，不采集。
    final oldKeys = old.children.map((c) => c.key);
    final newKeys = widget.children.map((c) => c.key);
    if (listEquals(oldKeys.toList(), newKeys.toList())) return;
    // 减少动画 / 零时长：直接落位（不采集、不反演）。
    if (Motion.reduced(context) || widget.duration == Duration.zero) return;
    // First：此刻 RenderObject 还是旧布局，记录全局位置。中途重排时
    // 减去当前视觉偏移（localToGlobal 是布局位，不含反演平移）。
    final rects = <Key, Rect>{};
    for (final entry in _keys.entries) {
      final ro = entry.value.currentContext?.findRenderObject();
      if (ro is _FlipItemRenderObject && ro.hasSize) {
        rects[entry.key] =
            (ro.localToGlobal(Offset.zero) - ro.visualOffset) & ro.size;
      }
    }
    _pendingOldRects = rects;
  }

  @override
  void dispose() {
    _controller.dispose();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final oldRects = _pendingOldRects;
    _pendingOldRects = null;

    final seen = <Key>{};
    final items = <Widget>[];
    for (final child in widget.children) {
      final key = child.key;
      if (key == null) {
        assert(false, 'FlipReorder 的子项必须带唯一 Key（FLIP 依赖 Key 识别子项）');
        items.add(child);
        continue;
      }
      seen.add(key);
      items.add(
        _FlipItem(
          key: _keys.putIfAbsent(key, () => _FlipKey(key)),
          oldRect: oldRects?[key],
          progress: _progress,
          child: child,
        ),
      );
    }
    _keys.removeWhere((k, _) => !seen.contains(k));

    if (oldRects != null && oldRects.isNotEmpty) {
      // Play：本帧 paint 已按反演位移画回旧位置，下一帧起收敛到新位置。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.forward(from: 0);
      });
    }

    return RepaintBoundary(
      child: Wrap(
        direction: widget.direction,
        spacing: widget.spacing,
        runSpacing: widget.runSpacing,
        alignment: widget.alignment,
        runAlignment: widget.runAlignment,
        crossAxisAlignment: widget.crossAxisAlignment,
        children: items,
      ),
    );
  }

  /// 测试用：某子项当前的视觉偏移（FLIP 反演位移，归零即到位）。
  @visibleForTesting
  Offset debugVisualOffsetOf(Key childKey) {
    final ro = _keys[childKey]?.currentContext?.findRenderObject();
    return ro is _FlipItemRenderObject ? ro.visualOffset : Offset.zero;
  }
}

/// FLIP 身份键（私有子类避免与其他 GlobalObjectKey 撞车）。
class _FlipKey extends GlobalObjectKey {
  const _FlipKey(super.value);
}

/// 携带 FLIP 反演位移的子项包装。
class _FlipItem extends SingleChildRenderObjectWidget {
  const _FlipItem({
    super.key,
    required this.oldRect,
    required this.progress,
    required super.child,
  });

  /// 重排前的全局位置（一次性：首次 paint 消费后清空）。
  final Rect? oldRect;

  /// 播放进度（0 → 1，由 [FlipReorderState] 驱动）。
  final Animation<double> progress;

  @override
  _FlipItemRenderObject createRenderObject(BuildContext context) {
    return _FlipItemRenderObject()
      ..oldRect = oldRect
      ..progress = progress;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _FlipItemRenderObject renderObject,
  ) {
    renderObject
      ..oldRect = oldRect
      ..progress = progress;
  }
}

class _FlipItemRenderObject extends RenderProxyBox {
  Rect? _oldRect;
  Animation<double>? _progress;

  /// 反演位移（全局坐标系；播放结束即归零使用）。
  Offset _delta = Offset.zero;

  /// 复用矩阵，避免每帧新建重对象。
  final Matrix4 _matrix = Matrix4.identity();

  set oldRect(Rect? value) {
    if (_oldRect == value) return;
    _oldRect = value;
    markNeedsPaint();
  }

  set progress(Animation<double>? value) {
    if (identical(_progress, value)) return;
    _progress = value;
    markNeedsPaint();
  }

  /// 当前视觉偏移（FLIP 反演位移，归零即到位）。
  Offset get visualOffset {
    if (_delta == Offset.zero) return Offset.zero;
    final t = _progress?.value ?? 1.0;
    return t >= 1 ? Offset.zero : _delta * (1 - t);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_oldRect != null) {
      // Invert：布局已完成（localToGlobal 准确），同一帧 paint 期内把
      // 子项画回旧位置——观感上直接从旧位置滑出，无闪变。
      _delta = _oldRect!.topLeft - localToGlobal(Offset.zero);
      _oldRect = null;
    }
    final t = _progress?.value ?? 1.0;
    if (_delta == Offset.zero || t >= 1) {
      super.paint(context, offset);
      return;
    }
    final visual = _delta * (1 - t);
    _matrix.setTranslationRaw(visual.dx, visual.dy, 0);
    context.pushTransform(
      needsCompositing,
      offset,
      _matrix,
      (ctx, off) => ctx.paintChild(child!, off),
    );
  }
}
