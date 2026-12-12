import 'package:flutter/material.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/utils/emby_image_url.dart';
import 'package:himi_syncwatch/utils/motion.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';
import 'package:himi_syncwatch/widgets/glass/scroll_glass_scope.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';

/// 资源海报卡片：完整 2:3 圆角海报（右下评分徽章、左上集数角标），
/// 标题与年份徽章显示在海报正下方，直接落在页面背景上，不套黑底卡片。
class PosterCard extends StatelessWidget {
  const PosterCard({
    super.key,
    required this.item,
    required this.width,
    this.onTap,
    this.onLongPress,
    this.serverBadge,
    this.heroTag,
    this.selected = false,
    this.accessToken,
    this.userAgent,
  });

  /// 资源数据。
  final MediaItem item;

  /// 721：**来源服务器**的图片鉴权（跨服务器聚合场景必须传）。
  ///
  /// 不传时 [EmbyImage] 回退「当前活跃服务器」的 token——全局搜索/
  /// 聚合收藏里非活跃服务器的条目会拿错 token（飞牛 `sys/img` 要求
  /// 来源服务器 Authorization → 401 → 卡片没海报图的真因）。
  final String? accessToken;

  /// 来源服务器的自定义 UA（同 [accessToken]，跨服务器条目用）。
  final String? userAgent;

  /// 卡片宽（海报高 = width * 1.5）。
  final double width;

  final VoidCallback? onTap;

  /// 长按（触屏长按 / TV 长按 OK）：回调携带卡片全局矩形作菜单锚点。
  final void Function(Rect anchor)? onLongPress;

  /// 左上服务器名角标（聚合搜索「全部」视图区分来源）；设置后
  /// 集数角标让位（同为左上角，来源归属优先）。
  final String? serverBadge;

  /// 687：Hero 共享元素 tag（可选）。
  ///
  /// 【只在主列表传值】首页/分类/搜索/收藏 → 详情页这条链路启用。
  /// 「相似推荐」等可能同页出现相同影片的位置**不传**，否则同页多个
  /// 同 tag 的 Hero 会抛异常。
  ///
  /// 详情页侧落点见 `detail_screen.dart` 的隐藏 Hero。
  final Object? heroTag;

  /// 70X #10：选中态（多选/对比等场景）——统一语言：主题色描边 + 右上勾角标。
  final bool selected;

  /// 海报下方文字区预留高度（标题 + 年份徽章 + 间距，含少量余量）。
  /// 70X #4：年份胶囊徽章（含 padding/描边约 22px）后文字区实际 ~53px，
  /// 预留 54 防 RenderFlex 溢出（徽章前为 50）。
  static const double textReservedHeight = 54;

  /// 给定卡片宽时的完整卡片高（海报 2:3 + 文字区）。
  static double heightFor(double width) => width * 1.5 + textReservedHeight;

  /// 海报图区（2:3）高度：供横栏箭头垂直居中对齐使用。
  static double mediaHeightFor(double width) => width * 1.5;

  /// 687：传了 [heroTag] 才包 Hero（主列表 → 详情页共享元素）。
  ///
  /// 【为什么要去重】同一个影片可能在同一页出现多次（首页的「继续观看」
  /// 与「分类区」、搜索的多个来源等）。Flutter 要求**同一路由子树内
  /// Hero tag 唯一**，重复会直接抛
  /// `There are multiple heroes that share the same tag`。
  ///
  /// 这里用「本帧已用过的 tag 集合」做运行时去重：先出现的包 Hero，
  /// 后出现的自动降级为普通卡片（视觉上无差别，只是不参与飞行动画）。
  static final Set<Object> _heroTagsInFrame = {};
  static int _heroFrameStamp = -1;

