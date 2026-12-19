import 'package:flutter/material.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/utils/emby_image_url.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';
import 'package:himi_syncwatch/widgets/poster_hero.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import '../core/ui_tokens.dart';

/// 收藏页「集」分区横版卡：16:9 剧照 + 标题（+ 剧名/N 集）在下方。
class FavoriteEpisodeCard extends StatelessWidget {
  const FavoriteEpisodeCard({
    super.key,
    required this.item,
    required this.width,
    this.onTap,
    this.accessToken,
    this.userAgent,
  });

  final MediaItem item;
  final double width;
  final VoidCallback? onTap;

  /// 721：来源服务器图片鉴权（跨服务器聚合必须传，见 [PosterCard.accessToken]）。
  final String? accessToken;

  /// 来源服务器自定义 UA。
  final String? userAgent;

  /// 图片下方文字区预留高（标题 + 副标题 + 间距）。764：按最大文字缩放
  /// 1.15 校准（行高 23+20 + 间距 6 + 余量）——横滑行定高下文字不再溢出。
  static const double textReservedHeight = 50;

  static double heightFor(double width) => width * 9 / 16 + textReservedHeight;

  /// 764：图区高度（横滑行箭头锚定用，与 [PosterCard.mediaHeightFor] 同构）。
  static double mediaHeightFor(double width) => width * 9 / 16;

  @override
  Widget build(BuildContext context) {
    final title =
        item.name.trim().isEmpty ? '第 ${item.indexNumber ?? 1} 集' : item.name;
    final subtitle = item.seriesName?.trim();
    return TvFocusable(
      radius: 12,
      onTap: onTap,
      // 764：定高卡片文本区封顶缩放（PosterCard 同款）——横滑行定高下
      // 大字体不撑破。
      child: MediaQuery.withClampedTextScaling(
        minScaleFactor: 0.8,
        maxScaleFactor: 1.15,
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 773（A）：卡片展开全入口——集卡也参与 Hero 飞行；标签 = 详情
          // 落点 id（剧集进 `/detail/{seriesId}` → seriesId；直链条目
          // fallback item.id）。
          PosterHero(
            tag: posterHeroTag(item.seriesId ?? item.id),
            child: ClipRRect(
            borderRadius: BorderRadius.circular(UiTokens.radiusMd),
            child: SizedBox(
              height: width * 9 / 16,
              child: Builder(builder: (context) {
                // 698 N9-F：收藏集卡走 card 槽位（w540/q90 同宽解码）。
                final dpr = MediaQuery.devicePixelRatioOf(context);
                return EmbyImage(
                  url: embyImageUrlForSlot(
                          item.posterUrl, EmbyImageSlot.card, width, dpr) ??
                      item.posterUrl,
                  fit: BoxFit.cover,
                  cacheWidth:
                      embyImageSlotWidth(EmbyImageSlot.card, width, dpr),
                  // 721：跨服务器条目透传来源服务器鉴权。
                  accessToken: accessToken,
                  userAgent: userAgent,
                );
              }),
            ),
          ),
          ),
          const SizedBox(height: 6),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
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
              style: TextStyle(fontSize: 12, color: Colors.grey[400]),
            ),
        ],
        ),
      ),
    );
  }
}
