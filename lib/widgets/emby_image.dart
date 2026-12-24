import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/services/emby_user_agent.dart';
import 'package:himi_syncwatch/services/fntv/fntv_auth.dart';
import 'package:himi_syncwatch/utils/motion.dart';

/// 【700】飞牛影视图片端点识别（`/v/api/v1/sys/img`）。
bool _isFnOsImage(String url) => url.contains('/v/api/v1/sys/img');

/// 【700】Authx 签名路径：含查询串（`?w=` 缩放参数参与签名）。
String _fnOsSignPath(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return '';
  return u.path + (u.hasQuery ? '?${u.query}' : '');
}

class EmbyImage extends ConsumerWidget {
  final String? url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? errorWidget;
  final Widget? placeholder;

  /// 解码目标宽（像素，已含 dpr）：非空时按此宽度解码，
  /// 避免原图全尺寸解码的主线程开销（网格/列表海报按显示宽传入）。
  final int? cacheWidth;

  /// 显式图片 Token：跨服务器聚合条目必须传来源服务器 Token。
  final String? accessToken;

  /// 显式 User-Agent：跨服务器聚合条目按来源服务器传（699 网关 UA 拦截）。
  final String? userAgent;

  /// 图片加载完成后的渐清晰时长（701 blur-up：模糊 → 清晰 + 淡入）；
  /// 小尺寸海报可缩短以减少迟滞感。
  final Duration fadeInDuration;

  /// 786：采样质量（默认 low 保持全站现状）；hero 大图传 high——
  /// 源图小于解码目标时（1080p 源/dpr 放大）放大采样不发糊。
  final FilterQuality filterQuality;

  const EmbyImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.errorWidget,
    this.placeholder,
    this.cacheWidth,
    this.accessToken,
    this.userAgent,
    this.fadeInDuration = const Duration(milliseconds: 250),
    this.filterQuality = FilterQuality.low,
    this.progressive = true,
  });

  /// 820：真渐进加载——先出缩略图、再淡入替换为清晰大图。
  ///
  /// 仅对**带 `maxWidth` 参数的 URL**（Emby/飞牛图床）生效，其它 URL
  /// 自动退回原行为（不能凭空缩略）。默认开启；列表里数量极多的场景
  /// 可关掉以减少并发请求。
  final bool progressive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (url == null || url!.isEmpty) {
      return errorWidget ?? _defaultError();
    }

    final config = ref.watch(embyConfigProvider);
    final token = accessToken ?? config?.accessToken;

    // 752：本地自定义库封面（file 路径，非 http）→ FileImage 直读，
    // 不走网络（`LocalLibraryCoverStore` 产物）。
    final isNetwork =
        url!.startsWith('http://') || url!.startsWith('https://');
    if (!isNetwork) {
      return EmbyImageBlurUp(
        image: ResizeImage.resizeIfNeeded(
          cacheWidth,
          null,
          FileImage(File(url!)),
        ),
        width: width,
        height: height,
        fit: fit,
        duration: fadeInDuration,
        filterQuality: filterQuality,
        placeholder: placeholder ?? Container(color: Colors.grey[850]),
        errorWidget: errorWidget ?? _defaultError(),
      );
    }

    final headers = <String, String>{
      // 【700】飞牛影视图片端点（/v/api/v1/sys/img）需 Authx 签名 + token，
      // 按 URL 形态识别（跨服务器聚合条目同样生效）；Emby 走 X-Emby-Token。
      if (_isFnOsImage(url!)) ...{
        'Authx': genFnAuthx(_fnOsSignPath(url!)),
        if (token != null && token.isNotEmpty) 'Authorization': token,
      } else if (token != null) ...{
        'X-Emby-Token': token,
      },
      // 699：UA 白名单网关拦截（见 kEmbyUserAgent）；跨服务器条目按来源
      // 服务器的自定义 UA。
      'User-Agent': resolveEmbyUserAgent(userAgent ?? config?.userAgent),
    };

    // 【701】blur-up：加载完成从模糊低清态 250~350ms 渐变到清晰。
    // 走 ImageProvider + 自有揭示层（[EmbyImageBlurUp]）：能拿到「首帧
    // 是否缓存直出」的信号——缓存命中零过渡不拖手感，网络异步加载才播
    // blur-up；占位/失败兜底与旧实现一致。
    // 【820】真渐进加载：先用**小图**秒出可视内容，再等大图就绪淡入替换。
    // 701 的 blur-up 只是对同一张大图做模糊渐变，首帧仍要等大图下载完；
    // 弱网/慢服（如公益服云盘直链）会空白好几秒。这里前置一级缩略图。
    final sourceUrl = url!;
    final thumbUrl = progressiveThumbUrl(sourceUrl, enabled: progressive);
    if (thumbUrl != null) {
      final fullUrl = sourceUrl;
      return Stack(
        fit: StackFit.passthrough,
        children: [
          // 小图：体积极小（实测 60px≈22KB），几乎立即出图。
          EmbyImageBlurUp(
            image: CachedNetworkImageProvider(thumbUrl, headers: headers),
            width: width,
            height: height,
            fit: fit,
            duration: const Duration(milliseconds: 120),
            filterQuality: FilterQuality.low,
            placeholder: placeholder ?? Container(color: Colors.grey[850]),
            errorWidget: const SizedBox.shrink(),
          ),
          // 大图：就绪后淡入覆盖小图（未就绪/失败保持透明，露出小图）。
          _ProgressiveOverlay(
            url: fullUrl,
            headers: headers,
            cacheWidth: cacheWidth,
            width: width,
            height: height,
            fit: fit,
            duration: fadeInDuration,
            filterQuality: filterQuality,
          ),
        ],
      );
    }

    return EmbyImageBlurUp(
      image: ResizeImage.resizeIfNeeded(
        cacheWidth,
        null,
        CachedNetworkImageProvider(url!, headers: headers),
      ),
      width: width,
      height: height,
      fit: fit,
      duration: fadeInDuration,
      filterQuality: filterQuality,
      // 默认占位用静态灰块（698）：转圈 spinner 是永动动画——图片未落定
      // 期间每张海报一个持续 ticker（列表滚动 N 张 = N 个永动源，拖累帧率），
      // 测试环境 pumpAndSettle 也因此永不收敛。静态占位 + 加载完成渐清晰
      // （[fadeInDuration]）为标准做法；需要转圈的调用方可经 [placeholder]
      // 显式传入。
      placeholder: placeholder ?? Container(color: Colors.grey[850]),
      errorWidget: errorWidget ?? _defaultError(),
    );
  }

  Widget _defaultError() {
    return Container(
      color: Colors.grey[800],
      child: const Center(
        child: Icon(Icons.movie, size: 48, color: Colors.grey),
      ),
    );
  }
}

