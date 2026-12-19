import 'package:flutter/material.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/utils/emby_image_url.dart';
import 'package:himi_syncwatch/utils/media_time.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';
import 'package:himi_syncwatch/widgets/poster_hero.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import '../core/ui_tokens.dart';

/// 首页「继续观看」横卡：16:9 剧照 + 底部观看进度条 + 标题/副标题。
/// 电影：标题=片名、副标题=年份；集：标题=剧名、副标题=`S1:E10 - 集名`。
class ContinueWatchingCard extends StatelessWidget {
  const ContinueWatchingCard({
    super.key,
    required this.item,
    required this.width,
    this.onTap,
    this.onLongPress,
    this.serverBadge,
    this.accessToken,
  });

  final MediaItem item;
  final double width;
  final VoidCallback? onTap;

  /// 长按（触屏长按 / TV 长按 OK）：回调携带卡片全局矩形作菜单锚点。
  final void Function(Rect anchor)? onLongPress;

  /// 左上来源服务器角标（跨服务器聚合时显示）。
  final String? serverBadge;

  /// 显式图片 Token：跨服务器聚合条目使用来源服务器 Token。
  final String? accessToken;

  static const double textReservedHeight = 46;

  static double heightFor(double width) => width * 9 / 16 + textReservedHeight;

  /// 图区（16:9 剧照）高度：供横栏箭头垂直居中对齐使用。
  static double mediaHeightFor(double width) => width * 9 / 16;

  String get _title {
    if (item.isEpisode && (item.seriesName?.isNotEmpty ?? false)) {
      return item.seriesName!;
    }
    return item.name;
  }

  String? get _subtitle {
    if (item.isEpisode) {
      final s = item.parentIndexNumber ?? 0;
      final e = item.indexNumber ?? 0;
      return 'S$s:E$e - ${item.name}';
    }
    return item.year;
  }

  @override
  Widget build(BuildContext context) {
    // 704：进度三源兜底（上游构造路径丢字段也不影响显示）——
    // 百分比 → 位置/时长自算 → 时长再兜底 MediaSources[0]。
    final posMs = item.playbackPositionMs;
    final runTicks = item.runTimeTicks ??
        (item.mediaSources.isNotEmpty ? item.mediaSources.first.runTimeTicks : null);
    final runMs = (runTicks ?? 0) > 0 ? runTicks! ~/ 10000 : 0;
    final computed = (posMs > 0 && runMs > 0)
        ? (posMs / runMs * 100).clamp(0.0, 100.0)
        : 0.0;
    final basePct = item.playedPercentage.clamp(0.0, 100.0);
    final pct = basePct > 0 ? basePct : computed;
    final subtitle = _subtitle;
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 773（A）：卡片展开全入口——继续观看卡也参与 Hero 飞行；
          // 标签 = 详情落点 id（剧集进 `/detail/{seriesId}` → seriesId；
          // 电影 fallback item.id）。
          PosterHero(
            tag: posterHeroTag(item.seriesId ?? item.id),
            child: ClipRRect(
            borderRadius: BorderRadius.circular(UiTokens.radiusMd),
            child: SizedBox(
              height: width * 9 / 16,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Builder(builder: (context) {
                    // 698 N8-E：16:9 横卡用**背景图**（cover 满框不裁切），
                    // 封面兜底；card 槽位取图（w540/q85 同宽解码）。
                    final dpr = MediaQuery.devicePixelRatioOf(context);
                    final targetW =
                        embyImageSlotWidth(EmbyImageSlot.card, width, dpr);
                    final heroUrl = item.backdropUrl ?? item.posterUrl;
                    return EmbyImage(
                      url: embyImageUrlForSlot(
                              heroUrl, EmbyImageSlot.card, width, dpr) ??
                          heroUrl,
                      fit: BoxFit.cover,
                      accessToken: accessToken,
                      cacheWidth: targetW,
                    );
                  }),
                  if (serverBadge != null)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        constraints: BoxConstraints(
                          maxWidth: (width * 0.6).clamp(60, 180),
                        ),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.62),
                          borderRadius: BorderRadius.circular(UiTokens.radiusSm),
                        ),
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
                  // 704+：贴底进度条（照 SenPlayer）。
                  // 【布局坑】Stack 默认 loose 下 ColoredBox 无子=最小尺寸 0×0
                  // → 条从 700 起从未渲染过；必须 StackFit.expand +
                  // heightFactor 1 才能真正铺满。
                  // 705：上移 + 两端留距 + 小圆角收口（贴边到头观感糙）。
                  if (pct > 0)
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 6,
                      child: SizedBox(
                        height: 4,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(UiTokens.radiusXs),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              const ColoredBox(
                                key: ValueKey('watchProgressTrack'),
                                color: Colors.black38,
                              ),
                              FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: (pct / 100).clamp(0.02, 1.0),
                                heightFactor: 1,
                                child: const ColoredBox(
                                  key: ValueKey('watchProgressFill'),
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  // 704 A2：右下时间徽章（照 SenPlayer）——有位置即显示，
                  // 有时长显「02:55 / 21:17」，无时长显「02:55」。
                  // 705：上移到 14——进度条上移 6 后徽章悬在条上方不打架。
                  if (posMs > 0)
                    Positioned(
                      right: 6,
                      bottom: 14,
                      child: Text(
                        runMs > 0
                            ? '${formatWatchTime(posMs)} / ${formatWatchTime(runMs)}'
                            : formatWatchTime(posMs),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white,
                          shadows: [
                            Shadow(color: Colors.black54, blurRadius: 4),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          ),
          const SizedBox(height: 6),
          Text(
            _title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: HimiText.primary(context),
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (subtitle != null && subtitle.isNotEmpty)
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: HimiText.t62(context)),
            ),
        ],
      ),
    );
  }
}
