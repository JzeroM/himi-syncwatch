import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/ui/liquid_spring.dart';

/// 773（A）：海报卡 → 详情页「卡片展开」共享 Hero（全入口统一）。
///
/// 用户拍板：卡片展开不只首页——**所有海报卡**（首页/分类/收藏/搜索/
/// TMDB 网格与首页段/详情相似/继续观看）进详情一律走同一套展开飞行。
/// 763 曾把详情 Hero 落点退役（拍板「全站帘幕」），773 反转：落点恢复
/// （[posterHeroTag] 统一标签），帘幕只管无卡入口。
///
/// 飞行体（762 M1 升级版）：
/// - 竖版海报 cover 铺满飞行框 → 圆角 12→0 连续插值（[LiquidSpring.gentle]
///   轻回弹，过冲段由 clamp 兜底）；
/// - 落位段 detail 大图 **smoothstep 渐入**衔接（替代硬 55% 阈值）；
/// - **返回 = 完整逆播**（Hero direction=pop 自动反向：大图收落回卡片）；
/// - 系统「减少动画」→ 平淡交叉淡化（无圆角/铺满形变）。
class PosterHero extends StatelessWidget {
  const PosterHero({
    super.key,
    required this.tag,
    required this.child,
    this.enabled = true,
  });

  /// 统一标签：一律 [posterHeroTag]（详情落点同标签配对）。
  /// 类型与 `Hero.tag` 同为 [Object]（调用方既有 String/数字 id 通吃）。
  final Object tag;

  final Widget child;

  /// 无标签/同帧重复时降级为不参与 Hero（防断言崩溃）。
  final bool enabled;

  /// 同帧同标签去重（重复 id 的第二张卡不参与 Hero，避免
  /// 「There are multiple heroes that share the same tag」断言）。
  static int _heroFrameStamp = -1;
  static final Set<Object> _heroTagsInFrame = <Object>{};

  /// 详情落点/海报卡统一标签。
  static String tagOf(Object id) => 'poster_$id';

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    // 每帧重置集合（用帧号判断，避免 addPostFrameCallback 的时序问题）。
    final frame = WidgetsBinding.instance.currentSystemFrameTimeStamp;
    final stamp = frame.inMicroseconds;
    if (_heroFrameStamp != stamp) {
      _heroFrameStamp = stamp;
      _heroTagsInFrame.clear();
    }
    if (!_heroTagsInFrame.add(tag)) {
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
      flightShuttleBuilder: _buildShuttle,
      child: child,
    );
  }

  static Widget _buildShuttle(
    BuildContext _,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromCtx,
    BuildContext toCtx,
  ) {
    final fromHero = fromCtx.widget as Hero;
    final toHero = toCtx.widget as Hero;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final raw = animation.value.clamp(0.0, 1.0);
        // 773：液态弹簧（轻回弹）；t>1 过冲段由下方 clamp 兜底。
        final t = LiquidSpring.gentle.transform(raw);
        final isPush = direction == HeroFlightDirection.push;
        final radius = (isPush ? 12 * (1 - t) : 12 * t).clamp(0.0, 12.0);
        // 1 = 详情大图态（push 后段 / pop 前段）。
        final detailT = (isPush ? t : 1 - t).clamp(0.0, 1.0);
        final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        // 落位段大图 smoothstep 渐入（40%→90% 行程，衔接柔和）。
        final reveal = _smoothstep(0.4, 0.9, detailT);
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Material(
            color: Colors.transparent,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 前段：fromHero（push=竖版海报 cover 铺满；pop=详情大图）。
                Opacity(
                  opacity: (1 - detailT).clamp(0.0, 1.0),
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: fromHero.child,
                  ),
                ),
                // 后段：toHero（push=详情大图；pop=海报）渐入衔接。
                Opacity(
                  opacity: (reduce ? detailT : reveal).clamp(0.0, 1.0),
                  child: toHero.child,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static double _smoothstep(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }
}

/// 全入口统一标签（快捷方式，与 [PosterHero.tagOf] 同值）。
String posterHeroTag(Object id) => PosterHero.tagOf(id);
