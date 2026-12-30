import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:himi_syncwatch/models/hero_rating.dart';
import 'package:himi_syncwatch/utils/motion.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/services/hero_ratings_service.dart';
import 'package:himi_syncwatch/utils/emby_image_url.dart';
import 'package:himi_syncwatch/widgets/dots_ellipsis_text.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';
import 'package:himi_syncwatch/widgets/ratings_badge_row.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import '../core/ui_tokens.dart';
import 'package:himi_syncwatch/theme/app_type.dart';

typedef HomeHeroImageBuilder = Widget Function(
  String url, {
  BoxFit fit,
  int? cacheWidth,
  bool transparent,
  Widget? errorWidget,
  FilterQuality filterQuality,
});

class HomeHeroItem {
  const HomeHeroItem({
    required this.title,
    this.id,
    this.imageUrl,
    this.thumbUrl,
    this.heroWideUrl,
    this.backdropUrl,
    this.logoUrl,
    this.year,
    this.rating,
    this.genres = const [],
    this.overview,
    this.ratingQuery,
    this.payload,
    this.heroTier = 0,
  });

  final String title;

  /// 条目 id（789 持久化用：下次启动按 id 命中磁盘缓存）。
  final String? id;

  final String? imageUrl;

  /// 缩略图（16:9 宽图，Emby `Images/Thumb`）。
  final String? thumbUrl;

  /// 790：探测（ImageInfo）挑出的**宽图 URL**（Backdrop/索引最优），
  /// Win/TV 轮播首选；探测不可用时为 null（回退 [backdropUrl]）。
  final String? heroWideUrl;

  /// 横版背景图（698 N78：桌面轮播/详情 hero 用 16:9 横图，null 回退竖海报）。
  final String? backdropUrl;

  /// 791：宽图档位（1=4K / 2=FHD / 3=尺寸未知 / 0=手机或封面兜底）。
  /// 抽轮播时按档位升序优先，保证 4K 源先用完再降级。
  final int heroTier;
  final String? logoUrl;
  final String? year;
  final double? rating;
  final List<String> genres;

  /// 剧情简介（轮播底部 2 行截断展示；空则不渲染）。
  final String? overview;

  /// 多平台评分查询参数（null = 不渲染徽章行）。
  final HeroRatingQuery? ratingQuery;

  final Object? payload;

  /// 789：持久化（下次启动按此集合渲染，图已在磁盘缓存）。
  Map<String, Object?> toCacheJson() {
    final p = payload;
    return {
      'id': id,
      'title': title,
      'type': p is MediaItem ? p.type : 'Movie',
      'imageUrl': imageUrl,
      'thumbUrl': thumbUrl,
      'heroWideUrl': heroWideUrl,
      'backdropUrl': backdropUrl,
      'logoUrl': logoUrl,
      'year': year,
      'rating': rating,
      'genres': genres,
      'overview': overview,
      'heroTier': heroTier,
    };
  }

  /// 反序列化；payload 用最小 [MediaItem]（点击跳详情只需 id/name）。
  static HomeHeroItem? fromCacheJson(Map<String, Object?> m) {
    final id = m['id'] as String?;
    final title = m['title'] as String?;
    if (id == null || id.isEmpty || title == null || title.isEmpty) {
      return null;
    }
    return HomeHeroItem(
      title: title,
      id: id,
      imageUrl: m['imageUrl'] as String?,
      thumbUrl: m['thumbUrl'] as String?,
      heroWideUrl: m['heroWideUrl'] as String?,
      backdropUrl: m['backdropUrl'] as String?,
      logoUrl: m['logoUrl'] as String?,
      year: m['year'] as String?,
      rating: (m['rating'] as num?)?.toDouble(),
      genres: (m['genres'] as List?)?.cast<String>() ?? const [],
      overview: m['overview'] as String?,
      heroTier: (m['heroTier'] as num?)?.toInt() ?? 0,
      payload: MediaItem(
        id: id,
        name: title,
        type: (m['type'] as String?) ?? 'Movie',
      ),
    );
  }

  factory HomeHeroItem.fromMediaItem(
    MediaItem item, {
    Object? payload,
    String? heroWideUrl,
    int heroTier = 0,
    bool stripBackdrop = false,
  }) {
    return HomeHeroItem(
      title: item.name,
      id: item.id,
      heroWideUrl: heroWideUrl,
      heroTier: heroTier,
      // 698 N1：手机轮播用电影封面（Primary 海报）；N78 桌面改用横版背景图。
      imageUrl: item.posterUrl,
      thumbUrl: item.thumbUrl,
      // 791：封面兜底时清掉 backdropUrl——否则宽图模式会回退到**不合格**
      // 的低清 Backdrop（用户拍板只取 1920/3840），封面竖版裁切更好看。
      backdropUrl: stripBackdrop ? null : item.backdropUrl,
      logoUrl: item.logoUrl,
      year: item.year,
      rating: item.communityRating,
      genres: item.genres.take(3).toList(),
      overview: item.overview,
      ratingQuery: HeroRatingQuery.fromMediaItem(item),
      payload: payload ?? item,
    );
  }
}

String? ambientBackdropUrl(String? url) {
  if (url == null || url.isEmpty) return null;
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return url;
  final query = Map<String, String>.from(uri.queryParameters);
  query.remove('maxHeight');
  query['maxWidth'] = '320';
  query['quality'] = '70';
  return uri.replace(queryParameters: query).toString();
}

