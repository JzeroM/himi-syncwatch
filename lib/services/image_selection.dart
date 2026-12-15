import 'media_server_service.dart';

/// 轮播挑图目标。
enum HeroImageTarget {
  /// 桌面/TV：只取 `Backdrop` 横图（满屏不裁）。
  wide,

  /// 手机：取 `Primary` 竖版封面。
  portrait,
}

/// 791：宽图（Backdrop）档位——只接受 3840×2160 / 1920×1080 两种源。
///
/// `rank` 越小越优先（4K → FHD → 尺寸未知）。
enum HeroWideTier {
  /// 4K：宽 ≥ 3840（3840×2160 / 4096×2160）。
  uhd(1),

  /// FHD：宽 1900–1999（典型 1920×1080）。
  fhd(2),

  /// 尺寸缺失（`Width/Height = 0`）——**保留为最低优先档**。
  ///
  /// Emby 的 `ImageInfo` 对未解析/远程图片可能不填尺寸（本库实测 `Size`
  /// 恒 0）。若把「未知」也淘汰，一旦服务端不填尺寸就会整批消失（791 的
  /// 直接教训），所以只能降权、不能排除。
  unknown(3);

  const HeroWideTier(this.rank);

  final int rank;

  /// 尺寸已知但不在两个目标分辨率内 → null（排除，不进轮播）。
  static HeroWideTier? of(ServerImageInfo i) {
    if (i.width <= 0 || i.height <= 0) return HeroWideTier.unknown;
    if (i.width >= 3840) return HeroWideTier.uhd;
    if (i.width >= 1900 && i.width < 2000) return HeroWideTier.fhd;
    return null;
  }
}

/// 挑中的图片（类型 + 索引 + 原始尺寸）。
class HeroImagePick {
  const HeroImagePick({
    required this.imageType,
    required this.imageIndex,
    required this.width,
    required this.height,
    this.tier,
  });

  final String imageType;
  final int imageIndex;
  final int width;
  final int height;

  /// 宽图档位（[HeroImageTarget.portrait] 为 null）。
  final HeroWideTier? tier;

  @override
  String toString() => '$imageType#$imageIndex ${width}x$height'
      '${tier == null ? '' : ' tier=${tier!.name}'}';
}

/// 791：按**档位分辨率**挑轮播图（纯函数，可单测）。
///
/// wide（桌面/TV）——只认 `Backdrop`：
/// - 只接受 `3840×2160`（宽 ≥3840）与 `1920×1080`（宽 1900–1999）两档；
/// - **尺寸未知（Width/Height=0）保留为最低优先档**（防整批消失）；
/// - 其他已知分辨率淘汰；**不再判 bpp / 宽高比**（bpp 在本库恒 0，误杀过
///   全部条目；两种目标分辨率本身即 16:9）。
///
/// portrait（手机）——只认 `Primary`：`Width ≥ 500` 且竖版
/// （`宽/高 ≤ 0.9`）；bpp 仅作同宽 tie-break。
///
/// 排序：档位（4K→FHD→未知）→ 宽度降序 → 同宽 `Size` 降序。
/// 返回 null = 该条目没有可用宽图（真正无 Backdrop）。
HeroImagePick? pickHeroImage(
  List<ServerImageInfo> infos, {
  required HeroImageTarget target,
}) {
  switch (target) {
    case HeroImageTarget.wide:
      final backdrops =
          infos.where((i) => i.imageType == 'Backdrop').toList(growable: false);
      if (backdrops.isEmpty) return null;
      final usable = <ServerImageInfo>[];
      final tiers = <ServerImageInfo, HeroWideTier>{};
      for (final i in backdrops) {
        final t = HeroWideTier.of(i);
        if (t == null) continue;
        usable.add(i);
        tiers[i] = t;
      }
      if (usable.isEmpty) return null;
      usable.sort((a, b) {
        final byTier = tiers[a]!.rank.compareTo(tiers[b]!.rank);
        if (byTier != 0) return byTier;
        final byWidth = b.width.compareTo(a.width);
        if (byWidth != 0) return byWidth;
        return b.sizeBytes.compareTo(a.sizeBytes);
      });
      final best = usable.first;
      return HeroImagePick(
        imageType: best.imageType,
        imageIndex: best.imageIndex,
        width: best.width,
        height: best.height,
        tier: tiers[best],
      );

    case HeroImageTarget.portrait:
      final primaries =
          infos.where((i) => i.imageType == 'Primary').toList(growable: false);
      final candidates = primaries
          .where((i) => i.width >= 500 && i.aspect <= 0.9)
          .toList();
      if (candidates.isEmpty) return null;
      candidates.sort((a, b) {
        final byWidth = b.width.compareTo(a.width);
        if (byWidth != 0) return byWidth;
        return b.bitsPerPixel.compareTo(a.bitsPerPixel);
      });
      final best = candidates.first;
      return HeroImagePick(
        imageType: best.imageType,
        imageIndex: best.imageIndex,
        width: best.width,
        height: best.height,
      );
  }
}