  Widget _maybeHero(Widget child) {
    final tag = heroTag;
    if (tag == null) return child;
    // 每帧重置集合（用帧号判断，避免 addPostFrameCallback 的时序问题）
    final frame = WidgetsBinding.instance.currentSystemFrameTimeStamp;
    final stamp = frame.inMicroseconds;
    if (_heroFrameStamp != stamp) {
      _heroFrameStamp = stamp;
      _heroTagsInFrame.clear();
    }
    if (!_heroTagsInFrame.add(tag)) {
      // 本帧已有同 tag → 本次不参与 Hero（避免断言崩溃）
      return child;
    }
    return Hero(
      tag: tag,
      // 703e M3：飞行期源位缩放渐隐——源卡淡出收敛（0.55/0.94），
      // 消除 hero 飞行时「源页原地不动」的视觉打架。
      placeholderBuilder: (context, size, child) => Opacity(
        opacity: 0.55,
        child: Transform.scale(scale: 0.94, child: child),
      ),
      // 762 M1 卡片展开（App Store「今日」同款）：飞行体 = 海报（cover 铺满）
      // → 圆角 12→0 形变长大 → 落位段淡切详情横版大图（竖横衔接不撕裂）。
      // 详情侧落点是 hero 块大图（非 687 的 0×0 占位）。
      flightShuttleBuilder: (_, animation, direction, fromCtx, toCtx) {
        final fromHero = fromCtx.widget as Hero;
        final toHero = toCtx.widget as Hero;
        return AnimatedBuilder(
          animation: animation,
          builder: (context, _) {
            // 700（批3-C）：飞行曲线走 [MotionCurve.flight]（先快后缓），
            // 落点不飘、边角同步收敛。
            final t = MotionCurve.flight.transform(animation.value);
            final isPush = direction == HeroFlightDirection.push;
            final radius = isPush ? 12 * (1 - t) : 12 * t;
            final detailT = isPush ? t : 1 - t; // 1 = 详情大图态
            return ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: Material(
                color: Colors.transparent,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // 竖版海报：cover 铺满飞行框（2:3 → 落点比例自然拉伸）。
                    Opacity(
                      opacity: (1 - detailT).clamp(0.0, 1.0),
                      child: FittedBox(
                        fit: BoxFit.cover,
                        child: fromHero.child,
                      ),
                    ),
                    // 详情横版大图：落位段（>0.55）淡切进来。
                    Opacity(
                      opacity: ((detailT - 0.55) / 0.45).clamp(0.0, 1.0),
                      child: toHero.child,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      radius: 12,
      onTap: onTap,
      onLongPress: onLongPress == null
          ? null
          : () {
              final box = context.findRenderObject();
              if (box is RenderBox && box.attached) {
                onLongPress!(box.localToGlobal(Offset.zero) & box.size);
              }
            },
      child: MediaQuery.withClampedTextScaling(
        // 700（补充 D#8）：定高卡片文本区封顶缩放——大字体下不撑破固定高度
        //（海报图 2:3 定高 + 标题/年份行），系统小字体仍正常跟随。
        minScaleFactor: 0.8,
        maxScaleFactor: 1.15,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          // 687：Hero 共享元素（仅传了 heroTag 的主列表卡片启用）。
          //
          // 【flightShuttleBuilder】列表是竖版 2:3 海报，详情页落点是
          // 极小占位（详情页主视觉是横版 backdrop）——默认 Hero 会把
          // 竖版硬拉到横版变形。这里让飞行中保持 2:3 + 圆角随进度
          // 收敛，落地瞬间由详情页 backdrop 接管。
          _maybeHero(
            ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              height: width * 1.5,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Builder(builder: (context) {
                    // 698 N5-A：card 槽位小而清晰（cap 540/q85，对齐
                    // SenPlayer media-card:poster:w540 同档）——URL 尺寸
                    // 重写 + 同宽解码。
                    final dpr = MediaQuery.devicePixelRatioOf(context);
                    final targetW =
                        embyImageSlotWidth(EmbyImageSlot.card, width, dpr);
                    return EmbyImage(
                      url: embyImageUrlForSlot(
                              item.posterUrl, EmbyImageSlot.card, width, dpr) ??
                          item.posterUrl,
                      fit: BoxFit.cover,
                      // 按显示宽×dpr 解码，避免原图全尺寸解码卡顿
                      cacheWidth: targetW,
                      // 721：跨服务器条目透传来源服务器鉴权（默认活跃
                      // 服务器 token 会让飞牛海报 401 没图）。
                      accessToken: accessToken,
                      userAgent: userAgent,
                    );
                  }),
                  if (serverBadge?.isNotEmpty == true)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: (width * 0.66).clamp(56, 180),
                        ),
                        child: _PosterBadge(
                          child: Text(
                            serverBadge!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    )
                  else if (item.indexNumber != null)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: _PosterBadge(
                        child: Text(
                          '${item.indexNumber}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  if (item.communityRating != null)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: _PosterBadge(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.star,
                                size: 12, color: Colors.amber),
                            const SizedBox(width: 2),
                            Text(
                              item.communityRating!.toStringAsFixed(1),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  // 70X #10：选中态统一语言——主题色描边 + 右上勾角标。
                  if (selected) ...[
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: selectionBorderDecoration(
                            context,
                            radius: 12,
                          ),
                        ),
                      ),
                    ),
                    const Positioned(
                      top: 6,
                      right: 6,
                      child: SelectionBadge(),
                    ),
                  ],
                ],
              ),
            ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          // 706：年份改**纯文字副标题**（用户拍板「不要胶囊」）——
          // 无底无框、11px 白 62% 居中，与标题形成主/副层级。
          // `_PosterBadge` 保持原样（集数/评分角标仍用它）。
          if (item.year?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                item.year!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.62),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 70X #10：选中态统一语言（主题色描边）——供海报卡/列表卡复用。
/// 描边画在内容之上且不参与布局（不挤占子项约束）。
BoxDecoration selectionBorderDecoration(
  BuildContext context, {
  double radius = UiTokens.radiusMd,
}) {
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: Theme.of(context).colorScheme.primary,
      width: UiTokens.selectedBorderWidth,
    ),
  );
}

/// 70X #10：选中勾角标（主题色圆底 + 白勾，带 spring pop-in）。
class SelectionBadge extends StatelessWidget {
  const SelectionBadge({super.key, this.size = UiTokens.selectedBadgeSize});

  final double size;

  @override
  Widget build(BuildContext context) {
    return _PopInBadge(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary,
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.85),
            width: 1.5,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x59000000),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Icon(Icons.check_rounded, size: size * 0.62, color: Colors.white),
      ),
    );
  }
}

/// 70X #4/#10：徽章出现时 spring pop-in（缩放 0.55→1，easeOutBack 轻微过冲）。
/// 703e A1：一次性判定的 pop 入场（修复 703d「停止滚动集体跳动」——
/// 旧实现按滚动态分支渲染，停止滚动时组件重建重播 0.55→1.0 弹跳）。
/// 判定后渲染分支不再切换：滚动中挂载/减少动画 = 永久直出，否则永久播一次。
class _PopInBadge extends StatefulWidget {
  const _PopInBadge({required this.child});

  final Widget child;

  @override
  State<_PopInBadge> createState() => _PopInBadgeState();
}

class _PopInBadgeState extends State<_PopInBadge> {
  /// 首帧一次性判定（null = 未判定）。
  bool? _skipPop;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _skipPop ??= ScrollGlassIndicator.of(context) || Motion.reduced(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_skipPop ?? false) return widget.child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.55, end: 1.0),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Transform.scale(scale: t, child: child),
      child: widget.child,
    );
  }
}

/// 海报徽章（70X #4：半透明圆角胶囊 + pop-in；内容由调用方保证非空）。
class _PosterBadge extends StatelessWidget {
  const _PosterBadge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _PopInBadge(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(UiTokens.radiusPill),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.18),
          ),
        ),
        child: child,
      ),
    );
  }
}