/// 833：轮播图直接清晰显示——**不走** 701 blur-up（先模糊后渐清晰）与
/// 820 渐进（先小图后大图）两层过渡（用户拍板去除，仅限轮播；
/// 全站其它 EmbyImage 保持两层机制不变）。
Widget embyHeroImageBuilder(
  String url, {
  BoxFit fit = BoxFit.cover,
  int? cacheWidth,
  bool transparent = false,
  Widget? errorWidget,
  FilterQuality filterQuality = FilterQuality.low,
}) {
  return EmbyImage(
    url: url,
    fit: fit,
    cacheWidth: cacheWidth,
    filterQuality: filterQuality,
    progressive: false, // 833：关 820 先小图后大图
    fadeInDuration: Duration.zero, // 833：关 701 blur-up（直接清晰）
    placeholder: transparent ? const SizedBox.shrink() : null,
    errorWidget: errorWidget ?? (transparent ? const SizedBox.shrink() : null),
  );
}

/// 首页顶部随机海报轮播（非 TV）：每 [interval] 自动切页，末页回卷首页。
///
/// 页码由外层 [controller] 驱动；切页通过 [onPageChanged] 通知外层更新
/// 虚化背景与当前索引。用户手动拖动会重置自动计时。
class HomeHeroCarousel extends StatefulWidget {
  /// 836（方案 D）：自动切换的叠化时长（正常 / TV 轻量档）。
  static const Duration transitionDuration = Duration(milliseconds: 800);
  static const Duration leanTransitionDuration = Duration(milliseconds: 600);

  const HomeHeroCarousel({
    super.key,
    required this.items,
    required this.controller,
    required this.height,
    required this.onPageChanged,
    this.onTap,
    // 792：全平台统一 8s（5s 被嫌切太快）。
    this.interval = const Duration(seconds: 8),
    this.onUserInteract,
    this.imageBuilder = embyHeroImageBuilder,
    this.ratingsService,
    this.wide = false,
    this.lean = false,
  });

  final List<HomeHeroItem> items;
  final PageController controller;
  final double height;
  final ValueChanged<int> onPageChanged;
  final void Function(HomeHeroItem item)? onTap;
  final HomeHeroImageBuilder imageBuilder;

  /// 多平台评分服务（null = 不渲染徽章行）。
  final HeroRatingsSource? ratingsService;

  /// 宽屏布局（TV 横屏）：与桌面一致——16:9 横图 + 更矮护栏 + 大 logo 槽。
  /// 平台非桌面但屏幕横置（如 TV）时由调用方传 true 强制走宽屏分支。
  final bool wide;

  /// 轻量动效（TV / 低端盒子）：跳过逐帧视差、加强压暗与安全边距，
  /// 仅保留静态 slide（仍尊重系统"减少动画"）。由调用方按 TV 传 true。
  final bool lean;

  /// 自动切换间隔（默认 5 秒）。
  final Duration interval;

  /// 用户开始拖动时回调（用于暂停外层动画等）。
  final VoidCallback? onUserInteract;

  /// 高度双档（698 N7-C，借 SenPlayer「显示区比例贴图」）：显示区比例贴图种
  /// 比例，cover 裁切天然最小——轮播贴竖版海报 2:3、详情贴横版背景图
  /// （SenPlayer 详情实测 ~1.17:1）。**视口护栏**：高度不超屏高 ×
  /// [viewportCapRatio]（宽扁窗不撑破视口，懒列表照常建、信息块可点），
  /// 再钳 [heroHeightMin]~[heroHeightMax]。
  static const double carouselHeightRatio = 1.35;
  static const double detailHeightRatio = 0.85;
  static const double viewportCapRatio = 0.65;
  static const double heroHeightMin = 300;
  static const double heroHeightMax = 640;

  /// 698 N78：桌面（Windows/macOS/Linux）改用 16:9 横图 + 更矮的护栏。
  /// 708：按参考图实测比例——`min(宽×0.5625, 屏高×0.70)`，上限 480→720
  ///（旧 0.5/480 双钳制让 16:9 目标永不生效，实际 4:1 窄条被裁）。
  static const double desktopCarouselHeightRatio = 0.5625; // 16:9
  static const double desktopDetailHeightRatio = 0.5625;    // 16:9
  static const double desktopViewportCapRatio = 0.70;
  static const double desktopHeroHeightMin = 240;
  static const double desktopHeroHeightMax = 720;

  /// 708：Windows 标题 logo 显示宽（参考图 logo 约占 hero 宽 30%）。
  /// 仅 Windows 放大；macOS/Linux/手机/TV 保持 180。
  static const double windowsLogoWidth = 360;
  static const double logoWidth = 180;

  /// 708：Windows 才放大 logo（macOS/Linux 不动）。
  static bool get _isWindowsLogo =>
      defaultTargetPlatform == TargetPlatform.windows;

  /// 当前平台的 logo 显示宽。
  static double logoWidthOf() => _isWindowsLogo ? windowsLogoWidth : logoWidth;

  /// 桌面形态（Windows/macOS/Linux）。
  static bool get _isDesktop =>
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  static double _heroHeight(double byWidth, double screenHeight,
      {bool desktop = false}) {
    final cap = screenHeight * (desktop ? desktopViewportCapRatio : viewportCapRatio);
    final minH = desktop ? desktopHeroHeightMin : heroHeightMin;
    final maxH = desktop ? desktopHeroHeightMax : heroHeightMax;
    return (byWidth < cap ? byWidth : cap).clamp(minH, maxH);
  }

