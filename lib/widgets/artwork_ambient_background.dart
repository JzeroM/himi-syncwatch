/// 700（背景方案换代）：**沉浸式氛围背景**（Artwork-Adaptive Background）。
///
/// 全站唯一背景层（`app.dart` 根 Stack **第一个子项**，所有页面透明透出，
/// 不改任何现有布局/组件）：
///
/// 1. **取色**：当前色源（首页轮播项 / 详情页背景图）缩到 128px 跑
///    palette_generator——`dominant → muted → #0B0B0D` 兜底；
/// 2. **处理**：[ambientTint]——HSL 明度钳 0.10~0.18、饱和 ×0.6（只留
///    色调不留鲜艳感）；
/// 3. **呈现**：[ambientGradient] 纵向渐变——顶部处理色，45% 处融进底色，
///    下半屏纯底；[AnimatedContainer] 400ms easeInOut 交叉过渡不硬切；
/// 4. **性能**：结果按色源 id 缓存（[colorCache]，同图只算一次）；图片
///    加载完成后异步取色、算完再过渡进来，不阻塞首屏；
/// 5. **兜底**：图加载失败/取色失败 = 纯 `#0B0B0D`（不报错不留白）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/palette_provider.dart';
import 'package:himi_syncwatch/services/media_auth_headers.dart';
import 'package:himi_syncwatch/services/poster_palette.dart';

/// 纯底色（无色源 / 取色失败兜底）。
const Color kAmbientBase = Color(0xFF0B0B0D);

/// 主色处理（规格）：明度钳 0.10~0.18、饱和 ×0.6，只留色调。
Color ambientTint(Color source) {
  final hsl = HSLColor.fromColor(source);
  return hsl
      .withLightness(hsl.lightness.clamp(0.10, 0.18))
      .withSaturation(hsl.saturation * 0.6)
      .toColor();
}

/// 背景渐变（规格）：顶部处理色 → 45% 处融进底色 → 下半屏纯底。
Gradient ambientGradient(Color tint) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [tint, kAmbientBase, kAmbientBase],
      stops: const [0.0, 0.45, 1.0],
    );

/// 取色器签名（测试注入；生产走 [PosterPalette.extractAmbientSource]）。
typedef AmbientColorFetcher = Future<Color?> Function(String url,
    {Map<String, String>? headers});

/// 全局背景层定位 key（测试/回退用）。
final GlobalKey posterBackdropKey = GlobalKey(debugLabel: 'posterBackdrop');

class ArtworkAmbientBackground extends ConsumerStatefulWidget {
  const ArtworkAmbientBackground({super.key, this.fetchColor});

  /// 取色器（测试注入，不走网络）。
  final AmbientColorFetcher? fetchColor;

  /// 取色结果缓存（色源 id → 处理后颜色；同图只算一次）。
  static final Map<String, Color> colorCache = {};

  /// 测试用：清缓存。
  @visibleForTesting
  static void debugClearCache() => colorCache.clear();

  @override
  ConsumerState<ArtworkAmbientBackground> createState() => _ArtworkState();
}

class _ArtworkState extends ConsumerState<ArtworkAmbientBackground> {
  /// 当前显示色（未就绪 = 纯底；算完经 AnimatedContainer 过渡进来）。
  Color _tint = kAmbientBase;

  /// 已发起取色的色源 id（防重复触发）。
  String? _requestedId;

  @override
  Widget build(BuildContext context) {
    final art = ref.watch(ambientArtworkProvider);
    final id = art?.id ?? '';
    if (id != _requestedId) {
      _requestedId = id;
      _resolve(id, art?.url);
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOut,
      decoration: BoxDecoration(gradient: ambientGradient(_tint)),
    );
  }

  Future<void> _resolve(String id, String? url) async {
    // 同步路径（build 内触发）：直接赋值不走 setState（下方本轮 build
    // 即用新值渲染）；异步路径完成后再 setState 过渡。
    if (id.isEmpty) {
      _tint = kAmbientBase;
      _writeTone(_tint);
      return;
    }
    final cached = ArtworkAmbientBackground.colorCache[id];
    if (cached != null) {
      _tint = cached;
      _writeTone(_tint);
      return;
    }
    if (url == null || url.isEmpty) {
      _tint = kAmbientBase;
      _writeTone(_tint);
      return;
    }
    Color? color;
    try {
      final config = ref.read(embyConfigProvider);
      final headers = mediaAuthHeaders(url, config?.accessToken ?? '');
      final fetcher = widget.fetchColor ?? PosterPalette.extractAmbientSource;
      color = await fetcher(url, headers: headers);
    } catch (_) {
      color = null;
    }
    // 兜底：取色失败 = 纯底（不报错不留白）。
    final tint = color == null ? kAmbientBase : ambientTint(color);
    ArtworkAmbientBackground.colorCache[id] = tint;
    if (!mounted) return;
    if (_tint != tint) {
      setState(() => _tint = tint);
    }
    _writeTone(tint);
  }

  /// agora 组件（配置页/指南书皮）跟随氛围色——帧末写 provider
  ///（避免 build 期间改 provider）。
  void _writeTone(Color tint) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(heroToneProvider.notifier).state = tint;
    });
  }
}