/// 【701】blur-up 渐清晰揭示层：图片首帧就绪时从**模糊低清态**在
/// [duration]（默认 300ms，250~350ms 段）内渐变到清晰。
///
/// ## 行为
///
/// - 加载中（无帧）：显示 [placeholder]（默认静态灰块，**不阻塞首帧**）
/// - 异步加载完成：模糊（[blurSigma]）+ 淡入渐清晰，一次性过渡
/// - **缓存命中（同步直出）**：直接清晰显示，零过渡零开销
/// - 系统「减少动画」：直接清晰
/// - 加载失败：[errorWidget]（保持既有兜底）
///
/// 通用组件：`EmbyImage` 之外也可直接配任意 [ImageProvider] 使用。
/// 过渡期每帧生成一次 `ImageFilter`（仅 250~350ms 一次性），静置/
/// 缓存直出时无任何动画与滤镜开销。
class EmbyImageBlurUp extends StatefulWidget {
  const EmbyImageBlurUp({
    super.key,
    required this.image,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.duration = const Duration(milliseconds: 300),
    this.blurSigma = 6,
    this.placeholder,
    this.errorWidget,
    this.filterQuality = FilterQuality.low,
  });

  /// 图片源（网络/内存均可）。
  final ImageProvider image;

  /// 显示宽（透传 [Image.width]）。
  final double? width;

  /// 显示高（透传 [Image.height]）。
  final double? height;

  /// 填充方式。
  final BoxFit fit;

  /// 渐清晰时长（[Duration.zero] / 减少动画 = 直接清晰）。
  final Duration duration;

  /// 模糊起始强度（σ，随 t 线性衰减到 0）。
  final double blurSigma;

  /// 加载中占位（默认静态灰块）。
  final Widget? placeholder;

  /// 加载失败兜底（默认灰块 + 影片图标）。
  final Widget? errorWidget;

  /// 解码采样质量。
  final FilterQuality filterQuality;

  @override
  State<EmbyImageBlurUp> createState() => _EmbyImageBlurUpState();
}