  /// 轮播高度（纯函数）：手机宽 × 1.35（贴 2:3 海报）、桌面/TV宽屏宽 × 0.5625
  /// （16:9 横图）+ 视口护栏。
  static double carouselHeightFor(double width, double screenHeight,
      {bool wide = false}) {
    // 785：Windows 首页轮播**满屏**——首屏只看到轮播，媒体库等内容全部
    // 需要滚动才可见（TV lean / 手机 / 其他平台维持原公式）。
    if (!wide && defaultTargetPlatform == TargetPlatform.windows) {
      return screenHeight;
    }
    final desktop = _isDesktop || wide;
    return _heroHeight(
        width * (desktop ? desktopCarouselHeightRatio : carouselHeightRatio),
        screenHeight,
        desktop: desktop);
  }

  /// 详情 hero 高度（纯函数）：手机宽 × 0.85、桌面/TV宽屏宽 × 0.5625（16:9）+ 视口护栏。
  static double detailHeightFor(double width, double screenHeight,
      {bool wide = false}) {
    final desktop = _isDesktop || wide;
    return _heroHeight(
        width * (desktop ? desktopDetailHeightRatio : detailHeightRatio),
        screenHeight,
        desktop: desktop);
  }

  /// 轮播 hero 图片源（789）：桌面/TV 优先**缩略图（Thumb，16:9 宽图、
  /// 通常 2666×1500+）**→ 缺 Thumb 回退 Backdrop → 最后回退封面（渲染层
  /// 按上部裁切）。手机仍用封面图。
  /// 790：Win/TV 只用 Backdrop（探测挑出的最优宽图优先）；手机用封面。
  static String? heroImageUrl(HomeHeroItem item, {bool wide = false}) =>
      (_isDesktop || wide)
          ? (item.heroWideUrl ?? item.backdropUrl ?? item.imageUrl)
          : item.imageUrl;

  /// 轮播高度（取 MediaQuery）。
  static double carouselHeightOf(BuildContext context, {bool wide = false}) {
    final size = MediaQuery.sizeOf(context);
    return carouselHeightFor(size.width, size.height, wide: wide);
  }

  /// 详情 hero 高度（取 MediaQuery）。
  static double detailHeightOf(BuildContext context, {bool wide = false}) {
    final size = MediaQuery.sizeOf(context);
    return detailHeightFor(size.width, size.height, wide: wide);
  }

  /// TV 稳妥轻量档轮播高度：16:9 横图，但护栏更矮（屏高×0.52，钳 240~560），
  /// 让下一行栏目露头提示可滚动。
  static double carouselHeightForLean(double width, double screenHeight) {
    final byWidth = width * desktopCarouselHeightRatio;
    final cap = screenHeight * 0.52;
    return (byWidth < cap ? byWidth : cap).clamp(240.0, 560.0);
  }

  static double carouselHeightOfLean(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return carouselHeightForLean(size.width, size.height);
  }

  /// 清晰图底部渐隐（761 hero 观感统一·全端单源）：底部渐隐到透明，溶进
  /// 全局氛围层（首页轮播 / 详情 hero 同款，防两页观感分家）。历史：v1.2.15
  /// 去「清晰→虚化」硬切；698 N71 加宽溶解带；698 N11 回退 v1.6.14 原版
  /// 观感（撤 N7/N9 收窄与模糊坡）；803 起亮暗统一 62% 起渐隐。
  /// 803：渐隐统一——亮暗同曲线。图片 62% 高度内完全清晰，62%~80%
  /// 柔和渐隐一半，80% 后加速淡完入氛围背景。
  static const LinearGradient imageFadeGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Colors.white,
      Colors.white,
      Color(0x80FFFFFF),
      Colors.transparent,
    ],
    stops: [0.0, 0.62, 0.80, 1.0],
  );

  /// 798：按主题亮度取图片底部渐隐——803 起亮暗两档**共用同一曲线**
  /// （[imageFadeGradient]）；保留本 API 作为单源入口（两页 hero 共用）。
  static LinearGradient imageFadeGradientFor(Brightness brightness) {
    return imageFadeGradient;
  }

  /// 可读性压暗罩（762 回调 60%——首页原值，两页单源共用；v1.6.81 曾折中
  /// 45%）。**底边必须归零**——本罩与背景蒙罩暗度叠加，底边留值会形成台阶
  ///（分割线）；底边归零后接缝两侧暗度连续。
  static const LinearGradient scrimGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Colors.transparent,
      Color(0x33000000),
      Color(0x99000000),
      Color(0x99000000),
      Colors.transparent,
    ],
    stops: [0.0, 0.45, 0.70, 0.84, 1.0],
  );

  /// TV 稳妥轻量档更深的可读性压暗（远看 + 亮画面），底部仍归零防分割线。
  /// 762：回原「更深」档（75/80%，与标准档 60% 保持可读性落差）。
  static const LinearGradient leanScrimGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Colors.transparent,
      Color(0x33000000),
      Color(0xC0000000),
      Color(0xCC000000),
      Colors.transparent,
    ],
    stops: [0.0, 0.32, 0.62, 0.86, 1.0],
  );

  /// 轻微文字投影（v1.2.17）：压暗罩底边归零后，浅色海报上的白色文字/
  /// 圆点需要兜底对比度。
  @visibleForTesting
  static const List<Shadow> lightTextShadows = [
    Shadow(color: Color(0xAA000000), blurRadius: 4),
  ];

  @override
  State<HomeHeroCarousel> createState() => _HomeHeroCarouselState();
}

