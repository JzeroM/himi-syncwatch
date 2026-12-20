import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';
import 'package:himi_syncwatch/widgets/stagger_reveal.dart';
import 'package:himi_syncwatch/widgets/scroll_edge_parallax.dart';

/// 820：全站海报网格统一组件（Apple 风节奏 + 错峰入场）。
///
/// ## 为什么需要
///
/// 此前 10 个页面各自手写 `SliverGrid` + `StaggerReveal`（有的写了、有的
/// 没写），结果是：分类页有错峰入场、搜索页/TMDB 页瞬间铺满，全站滚动与
/// 入场节奏不一致。收敛到本组件后：
///
/// - **统一间距**（8dp，对齐 [UiTokens.gapSm]）与**精确行高**
///   （[PosterCard.heightFor]，免 `childAspectRatio` 除法估算 —— 惯性手感更实）；
/// - **统一错峰入场**（[StaggerReveal]，按列数折算更自然的节奏）；
/// - **统一 itemKey**（用条目 id 而非 index，防滚动回收后重播）；
/// - **每项独立 RepaintBoundary**：焦点动画/卡片缩放不波及整页重绘。
///
/// 用法：
/// ```dart
/// PosterGridSliver(
///   items: items,
///   columns: PosterGridSliver.columnsFor(width),
///   itemBuilder: (context, item, index) => PosterCard(...),
/// )
/// ```
class PosterGridSliver<T> extends StatelessWidget {
  const PosterGridSliver({
    super.key,
    required this.items,
    required this.columns,
    required this.itemBuilder,
    required this.itemKey,
    this.padding,
    this.spacing = UiTokens.gapSm,
    this.edgeParallax = true,
  });

  final List<T> items;
  final int columns;

  /// 每项构建（index 用于错峰延迟；排序语义由调用方决定）。
  final Widget Function(BuildContext context, T item, int index) itemBuilder;

  /// 稳定的项标识（用条目 id，**不要用 index**）。
  final Object Function(T item) itemKey;

  final EdgeInsetsGeometry? padding;

  /// 横竖间距（默认 8）。
  final double spacing;

  /// 820：滚动边缘视差（贴边卡片轻微退后）。默认开；密集小图列表可关。
  final bool edgeParallax;

  /// 按可用宽度与期望列宽算列数（下限 2，避免窄屏单列）。
  static int columnsFor(
    double width, {
    double minCellWidth = 110,
    double spacing = UiTokens.gapSm,
  }) {
    final n = ((width + spacing) / (minCellWidth + spacing)).floor();
    return n.clamp(2, 12);
  }

  /// 单列宽度（与 [SliverGridDelegateWithFixedCrossAxisCount] 的分法一致）。
  static double cellWidthFor(double width, int columns, {double spacing = UiTokens.gapSm}) =>
      (width - spacing * (columns - 1)) / columns;

  @override
  Widget build(BuildContext context) {
    final sliver = SliverPadding(
      padding: padding ?? const EdgeInsets.symmetric(horizontal: UiTokens.gapLg),
      sliver: Builder(
        builder: (context) {
          final width = MediaQuery.sizeOf(context).width;
          final available = width -
              (padding is EdgeInsets
                  ? (padding as EdgeInsets).horizontal
                  : UiTokens.gapLg * 2);
          final cellWidth = cellWidthFor(available, columns, spacing: spacing);
          return SliverGrid(
            // 700：定高 mainAxisExtent 让滚动范围精确，惯性手感更实。
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisExtent: PosterCard.heightFor(cellWidth),
              crossAxisSpacing: spacing,
              mainAxisSpacing: spacing,
            ),
            delegate: SliverChildBuilderDelegate(
              // 687/820：错峰入场（只播一次）+ 每项独立图层。
              (context, index) => RepaintBoundary(
                child: StaggerReveal(
                  index: index,
                  itemKey: itemKey(items[index]),
                  // 820：滚动边缘轻微退后（Apple TV 纵深）。
                  child: ScrollEdgeParallax(
                    enabled: edgeParallax,
                    child: itemBuilder(context, items[index], index),
                  ),
                ),
              ),
              childCount: items.length,
            ),
          );
        },
      ),
    );
    return sliver;
  }
}
