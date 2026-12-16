import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/utils/motion.dart';
import 'package:himi_syncwatch/utils/poster_grid.dart';
import 'package:himi_syncwatch/widgets/continue_watching_card.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';

/// 802：骨架屏双主题色板——一套组件、两套颜色。
///
/// - 暗色（沿用 687 现状）：底 8% 白、微光 15% 白扫光；
/// - 亮色：底 10% 深灰蓝（浅色氛围底上可辨，不用纯白块）、
///   微光 20% 白扫光。
///
/// 布局/形状/尺寸完全复用同一套组件，主题差异只落在本色板三色上。
class SkeletonPalette {
  const SkeletonPalette({required this.base, required this.shimmer});

  /// 骨架块底色。
  final Color base;

  /// 微光扫过色（比 [base] 亮一档）。
  final Color shimmer;

  /// 暗色系（8% 白底 / 15% 白微光）。
  static const SkeletonPalette dark = SkeletonPalette(
    base: Color(0x14FFFFFF),
    shimmer: Color(0x26FFFFFF),
  );

  /// 亮色系（10% 深灰蓝底 / 20% 白微光）。
  static const SkeletonPalette light = SkeletonPalette(
    base: Color(0x1A26303C),
    shimmer: Color(0x33FFFFFF),
  );

  /// 按当前主题亮度取色板（含 [HimiBrightnessScope] 局部强制暗色）。
  static SkeletonPalette of(BuildContext context) =>
      HimiColors.of(context).isDark ? dark : light;
}

/// 802：共享微光 ticker——同屏所有骨架块共用**一个** AnimationController
/// （旧版每块一个，几十块骨架几十个 ticker）。
///
/// 引用计数起停：没有骨架可见时动画自动停止（不空转耗电）。
/// 页面顶层挂一棵即可；骨架块找不到 [SkeletonScope] 时退回自建
/// ticker 兜底（组件独立可用）。
class SkeletonScope extends StatefulWidget {
  const SkeletonScope({super.key, required this.child});

  final Widget child;

  /// 上方的共享 ticker（没有则为 null）。
  static SkeletonScopeState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_SkeletonTicker>()?.state;

  @override
  State<SkeletonScope> createState() => SkeletonScopeState();
}

class SkeletonScopeState extends State<SkeletonScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: SkeletonBox.shimmerDuration,
  );

  int _clients = 0;
  bool _reduced = false;

  /// 微光动画（骨架块用它驱动扫光渐变）。
  Animation<double> get shimmer => _controller;

  /// 挂载/卸载一个骨架块（引用计数决定 ticker 起停）。
  void attach() {
    _clients += 1;
    _sync();
  }

  void detach() {
    _clients = (_clients - 1).clamp(0, 1 << 30);
    _sync();
  }

  /// 无障碍「减少动画」状态同步（幂等）。
  void setReduced(bool reduced) {
    if (_reduced == reduced) return;
    _reduced = reduced;
    _sync();
  }

  void _sync() {
    if (_clients > 0 && !_reduced) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
      if (_reduced) _controller.value = 0;
    }
  }

  /// 当前挂载的骨架块数（测试用）。
  @visibleForTesting
  int get debugClientCount => _clients;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _SkeletonTicker(state: this, child: widget.child);
}

class _SkeletonTicker extends InheritedWidget {
  const _SkeletonTicker({required this.state, required super.child});

  final SkeletonScopeState state;

  @override
  bool updateShouldNotify(_SkeletonTicker oldWidget) =>
      oldWidget.state != state;
}

/// 骨架块（形状原子）：圆角灰块 + 微光扫过。
///
/// 802：有 [SkeletonScope] 时共用其单 ticker；没有则自建兜底。
/// 双主题颜色见 [SkeletonPalette]。
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height = 12,
    this.borderRadius = 6,
  });

  final double? width;
  final double height;
  final double borderRadius;

  /// 70X #3：闪烁节奏统一——所有骨架块共用同一微光周期，
  /// 同屏多个骨架不再各扫各的（节奏一致，视觉更安静）。
  static const Duration shimmerDuration = Duration(milliseconds: 1400);

  @override
  SkeletonBoxState createState() => SkeletonBoxState();
}

class SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  SkeletonScopeState? _scope;
  AnimationController? _fallback;

  /// 是否在用共享 ticker（测试用）。
  @visibleForTesting
  bool get usesSharedTicker => _scope != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = SkeletonScope.maybeOf(context);
    if (scope != _scope) {
      _scope?.detach();
      _scope = scope;
      _scope?.attach();
    }
    // 兜底 ticker 与 scope 互斥：有共享 ticker 就销毁本地的，
    // 没有就补建（注意首次 didChangeDependencies 时 scope 与 _scope
    // 同为 null——不能只在「变化」分支里建，会永远建不出来、骨架变死块）。
    if (_scope != null) {
      _fallback?.dispose();
      _fallback = null;
    } else {
      _fallback ??= AnimationController(
        vsync: this,
        duration: SkeletonBox.shimmerDuration,
      );
    }
    // 「减少动画」时停掉微光扫过（无障碍静止 + 省电；也让测试 settle
    // 不被无限循环动画拖住）。
    final reduced = Motion.reduced(context);
    _scope?.setReduced(reduced);
    final local = _fallback;
    if (local != null) {
      if (reduced) {
        local.stop();
        local.value = 0;
      } else if (!local.isAnimating) {
        local.repeat();
      }
    }
  }

  @override
  void dispose() {
    _scope?.detach();
    _fallback?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = Motion.reduced(context);
    final palette = SkeletonPalette.of(context);
    final base = palette.base;
    final highlight = palette.shimmer;
    final animation = _scope?.shimmer ?? _fallback;
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: base,
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
        child: (reduce || animation == null)
            ? const SizedBox.shrink()
            : AnimatedBuilder(
                animation: animation,
                builder: (context, _) {
                  // 微光从左扫到右
                  final t = animation.value;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius:
                          BorderRadius.circular(widget.borderRadius),
                      gradient: LinearGradient(
                        begin: Alignment(-1.5 + t * 3, 0),
                        end: Alignment(-0.5 + t * 3, 0),
                        colors: [base, highlight, base],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

/// 细文字行骨架（标题/副标题条）。
class SkeletonLine extends StatelessWidget {
  const SkeletonLine({
    super.key,
    this.width,
    this.height = 11,
  });

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) => SkeletonBox(
        width: width,
        height: height,
        borderRadius: height / 2,
      );
}

/// 胶囊/按钮骨架（圆角条）。
class SkeletonPill extends StatelessWidget {
  const SkeletonPill({super.key, this.width, this.height = 32});

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) => SkeletonBox(
        width: width,
        height: height,
        borderRadius: height / 2,
      );
}

/// 圆形头像骨架（服务器头像/用户头像同形）。
class SkeletonAvatar extends StatelessWidget {
  const SkeletonAvatar({super.key, this.size = 48});

  /// 直径。
  final double size;

  @override
  Widget build(BuildContext context) {
    return SkeletonBox(
      width: size,
      height: size,
      // 圆形：圆角 = 半径。
      borderRadius: size / 2,
    );
  }
}

/// 海报卡骨架（2:3 图 + 标题条 + 年份条）。
///
/// 与 [PosterCard] 同高（`PosterCard.heightFor`，含文字区预留）。
class SkeletonPosterCard extends StatelessWidget {
  const SkeletonPosterCard({super.key, required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: PosterCard.heightFor(width),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBox(
            width: width,
            height: width * 1.5,
            borderRadius: 12,
          ),
          const SizedBox(height: 8),
          SkeletonLine(width: width * 0.8, height: 11),
          const SizedBox(height: 5),
          SkeletonLine(width: width * 0.45, height: 9),
        ],
      ),
    );
  }
}

/// 海报网格骨架（[columns] null = 按宽度自动，与真实网格同源
/// [posterGridColumns] 公式）。
class SkeletonPosterGrid extends StatelessWidget {
  const SkeletonPosterGrid({
    super.key,
    this.columns,
    this.rows = 3,
    this.spacing = 12,
    this.padding = const EdgeInsets.all(16),
    this.tvMode = false,
  });

  /// 每行列数；null = [posterGridColumns] 自动（响应式列数）。
  final int? columns;
  final int rows;
  final double spacing;
  final EdgeInsets padding;
  final bool tvMode;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      // 骨架屏不需要真实滚动，但必须可滚动容器——否则在受限高度下
      // `Column` 会 RenderFlex overflow（真机测试直接抛断言）。
      physics: const NeverScrollableScrollPhysics(),
      padding: padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cols = columns ??
              posterGridColumns(
                width: constraints.maxWidth,
                tvMode: tvMode,
                desktop: isDesktopPlatform,
              );
          final w =
              (constraints.maxWidth - spacing * (cols - 1)) / cols;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var r = 0; r < rows; r++) ...[
                Row(
                  children: [
                    for (var c = 0; c < cols; c++) ...[
                      SkeletonPosterCard(width: w),
                      if (c < cols - 1) SizedBox(width: spacing),
                    ],
                  ],
                ),
                if (r < rows - 1) SizedBox(height: spacing * 1.6),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// 横向海报栏骨架（一行 N 个）。
class SkeletonPosterRow extends StatelessWidget {
  const SkeletonPosterRow({
    super.key,
    this.itemWidth = 110,
    this.count = 4,
    this.spacing = 12,
  });

  final double itemWidth;
  final int count;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      // 与真实海报卡同高（2:3 图区 + 文字区预留，见 PosterCard.heightFor）。
      height: PosterCard.heightFor(itemWidth),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: count,
        separatorBuilder: (_, __) => SizedBox(width: spacing),
        itemBuilder: (_, __) => SkeletonPosterCard(width: itemWidth),
      ),
    );
  }
}