class _HomeHeroCarouselState extends State<HomeHeroCarousel>
    with SingleTickerProviderStateMixin {
  Timer? _timer;
  int _index = 0;
  int? _transitionTarget;
  int? _previousIndex;
  late final AnimationController _crossfade = AnimationController(
    vsync: this,
    duration: HomeHeroCarousel.transitionDuration,
  );

  @override
  void initState() {
    super.initState();
    _crossfade.addStatusListener(_onCrossfadeStatus);
    _schedule();
  }

  @override
  void didUpdateWidget(covariant HomeHeroCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      _cancelTransition();
      _index =
          _index.clamp(0, widget.items.isEmpty ? 0 : widget.items.length - 1);
      _schedule();
    }
  }

  void _cancelTransition() {
    _crossfade.stop();
    _crossfade.value = 0;
    _transitionTarget = null;
    _previousIndex = null;
  }

  void _schedule() {
    _timer?.cancel();
    if (widget.items.length < 2) return;
    _timer = Timer(widget.interval, _advance);
  }

  void _advance() {
    if (!mounted || widget.items.length < 2) return;
    if (_transitionTarget != null) return;
    final next = (_index + 1) % widget.items.length;
    _schedule();
    // 836（方案 D）：减少动画时直接切页；其余走叠化过渡（不再 420ms 整页横推）。
    if (Motion.reduced(context)) {
      _index = next;
      widget.onPageChanged(next);
      if (widget.controller.hasClients) {
        widget.controller.jumpToPage(next);
      }
      if (mounted) setState(() {});
      return;
    }
    _startAutoTransition(next);
  }

  void _startAutoTransition(int next) {
    _previousIndex = _index;
    setState(() {
      _index = next;
      _transitionTarget = next;
    });
    widget.onPageChanged(next);
    _crossfade.duration = widget.lean
        ? HomeHeroCarousel.leanTransitionDuration
        : HomeHeroCarousel.transitionDuration;
    _crossfade.forward(from: 0);
  }

  void _onCrossfadeStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _transitionTarget == null) {
      return;
    }
    _completeTransition();
  }

  void _completeTransition() {
    final target = _transitionTarget;
    if (target == null) return;
    _crossfade.stop();
    _crossfade.value = 0;
    _transitionTarget = null;
    _previousIndex = null;
    if (widget.controller.hasClients) {
      widget.controller.jumpToPage(target);
    }
    if (mounted) setState(() {});
  }

  void _onPageChanged(int i) {
    _schedule();
    if (i == _index) return;
    if (mounted) setState(() => _index = i);
    widget.onPageChanged(i);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _crossfade.removeStatusListener(_onCrossfadeStatus);
    _crossfade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return SizedBox(height: widget.height);
    final target = _transitionTarget;
    final reduced = Motion.reduced(context);
    final targetSlide = target == null
        ? null
        : _HeroSlide(
            item: items[target],
            imageBuilder: widget.imageBuilder,
            onTap: widget.onTap,
            ratingsService: widget.ratingsService,
            wide: widget.wide,
            lean: widget.lean,
            interval: widget.interval,
            active: false,
            revealContent: !widget.lean && !reduced,
          );
    return SizedBox(
      height: widget.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            ignoring: _transitionTarget != null,
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                // 手动拖动：重置计时，避免拖动中/刚结束后被自动切走
                if (n is ScrollStartNotification ||
                    n is UserScrollNotification) {
                  if (_transitionTarget != null) {
                    _completeTransition();
                  }
                  widget.onUserInteract?.call();
                  _schedule();
                }
                return false;
              },
              child: PageView.builder(
                controller: widget.controller,
                itemCount: items.length,
                // 700（流畅度）：相邻页常驻预热——自动翻页不再闪白/掉帧
                //（旧预热链路随背景方案换代退役，此处补回最简路径）。
                allowImplicitScrolling: true,
                onPageChanged: _onPageChanged,
                itemBuilder: (context, index) {
                  final active = index == _index ||
                      (_transitionTarget != null && index == _previousIndex);
                  // 687：滚动视差——背景图随页面切换以 0.5 倍速平移，
                  // 制造纵深（前景文字保持原位）。系统减少动画时关闭。
                  // 700（动效）：视差下沉到 _HeroSlide 内部**分层差速**——
                  // 图层快、文字层慢，翻页更有立体纵深（不再是整页同速平移）。
                  final slide = _HeroSlide(
                    item: items[index],
                    imageBuilder: widget.imageBuilder,
                    onTap: widget.onTap,
                    ratingsService: widget.ratingsService,
                    wide: widget.wide,
                    lean: widget.lean,
                    interval: widget.interval,
                    active: active,
                  );
                  if (widget.lean || Motion.reduced(context)) return slide;
                  return AnimatedBuilder(
                    animation: widget.controller,
                    builder: (context, child) {
                      double delta = 0;
                      if (widget.controller.hasClients &&
                          widget.controller.position.haveDimensions) {
                        final page = widget.controller.page ?? index.toDouble();
                        delta = (index - page).clamp(-1.0, 1.0);
                      }
                      // 836（方案 D）：手动滑动也带淡入淡出 + 轻缩放，
                      // 不再是直直硬推；静止当前页 delta=0 → 原样显示。
                      final opacity =
                          (1.0 - delta.abs() * 0.45).clamp(0.0, 1.0);
                      final scale = delta >= 0
                          ? 1.0 + 0.05 * delta
                          : 1.0 + 0.03 * (-delta);
                      return Opacity(
                        opacity: opacity.toDouble(),
                        child: Transform.scale(
                          scale: scale.toDouble(),
                          child: _ParallaxScope(
                            dx: delta * 60,
                            child: child!,
                          ),
                        ),
                      );
                    },
                    child: slide,
                  );
                },
              ),
            ),
          ),
          // 836（方案 D）：自动切换叠化层——新图原位渐显 + 轻缩放，
          // 旧页在下方同步渐隐；结束后跳到目标页并移除覆盖层。
          if (targetSlide != null)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _crossfade,
                  builder: (context, child) {
                    final raw = _crossfade.value;
                    final t = widget.lean
                        ? raw
                        : Curves.easeInOutCubic.transform(raw);
                    final scale = widget.lean ? 1.0 : 1.05 - 0.05 * t;
                    return Opacity(
                      opacity: t.clamp(0.0, 1.0),
                      child: Transform.scale(scale: scale, child: child),
                    );
                  },
                  child: targetSlide,
                ),
              ),
            ),
          if (items.length > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: 10,
              child: _Dots(count: items.length, index: _index),
            ),
        ],
      ),
    );
  }
}

