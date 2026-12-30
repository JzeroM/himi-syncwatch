/// 700（背景方案换代 + 修正）：**沉浸式氛围背景**（Artwork-Adaptive
/// Background）。
///
/// 全站唯一背景层（`app.dart` 根 Stack **第一个子项**，所有页面透明透出，
/// 不改任何现有布局/组件）：
///
/// 1. **取色**：当前色源（首页轮播项 / 详情页背景图）缩到 128px 跑
///    palette_generator——`dominant → muted` → 兜底 [kAmbientBase]；
/// 2. **画布**（规格 1）：[ambientTint]——HSL 明度钳 0.13~0.17、饱和钳
///    0.15~0.25，整页（含底部 Tab 区）统一铺这个色；
/// 3. **顶部加强区**（规格 2）：[ambientGradient]——0~35% 明度提到
///    ~0.22 向下渐变**回画布色**（回到色调，不是回到黑色）；
///    [AnimatedContainer] 400ms easeInOut 交叉过渡不硬切；
/// 4. **性能**：结果按色源 id 缓存（[colorCache]，同图只算一次）；图片
///    加载完成后异步取色、算完再过渡进来，不阻塞首屏；
/// 5. **兜底**：图加载失败/取色失败 = 带色默认底 [kAmbientBase]
///    （深灰蓝，不报错不留白不用纯黑）。
///
/// 卡片浮起（规格 3）不在本层——由 GlassContainer 统一叠
/// [kCardLiftVeil] 白纱（比底色亮 +4~6% 明度）。
///
/// 795：跟随主题亮度切换暗色/亮色氛围（亮色系用浅色档，见
/// `ambient_palette.dart`）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/palette_provider.dart';
import 'package:himi_syncwatch/services/ambient_palette.dart';
import 'package:himi_syncwatch/services/media_auth_headers.dart';
import 'package:himi_syncwatch/services/poster_palette.dart';

export 'package:himi_syncwatch/services/ambient_palette.dart';

/// 取色器签名（测试注入；生产走 [PosterPalette.extractAmbientSource]）。
typedef AmbientColorFetcher = Future<Color?> Function(String url,
    {Map<String, String>? headers});

/// 全局背景层定位 key（测试/回退用）。
final GlobalKey posterBackdropKey = GlobalKey(debugLabel: 'posterBackdrop');

class ArtworkAmbientBackground extends ConsumerStatefulWidget {
  const ArtworkAmbientBackground({super.key, this.fetchColor});

  /// 取色器（测试注入，不走网络）。
  final AmbientColorFetcher? fetchColor;

  /// 取色结果缓存（色源 id → 原始取色；按主题亮度再算画布色）。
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

  /// 当前画布对应的主题亮度（切换亮/暗系时重算画布色）。
  Brightness? _brightness;

  /// 原始取色（null = 无色源/取色失败 → 默认底）。
  Color? _source;

  /// 已发起取色的色源 id（防重复触发）。
  String? _requestedId;

  Color _computeTint(Brightness brightness) {
    final src = _source;
    if (src == null) {
      return brightness == Brightness.dark
          ? kAmbientBase
          : kAmbientBaseLight;
    }
    return ambientTint(src, brightness: brightness);
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    if (brightness != _brightness) {
      _brightness = brightness;
      _tint = _computeTint(brightness);
    }
    final art = ref.watch(ambientArtworkProvider);
    final id = art?.id ?? '';
    if (id != _requestedId) {
      _requestedId = id;
      _resolve(id, art?.url);
    }
    return AnimatedContainer(
      // 836（方案 D）：与首页轮播叠化同一节奏（800ms），避免前景已换、
      // 背景氛围慢半拍。
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeInOutCubic,
      decoration: BoxDecoration(
        gradient: ambientGradient(_tint, brightness: brightness),
      ),
    );
  }

  Future<void> _resolve(String id, String? url) async {
    // 同步路径（build 内触发）：直接赋值不走 setState（下方本轮 build
    // 即用新值渲染）；异步路径完成后再 setState 过渡。
    if (id.isEmpty) {
      _source = null;
      _tint = _computeTint(_brightness ?? Brightness.dark);
      _writeTone(_tint);
      return;
    }
    final cached = ArtworkAmbientBackground.colorCache[id];
    if (cached != null) {
      _source = cached;
      _tint = _computeTint(_brightness ?? Brightness.dark);
      _writeTone(_tint);
      return;
    }
    if (url == null || url.isEmpty) {
      _source = null;
      _tint = _computeTint(_brightness ?? Brightness.dark);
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
    if (color != null) {
      ArtworkAmbientBackground.colorCache[id] = color;
    }
    if (!mounted) return;
    final brightness = Theme.of(context).brightness;
    _source = color;
    final next = _computeTint(brightness);
    if (_tint != next) {
      setState(() => _tint = next);
    }
    _writeTone(next);
  }

  /// agora 组件（配置页/指南书皮）跟随氛围色——帧末写 provider
  ///（避免 build 期间改 provider）。
  void _writeTone(Color tint) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(heroToneProvider.notifier).state = tint;
    });
  }
}