/// 横卡骨架（与「继续观看」横卡同形：16:9 图区 + 标题条 + 副标题条）。
class SkeletonWideCard extends StatelessWidget {
  const SkeletonWideCard({super.key, required this.width});

  final double width;

  /// 与真实横卡同高（16:9 图区 + 文字区预留）。
  static double heightFor(double width) =>
      width * 9 / 16 + ContinueWatchingCard.textReservedHeight;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: heightFor(width),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBox(
            width: width,
            // 16:9 图区（与 ContinueWatchingCard 同比例）。
            height: width * 9 / 16,
            borderRadius: 12,
          ),
          const SizedBox(height: 6),
          SkeletonLine(width: width * 0.8, height: 11),
          const SizedBox(height: 5),
          SkeletonLine(width: width * 0.45, height: 9),
        ],
      ),
    );
  }
}

/// hero 区骨架（首页轮播 / TMDB hero 同高占位）。
class SkeletonHero extends StatelessWidget {
  const SkeletonHero({
    super.key,
    required this.height,
    this.borderRadius = 0,
  });

  /// 与真实 hero 同高（调用方传 `HomeHeroCarousel.carouselHeightOf` 等
  /// 单源公式）。
  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: SkeletonBox(
        width: double.infinity,
        height: height,
        borderRadius: borderRadius,
      ),
    );
  }
}

/// 列表行骨架（服务器管理 / 设置子页 / 商店列表）：圆头像/圆角缩略 +
/// 标题/副标题两行。
class SkeletonTileList extends StatelessWidget {
  const SkeletonTileList({
    super.key,
    this.count = 5,
    this.tileHeight = 64,
    this.leadingSize = 40,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
  });

  final int count;
  final double tileHeight;
  final double leadingSize;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          Padding(
            padding: padding,
            child: SizedBox(
              height: tileHeight,
              child: Row(
                children: [
                  SkeletonAvatar(size: leadingSize),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const FractionallySizedBox(
                          widthFactor: 0.55,
                          child: SkeletonLine(height: 12),
                        ),
                        const SizedBox(height: 8),
                        const FractionallySizedBox(
                          widthFactor: 0.35,
                          child: SkeletonLine(height: 9),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// 详情页加载骨架：hero 块 + 标题/元信息/操作胶囊 + 简介行 + 海报横栏。
class SkeletonDetail extends StatelessWidget {
  const SkeletonDetail({super.key, this.heroHeight});

  /// hero 块高度；null = 屏高一半（钳 240~520，近似详情 hero 观感）。
  final double? heroHeight;

  @override
  Widget build(BuildContext context) {
    final h = heroHeight ??
        (MediaQuery.sizeOf(context).height * 0.5).clamp(240.0, 520.0);
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      children: [
        SkeletonHero(height: h),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FractionallySizedBox(
                widthFactor: 0.72,
                child: SkeletonLine(height: 22),
              ),
              const SizedBox(height: 12),
              const FractionallySizedBox(
                widthFactor: 0.45,
                child: SkeletonLine(height: 12),
              ),
              const SizedBox(height: 18),
              const Row(
                children: [
                  SkeletonPill(width: 104, height: 38),
                  SizedBox(width: 10),
                  SkeletonPill(width: 104, height: 38),
                  SizedBox(width: 10),
                  SkeletonPill(width: 38, height: 38),
                ],
              ),
              const SizedBox(height: 20),
              const FractionallySizedBox(
                widthFactor: 1.0,
                child: SkeletonLine(height: 11),
              ),
              const SizedBox(height: 8),
              const FractionallySizedBox(
                widthFactor: 0.93,
                child: SkeletonLine(height: 11),
              ),
              const SizedBox(height: 8),
              const FractionallySizedBox(
                widthFactor: 0.58,
                child: SkeletonLine(height: 11),
              ),
            ],
          ),
        ),
        const SkeletonPosterRow(itemWidth: 110, count: 4),
        const SizedBox(height: 24),
      ],
    );
  }
}