/// 700（动效）：轮播视差量（像素）由祖先注入；图层取全量、文字层取 0.35
/// 倍——差速位移制造纵深（图快文慢）。
class _ParallaxScope extends InheritedWidget {
  const _ParallaxScope({required this.dx, required super.child});
  final double dx;
  static double maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ParallaxScope>()?.dx ?? 0;
  @override
  bool updateShouldNotify(_ParallaxScope old) => dx != old.dx;
}

class _HeroSlide extends StatelessWidget {
  const _HeroSlide({
    required this.item,
    required this.imageBuilder,
    this.onTap,
    this.ratingsService,
    this.wide = false,
    this.lean = false,
    this.interval = const Duration(seconds: 8),
    this.active = true,
    this.revealContent = false,
  });
  final HomeHeroItem item;
  final HomeHeroImageBuilder imageBuilder;
  final void Function(HomeHeroItem item)? onTap;
  final HeroRatingsSource? ratingsService;
  final bool wide;
  final bool lean;

  /// 836（方案 D）：当前是否处于激活展示期——Ken Burns 只在激活后启动，
  /// 预构建的相邻页不再提前放大完。
  final bool active;

  /// 836（方案 D）：叠化层启用文字错峰入场（正常 PageView 页直出，不重播）。
  final bool revealContent;

  /// 786：停留时长（= 父级切页间隔），驱动 Ken Burns 缩放节奏。
  final Duration interval;