class _EmbyImageBlurUpState extends State<EmbyImageBlurUp>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  /// 本次图片是否已开始揭示（每张图只播一次）。
  bool _revealed = false;

  @override
  void didUpdateWidget(covariant EmbyImageBlurUp old) {
    super.didUpdateWidget(old);
    _controller.duration = Motion.of(context, widget.duration);
    if (old.image != widget.image) {
      // 换图：重新进入「加载 → blur-up」流程。
      _revealed = false;
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Image(
      image: widget.image,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      filterQuality: widget.filterQuality,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (frame == null) {
          // 加载中：静态占位（不阻塞首帧、不挂永动动画）。
          return widget.placeholder ?? const _DefaultPlaceholder();
        }
        if (!_revealed) {
          _revealed = true;
          if (wasSynchronouslyLoaded ||
              Motion.reduced(context) ||
              // 833：Duration.zero = 显式关 blur-up（轮播用）——直接清晰，
              // 不起过渡（否则网络帧首达会闪一帧 σ6 模糊 + 占位垫底）。
              widget.duration == Duration.zero) {
            // 缓存命中 / 减少动画 / 显式零时长：直接清晰。
            _controller.value = 1;
          } else {
            _controller.duration = Motion.of(context, widget.duration);
            _controller.forward(from: 0);
          }
        }
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final t = _controller.value;
            if (t >= 1) return child!;
            // 渐清晰：模糊 + 淡入，占位垫底保持「模糊低清态」观感。
            return Stack(
              fit: StackFit.passthrough,
              children: [
                widget.placeholder ?? const _DefaultPlaceholder(),
                Opacity(
                  opacity: t.clamp(0.0, 1.0),
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: (1 - t) * widget.blurSigma,
                      sigmaY: (1 - t) * widget.blurSigma,
                    ),
                    child: child,
                  ),
                ),
              ],
            );
          },
          child: child,
        );
      },
      errorBuilder: (context, error, stackTrace) =>
          widget.errorWidget ?? const _DefaultError(),
    );
  }
}

class _DefaultPlaceholder extends StatelessWidget {
  const _DefaultPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(color: Color(0xFF303030)); // ≈ Colors.grey[850]
  }
}

class _DefaultError extends StatelessWidget {
  const _DefaultError();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0xFF424242), // ≈ Colors.grey[800]
      child: Center(
        child: Icon(Icons.movie, size: 48, color: Colors.grey),
      ),
    );
  }
}


/// 820：渐进加载的大图层——就绪后淡入盖住小图；未就绪/失败保持透明。
///
/// 用最朴素的 [Image] + `errorBuilder` 而不是 `FadeInImage`：
/// 后者失败时会抛到 FlutterError，而这里失败必须**安静回落到小图**。
class _ProgressiveOverlay extends StatelessWidget {
  const _ProgressiveOverlay({
    required this.url,
    required this.headers,
    required this.cacheWidth,
    required this.width,
    required this.height,
    required this.fit,
    required this.duration,
    required this.filterQuality,
  });

  final String url;
  final Map<String, String> headers;
  final int? cacheWidth;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Duration duration;
  final FilterQuality filterQuality;

  @override
  Widget build(BuildContext context) {
    // 「减少动画」：直接切换，不做淡入。
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Image(
      image: ResizeImage.resizeIfNeeded(
        cacheWidth,
        null,
        CachedNetworkImageProvider(url, headers: headers),
      ),
      width: width,
      height: height,
      fit: fit,
      filterQuality: filterQuality,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, wasSync) {
        if (wasSync || reduce) return child;
        return AnimatedOpacity(
          opacity: frame == null ? 0 : 1,
          duration: duration,
          curve: Curves.easeOut,
          child: child,
        );
      },
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );
  }
}


/// 820：把带 `maxWidth` 的图床 URL 换成**极小缩略图**版本（渐进加载前置级）。
///
/// 返回 null = 不适合渐进（调用方回退到原单图 + blur-up 流程）：
/// - [enabled] 为 false；
/// - URL 不带 `maxWidth` / `maxwidth`（非 Emby/飞牛图床，缩不了就别多打一次请求）。
///
/// 宽度取原值的 1/5 并夹在 40~120：实测 60px 海报约 22KB，几乎立即出图；
/// 过小会糊到看不出轮廓，过大则失去「秒出」的意义。
///
/// 【踩坑记录】此处正则**必须是 raw string**（`r'...'`）——
/// 普通字符串里的 `\d` 会变成字面 `d`，匹配不到 `maxWidth=280`，等于没做；
/// 另外要保留原分隔符（`?` / `&`），否则会拼出
/// `.../PrimarymaxWidth=56` 这种坏 URL。两条都有单测兜住。
String? progressiveThumbUrl(String url, {bool enabled = true}) {
  if (!enabled) return null;
  final m = RegExp(r'[?&](maxWidth|maxwidth)=(\d+)').firstMatch(url);
  if (m == null) return null;
  final origW = int.tryParse(m.group(2) ?? '') ?? 0;
  if (origW <= 0) return null;
  final thumbW = (origW / 5).round().clamp(40, 120);
  return url.replaceFirstMapped(
    RegExp(r'([?&])(?:maxWidth|maxwidth)=\d+'),
    (mm) => '${mm.group(1)}maxWidth=$thumbW',
  );
}
