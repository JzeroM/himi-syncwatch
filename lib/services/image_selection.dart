import 'media_server_service.dart';

/// 790：轮播挑图目标。
enum HeroImageTarget {
  /// 桌面/TV：只取 `Backdrop` 横图（满屏不裁）。
  wide,

  /// 手机：取 `Primary` 竖版封面。
  portrait,
}

/// 挑中的图片（类型 + 索引 + 原始尺寸）。
class HeroImagePick {
  const HeroImagePick({
    required this.imageType,
    required this.imageIndex,
    required this.width,
    required this.height,
  });

  final String imageType;
  final int imageIndex;
  final int width;
  final int height;

  @override
  String toString() =>
      '$imageType#$imageIndex ${width}x$height';
}

/// 790：按**真实分辨率 + 压缩质量**挑轮播图（纯函数，可单测）。
///
/// - wide（桌面/TV）：只用 `Backdrop`；`Width ≥ 1024`、宽高比 `≥1.4`（横图）、
///   每像素字节 `bpp ≥ 0.05`（淘汰低质/旧图）；
/// - portrait（手机）：只用 `Primary`；`Width ≥ 500`、竖版
///   （`宽/高 ≤ 0.9`）；bpp 只作同宽排序依据（小尺寸好图不误杀）；
/// - 排序：分辨率（Width）降序 → 同宽 bpp 降序（更高压缩质量优先）；
/// - 都不合格 → null（该条目不进轮播）。
HeroImagePick? pickHeroImage(
  List<ServerImageInfo> infos, {
  required HeroImageTarget target,
}) {
  Iterable<ServerImageInfo> pool;
  bool Function(ServerImageInfo) qualifies;
  switch (target) {
    case HeroImageTarget.wide:
      pool = infos.where((i) => i.imageType == 'Backdrop');
      qualifies = (i) =>
          i.width >= 1024 && i.aspect >= 1.4 && i.bitsPerPixel >= 0.05;
    case HeroImageTarget.portrait:
      pool = infos.where((i) => i.imageType == 'Primary');
      qualifies = (i) => i.width >= 500 && i.aspect <= 0.9;
  }

  final candidates = pool.where(qualifies).toList();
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