  /// 786：图层本体——Backdrop（横版）直接 cover 满幅；仅当**缺 Backdrop**
  /// 回退封面图时才按上部裁切（竖版 2:3 顶部对齐，标题区优先）。
  Widget _heroImageLayer(
    HomeHeroItem item,
    String? bg,
    double dx,
    double width,
    double dpr,
    int heroW, {
    required bool wide,
    required HomeHeroImageBuilder imageBuilder,
  }) {
    return Transform.translate(
      // 图层：视差全量平移（前景快、制造贴前纵深）。
      offset: Offset(dx, 0),
      child: (HomeHeroCarousel._isDesktop &&
              !wide &&
              item.backdropUrl == null)
          // 784：封面兜底才上部裁切（竖版按宽度铺满、顶部对齐）。
          ? LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                return ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minWidth: w,
                    maxWidth: w,
                    minHeight: 0,
                    maxHeight: double.infinity,
                    child: SizedBox(
                      width: w,
                      height: w * 1.5,
                      child: imageBuilder(
                        embyImageUrlForSlot(
                                bg, EmbyImageSlot.hero, width, dpr) ??
                            bg!,
                        fit: BoxFit.cover,
                        cacheWidth: heroW,
                        transparent: true,
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                  ),
                );
              },
            )
          : imageBuilder(
              embyImageUrlForSlot(bg, EmbyImageSlot.hero, width, dpr) ?? bg!,
              fit: BoxFit.cover,
              cacheWidth: heroW,
              transparent: true,
              filterQuality: FilterQuality.high,
            ),
    );
  }

  Widget _heroFadeContent(
    BuildContext context, {
    required bool light,
    required LinearGradient scrim,
    required Widget image,
  }) {
    if (!light) return image;
    return Stack(
      fit: StackFit.expand,
      children: [
        image,
        DecoratedBox(decoration: BoxDecoration(gradient: scrim)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bg = HomeHeroCarousel.heroImageUrl(item, wide: wide);
    final logo = item.logoUrl;
    final rating = item.rating;
    final year = item.year;
    final genres = item.genres;
    final overview = item.overview?.trim();
    final query = item.ratingQuery;

    // 698 N5-A/N7-D：分槽位取图——hero 大图宁大勿糊（q90、cap 3000、dpr
    // 封 3 用满物理像素）、Logo 不抠质量（cap 800/q100）。
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final width = MediaQuery.sizeOf(context).width;
    // 708：Logo 目标宽按平台（Windows 360 / 其余 180），槽位钳 300~800。
    final logoDisplayW = HomeHeroCarousel.logoWidthOf();
    final logoW = embyImageSlotWidth(EmbyImageSlot.logo, logoDisplayW, dpr);
    final heroW = embyImageSlotWidth(EmbyImageSlot.hero, width, dpr);
    // 700（动效）：图/文差速视差——图层全量、文字层 0.35 倍，翻页纵深。
    final dx = _ParallaxScope.maybeOf(context);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap == null ? null : () => onTap!(item),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 满幅大图（N7-A 构图回归，SenPlayer 同款）：竖版海报 cover 居中
          // 裁切满幅铺开；底部窄带渐隐到透明（N7-B：0.88 起渐隐，画面主体
          // 全量呈现），露出下层同源虚化海报，接缝自然溶解无硬边
          // （v1.2.15；与 home_screen 的虚化背景共用同一取图优先级）。
          // 700（流畅度）：RepaintBoundary 固化 ShaderMask+图层——轮播滑动
          // 只移动合成层，不逐帧重算渐隐着色/解码图。
          // 793：**双层 ClipRect** 补漏光白线/分层感（见 [HeroFadeMask]）。
          // 798：亮色系把底部压暗罩一起放进 ShaderMask 随图片渐隐——否则
          // 黑色压暗罩会压暗图片已淡出区域的明亮氛围背景，形成「分割感」；
          // 暗色系保持原兄弟层级（零回归）。
          HeroFadeMask(
            child: _heroFadeContent(
              context,
              light: !HimiColors.of(context).isDark,
              scrim: lean
                  ? HomeHeroCarousel.leanScrimGradient
                  : HomeHeroCarousel.scrimGradient,
              image: bg == null
                  ? const SizedBox.shrink()
                  : Transform.translate(
                      // 图层：视差全量平移（前景快、制造贴前纵深）。
                      offset: Offset(dx, 0),
                      // 836（方案 D）：停留下慢缩放只在激活期启动；减少动画 /
                      // TV 轻量档直出（叠化层单独做透明度过渡）。
                      child: (Motion.reduced(context) || lean)
                          ? _heroImageLayer(item, bg, dx, width, dpr, heroW,
                              wide: wide, imageBuilder: imageBuilder)
                          : _KenBurnsFade(
                              duration: interval,
                              active: active,
                              child: _heroImageLayer(item, bg, dx, width, dpr,
                                  heroW,
                                  wide: wide, imageBuilder: imageBuilder),
                            ),
                    ),
            ),
          ),
          // 底部压暗（暗色系）：保证标题/信息可读；底边归零（v1.2.17），
          // 接缝暗度完全由背景蒙罩连续提供，避免叠加出暗带。
          // 729：TV 稳妥轻量档用更深压暗（远看可读）。
          if (HimiColors.of(context).isDark)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: lean
                    ? HomeHeroCarousel.leanScrimGradient
                    : HomeHeroCarousel.scrimGradient,
              ),
            ),
          // 789：去色带噪点**只盖底部压暗区**（主图零噪点，暗场更干净）。
          Align(
            alignment: Alignment.bottomCenter,
            child: FractionallySizedBox(
              heightFactor: 0.62,
              child: const IgnorePointer(
                child: RepaintBoundary(child: _HeroGrain()),
              ),
            ),
          ),
          Positioned(
            // 729：TV 加 overscan 安全边距（左右≈4%、底部加大），防电视裁边。
            left: lean ? (width * 0.04).clamp(16.0, 64.0) : 20,
            right: lean ? (width * 0.04).clamp(16.0, 64.0) : 20,
            bottom: lean ? 40 : 30,
            child: Transform.translate(
              // 文字层：视差 0.35 倍慢速——与图层差速，翻页纵深（图快文慢）。
              offset: Offset(dx * 0.35, 0),
              child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _RevealIn(
                  reveal: revealContent,
                  delayMs: 0,
                  child: logo != null && logo.isNotEmpty
                    ? SizedBox(
                    // 708：高度随平台宽（180→54 / 360→108），contain 保比例。
                    height: logoDisplayW > 180 ? 108 : 54,
                    child: imageBuilder(
                      // 698 N5-A：Logo 槽位不抠质量（cap 800/q100）；原图常为
                      // 数 MB 透明 PNG，按显示需要追加尺寸提示 + 同宽解码。
                      embyImageUrlForSlot(
                              logo, EmbyImageSlot.logo, logoDisplayW, dpr) ??
                          logo,
                      fit: BoxFit.contain,
                      cacheWidth: logoW,
                      errorWidget: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          // 819：大字号光学字距收紧（Apple 风，视觉更「贵」）。
                          letterSpacing: AppType.trackingDisplay,
                          shadows: HomeHeroCarousel.lightTextShadows,
                        ),
                      ),
                    ),
                  )
                : Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      // 819：大字号光学字距收紧。
                      letterSpacing: AppType.trackingDisplay,
                      shadows: HomeHeroCarousel.lightTextShadows,
                    ),
                  ),
                ),
                if (rating != null || year != null || genres.isNotEmpty) ...[
                  _RevealIn(
                    reveal: revealContent,
                    delayMs: 90,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 8),
                        _MetaRow(rating: rating, year: year, genres: genres),
                      ],
                    ),
                  ),
                ],
                if (overview != null && overview.isNotEmpty) ...[
                  _RevealIn(
                    reveal: revealContent,
                    delayMs: 160,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 8),
                        // 简介：最多 2 行，三点省略号仅末行（698 N13；与详情
                        // 简介同款 DotsEllipsisText）。
                        DotsEllipsisText(
                          overview,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            height: 1.5,
                            shadows: HomeHeroCarousel.lightTextShadows,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (query != null && ratingsService != null) ...[
                  _RevealIn(
                    reveal: revealContent,
                    delayMs: 230,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 8),
                        // 多平台评分徽章行（698）：品牌图标 + 分数，缺哪枚隐藏。
                        HeroRatingsLoader(
                          query: query,
                          service: ratingsService!,
                          iconSize: 15,
                          alignment: WrapAlignment.center,
                          textStyle: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            shadows: HomeHeroCarousel.lightTextShadows,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 793/794：hero 顶部清晰图渐隐层（底部渐隐到透明，溶进全局氛围背景）。
///
/// **外层 ClipRect + 内层 ClipRect + 底边守卫**（缺一不可）：
/// - **外层 ClipRect**：把 ShaderMask 层整体裁回 hero 盒子；
/// - **内层 ClipRect**：包住会做 KenBurns `Transform.scale`（1.0→1.04）/
///   视差平移的子层——`ShaderMask(BlendMode.dstIn)` 的遮罩只在自身
///   `maskRect` 内生效，子层画到盒子外的部分是**未经过渐隐的原图**，
///   会在轮播与内容交界处露出亮/白边（「白色漏光」+「分层感」）；
/// - **底边守卫 [bottomGuard]**：逻辑像素硬裁剪在底边落在分数像素时，
///   栅格化可能多算最后 1 行物理像素——那行正好是遮罩矩形底边没盖到的
///   原图（794 真机截图实测：1 物理像素高、颜色随画面横向变化的亮线）。
///   内层内容只画到 `height - bottomGuard`（留 ≥ 数物理像素），遮罩底边
///   那 1 行物理像素为空（透明），彻底杜绝漏光。
class HeroFadeMask extends StatelessWidget {
  const HeroFadeMask({super.key, required this.child});

  final Widget child;

  /// 794：内层图片内容距 ShaderMask 盒子底边让出的逻辑像素。
  ///
  /// 4 逻辑像素在 dpr 3 下 ≈ 12 物理像素，远大于硬裁剪取整偏差（≤1 物理
  /// 像素）——底边守卫区只落在渐隐末段（mask α ≈ 1~2%），视觉无感；
  /// 同时保证遮罩矩形底边那行物理像素里没有任何已绘制内容。
  static const double bottomGuard = 4;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: RepaintBoundary(
        child: ShaderMask(
          shaderCallback: (rect) => HomeHeroCarousel.imageFadeGradientFor(
                  Theme.of(context).brightness)
              .createShader(rect),
          blendMode: BlendMode.dstIn,
          child: Padding(
            key: const ValueKey('heroFadeBottomGuard'),
            // 渐隐梯度仍按完整 hero 高度计算（ShaderMask 盒子 = hero 盒子）。
            padding: const EdgeInsets.only(bottom: bottomGuard),
            child: ClipRect(
              key: const ValueKey('heroFadeClippedContent'),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({this.rating, this.year, this.genres = const []});

  final double? rating;
  final String? year;
  final List<String> genres;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      color: Colors.white70,
      fontSize: 13,
      // 698 N10-C：等宽数字（tnum）——年份/评分列对齐、滚动不跳。
      fontFeatures: [ui.FontFeature.tabularFigures()],
      shadows: HomeHeroCarousel.lightTextShadows,
    );
    final parts = <Widget>[];
    void sep() {
      if (parts.isNotEmpty) {
        parts.add(const Padding(
          padding: EdgeInsets.symmetric(horizontal: 6),
          child: Text('·', style: style),
        ));
      }
    }

    if (rating != null) {
      parts.add(const Icon(Icons.star, size: 15, color: Colors.amber));
      parts.add(const SizedBox(width: 3));
      parts.add(Text(rating!.toStringAsFixed(1), style: style));
    }
    if (year != null && year!.isNotEmpty) {
      sep();
      parts.add(Text(year!, style: style));
    }
    if (genres.isNotEmpty) {
      sep();
      parts.add(Text(genres.join(' '), style: style));
    }

    return Row(mainAxisSize: MainAxisSize.min, children: parts);
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == index ? 16 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == index ? Colors.white : Colors.white38,
              borderRadius: BorderRadius.circular(UiTokens.radiusXs),
              // 压暗罩底边归零后圆点落在较亮背景上，轻微投影兜底对比度。
              boxShadow: const [
                BoxShadow(color: Color(0x59000000), blurRadius: 3),
              ],
            ),
          ),
      ],
    );
  }
}

class HomeHeroBackground extends StatelessWidget {
  const HomeHeroBackground({
    super.key,
    required this.imageUrl,
    required this.heroHeight,
    this.imageBuilder = embyHeroImageBuilder,
  });

  final String? imageUrl;
  final double heroHeight;
  final HomeHeroImageBuilder imageBuilder;

  static const LinearGradient seamFadeGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Colors.white,
      Colors.white,
      Colors.transparent,
      Colors.transparent,
    ],
    stops: [0.0, 0.5, 0.73, 1.0],
  );

  @override
  Widget build(BuildContext context) {
    final source = imageUrl;
    final url = ambientBackdropUrl(source);
    if (url == null || url.isEmpty) return const SizedBox.shrink();
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 500),
      child: Stack(
        key: ValueKey(source),
        fit: StackFit.expand,
        children: [
          // 700（流畅度）：RepaintBoundary 固化重模糊层——blur(σ36) 逐帧重算
          // 是每帧最贵操作，固化后静态时零重绘。
          RepaintBoundary(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 36, sigmaY: 36),
              child: Transform.scale(
                scale: 1.35,
                child: KeyedSubtree(
                  key: const Key('homeAmbientImage'),
                  child: imageBuilder(
                    url,
                    fit: BoxFit.cover,
                    cacheWidth: 200,
                    transparent: true,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            key: const Key('homeAmbientSeamLayer'),
            top: 0,
            left: 0,
            right: 0,
            height: heroHeight * 2,
            child: ShaderMask(
              shaderCallback: (rect) => seamFadeGradient.createShader(rect),
              blendMode: BlendMode.dstIn,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 36, sigmaY: 36),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: heroHeight,
                      child: imageBuilder(
                        url,
                        fit: BoxFit.cover,
                        cacheWidth: 200,
                        transparent: true,
                      ),
                    ),
                    Positioned(
                      top: heroHeight,
                      left: 0,
                      right: 0,
                      height: heroHeight,
                      child: Transform.flip(
                        flipY: true,
                        child: KeyedSubtree(
                          key: const Key('homeAmbientSeamImage'),
                          child: imageBuilder(
                            url,
                            fit: BoxFit.cover,
                            cacheWidth: 200,
                            transparent: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.30),
                  Colors.black.withValues(alpha: 0.42),
                  // 698 N44：落底渐隐到透明（不再压 baseColor 纯色）——
                  // 全屏海报氛围 wash 透出，与轮播同源零分割。
                  Colors.transparent,
                  Colors.transparent,
                ],
                stops: const [0.0, 0.5, 0.85, 1.0],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 786（B+C+D）：轮播图层的观感增强——停留期 Ken Burns 缓慢放大、
/// 每页首建 150ms 淡入、叠一层极淡噪点消除渐变色带。
///
/// - Ken Burns：`1.0 → 1.04`（时长 = 切页间隔），曲线 easeOut——静图变
///   「活」图（Netflix/Plex 同款高级感）；
/// - 淡入：`Opacity` 0→1（150ms）——翻页不生硬跳变；
/// - 噪点：4px 网格伪随机种子（固定 seed，静态；RepaintBoundary 只画一次），
///   白/黑各约 3% 透明度平铺——8-bit 渐变的色带条纹消失。
class _KenBurnsFade extends StatelessWidget {
  const _KenBurnsFade({
    required this.child,
    required this.duration,
    this.active = true,
  });

  final Widget child;
  final Duration duration;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final hold = duration == Duration.zero
        ? const Duration(seconds: 6)
        : duration;
    // 836（方案 D）：只在 active 时从 1.0 缓慢放大到 1.04；预构建的相邻页
    // 保持 1.0 静止，避免还没上屏就把缩放跑完。key 随 active 切换重建，
    // 保证成为当前页时从头开始。
    return TweenAnimationBuilder<double>(
      key: ValueKey('kenBurns-$active'),
      tween: Tween(begin: 1.0, end: active ? 1.04 : 1.0),
      duration: active ? hold : Duration.zero,
      curve: Curves.easeOut,
      builder: (context, scale, child) => Transform.scale(
        scale: scale,
        child: child,
      ),
      child: child,
    );
  }
}

/// 836（方案 D）：文字错峰入场——叠化层中标题/元信息/简介依次淡入并轻上浮。
/// reveal=false 时直出（正常 PageView 页与 TV 轻量档零开销）。
class _RevealIn extends StatefulWidget {
  const _RevealIn({
    required this.child,
    required this.reveal,
    this.delayMs = 0,
  });

  final Widget child;
  final bool reveal;
  final int delayMs;

  static const int durationMs = 340;

  @override
  State<_RevealIn> createState() => _RevealInState();
}

class _RevealInState extends State<_RevealIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.delayMs + _RevealIn.durationMs),
  );

  @override
  void initState() {
    super.initState();
    if (widget.reveal) {
      _controller.forward();
    } else {
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.reveal) return widget.child;
    final total = widget.delayMs + _RevealIn.durationMs;
    final start = total <= 0 ? 0.0 : widget.delayMs / total;
    final anim = CurvedAnimation(
      parent: _controller,
      curve: Interval(start, 1.0, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: anim,
      builder: (context, child) {
        final v = anim.value;
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 10),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 786（D）：极淡噪点纹理（256×256、4px 网格、固定种子）。
class _HeroGrain extends StatelessWidget {
  const _HeroGrain();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _HeroGrainPainter(), size: Size.infinite);
  }
}

class _HeroGrainPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint();
    // 4px 网格 + 确定性伪随机（x*c1 ^ y*c2 取模），保证每帧一致（无闪烁）。
    // 788（用户反馈「能看到纹理」）：2px 细粒度、命中率 ~20%、
    // 透明度压到 ≤1.6%——去色带但对肉眼不可见。
    const step = 2.0;
    for (double y = 0; y < size.height; y += step) {
      for (double x = 0; x < size.width; x += step) {
        final k = (x.toInt() * 73856093) ^ (y.toInt() * 19349663);
        final v = k & 0xFF;
        if (v > 230) {
          paint.color = Colors.white.withValues(alpha: 0.012);
        } else if (v < 25) {
          paint.color = Colors.black.withValues(alpha: 0.016);
        } else {
          continue;
        }
        canvas.drawRect(Rect.fromLTWH(x, y, step, step), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_HeroGrainPainter oldDelegate) => false;
}
