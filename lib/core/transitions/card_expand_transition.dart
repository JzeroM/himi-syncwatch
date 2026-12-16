import 'package:flutter/material.dart';

import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/utils/emby_image_url.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';

/// 803：海报卡 → 详情「缩放铺满 + 渐隐揭示」（Container Transform 式）。
///
/// ## 观感（用户拍板）
///
/// 点卡片 → **卡片慢慢放大**（450ms 缓入缓出，无回弹；圆角 12→0）→
/// 放大到整个屏幕的后半程**慢慢淡化**，同时背后的详情页**同步渐显** →
/// 海报淡尽的一刻详情页恰好全清晰。返回完整逆播；系统「减少动画」→
/// 纯交叉淡化。
///
/// ## 为什么不用 Hero 飞行
///
/// 762/773 的 Hero 落点是「详情页顶部大图块」（约半屏高）——飞行终点
/// 不是整屏，观感是「飞到顶部」而不是「放大到全屏后显示详情」。本实现
/// 在**路由层**做：飞行体 = 起始卡片矩形 → 整屏矩形，详情页在其背后
/// 渐显。Hero 落点因此退役（详情页不再挂 `PosterHero`）。
class CardExpandTransition extends StatefulWidget {
  const CardExpandTransition({
    super.key,
    required this.animation,
    required this.fromRect,
    required this.item,
    required this.child,
  });

  /// 过渡进度（路由动画）。
  final Animation<double> animation;

  /// 起始矩形（点击卡片的全局矩形）。
  final Rect fromRect;

  /// 卡片对应的媒体条目（取海报图）。
  final MediaItem item;

  /// 目标页（详情页）。
  final Widget child;

  /// 总时长（用户拍板「可以，就这个」= 450ms）。
  static const Duration duration = Duration(milliseconds: 450);

  /// 海报开始淡化的行程点（之后线性淡出到 1.0）。
  static const double fadeStart = 0.5;

  /// 详情页渐显完成的行程点。
  static const double pageRevealEnd = 0.62;

  @override
  State<CardExpandTransition> createState() => _CardExpandTransitionState();
}

class _CardExpandTransitionState extends State<CardExpandTransition> {
  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_onStatus);
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onStatus);
    super.dispose();
  }

  /// 展开完成 → 起点作废（避免下次无关导航复用陈旧矩形）。
  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) CardExpandOrigin.clear();
  }

  @override
  Widget build(BuildContext context) {
    final animation = widget.animation;
    final child = widget.child;
    final fromRect = widget.fromRect;
    final item = widget.item;
    // 系统「减少动画」→ 纯交叉淡化。
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      );
    }

    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final target = Offset.zero & size;
    final posterUrl = item.posterUrl;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final raw = animation.value.clamp(0.0, 1.0);
        // 放大曲线：emphasized 缓入缓出、无回弹。
        final t = Curves.easeInOutCubicEmphasized.transform(raw);
        final rect = Rect.lerp(fromRect, target, t) ?? target;
        final radius = (12.0 * (1 - t)).clamp(0.0, 12.0);
        final posterOpacity = raw <= CardExpandTransition.fadeStart
            ? 1.0
            : (1 -
                    (raw - CardExpandTransition.fadeStart) /
                        (1 - CardExpandTransition.fadeStart))
                .clamp(0.0, 1.0);
        final pageOpacity =
            (raw / CardExpandTransition.pageRevealEnd).clamp(0.0, 1.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            // 背后的详情页：同步渐显（海报淡尽时恰好全清晰）。
            Opacity(opacity: pageOpacity, child: child),
            if (posterOpacity > 0.001 && posterUrl != null && posterUrl.isNotEmpty)
              Positioned.fromRect(
                rect: rect,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: posterOpacity,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: EmbyImage(
                        // 与卡片同档位（卡片宽 ≈ 飞行起始宽）→ 命中图片
                        // 缓存，放大过程不闪图。
                        url: embyImageUrlForSlot(
                              posterUrl,
                              EmbyImageSlot.card,
                              fromRect.width,
                              dpr,
                            ) ??
                            posterUrl,
                        fit: BoxFit.cover,
                        cacheWidth: embyImageSlotWidth(
                          EmbyImageSlot.card,
                          fromRect.width,
                          dpr,
                        ),
                        // 跨服务器聚合条目：鉴权在卡片侧注入；飞行体
                        // 走当前活跃服务器 token（失败只影响渐隐前的
                        // 一瞬，不阻塞揭示）。

                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 最近一次卡片点击的飞行起点（路由层消费）。
///
/// 为什么用静态：全站 9 个入口各自 `context.push('/detail/...')`，逐处
/// 改签名容易漏；卡片被点的那一刻记录矩形，详情路由 builder 里取走
/// （同一帧，取完即清——跨入口零改动）。
class CardExpandOrigin {
  CardExpandOrigin._();

  static Rect? _rect;
  static MediaItem? _item;

  /// 卡片 onTap 里调用（[context] 取卡片自身渲染盒）。
  static void record(BuildContext context, MediaItem item) {
    final box = context.findRenderObject();
    if (box is RenderBox && box.attached && box.hasSize) {
      _rect = box.localToGlobal(Offset.zero) & box.size;
      _item = item;
      return;
    }
    _rect = null;
    _item = null;
  }

  /// 详情路由 builder 里**只读**（幂等：go_router 可能重建 page，
  /// 取走式消费会让页型在 `CustomTransitionPage`/`MaterialPage` 间跳变）。
  /// 动画完成后由 [CardExpandTransition] 调 [clear] 作废。
  static (Rect, MediaItem)? peek() {
    final rect = _rect;
    final item = _item;
    if (rect == null || item == null) return null;
    return (rect, item);
  }

  /// 作废当前起点。
  static void clear() {
    _rect = null;
    _item = null;
  }

  /// 详情路由 builder 里取走（取完即清）。
  static (Rect, MediaItem)? take() {
    final rect = _rect;
    final item = _item;
    _rect = null;
    _item = null;
    if (rect == null || item == null) return null;
    return (rect, item);
  }

  /// 测试用：清空。
  @visibleForTesting
  static void debugReset() {
    _rect = null;
    _item = null;
  }
}
