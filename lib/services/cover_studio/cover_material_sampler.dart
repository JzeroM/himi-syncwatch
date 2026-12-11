/// 媒体库封面工作室 · 素材采样与加载。
///
/// 从对应媒体库随机抽海报（有图优先，上限 24 张，「换一批」重抽不重复），
/// 并把图加载为 [ui.Image] 供渲染器使用。
library;

import 'dart:math';
import 'dart:ui' as ui;

import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/services/media_auth_headers.dart';
import 'package:himi_syncwatch/services/media_server_service.dart';
import 'package:himi_syncwatch/utils/emby_image_url.dart';
import 'package:http/http.dart' as http;

/// 一条封面素材（一部片的海报/横图）。
class CoverMaterial {
  const CoverMaterial({
    required this.item,
    required this.posterUrl,
    this.backdropUrl,
  });

  final MediaItem item;
  final String posterUrl;
  final String? backdropUrl;
}

/// 从媒体库随机采样素材。
class CoverMaterialSampler {
  const CoverMaterialSampler({this.poolSize = 80, this.limit = 24});

  /// 每次拉取的候选池大小（从中随机抽 [limit] 张）。
  final int poolSize;

  /// 素材上限（参考项目 post1~post24 同口径）。
  final int limit;

  /// 随机抽样：有图优先，[random] 可注入（测试钉种子；「换一批」传新种子）。
  Future<List<CoverMaterial>> sample(
    MediaServerService service,
    String libraryId, {
    Random? random,
  }) async {
    final items = await service.getItems(
      parentId: libraryId,
      limit: poolSize,
      includeItemTypes: 'Movie,Series',
    );
    final withPoster = <MediaItem>[
      for (final it in items)
        if ((it.posterUrl ?? '').isNotEmpty) it,
    ];
    // 753：「从高分资源随机」（拍板）——评分 ≥ 7.0 进高分池；不足 [limit]
    // 时按评分降序补足；全库无评分退回纯随机。池内洗牌后取前 [limit]，
    // 「换一批」= 换种子重洗。
    final rnd = random ?? Random();
    final rated = [...withPoster]
      ..sort((a, b) =>
          (b.communityRating ?? 0).compareTo(a.communityRating ?? 0));
    final pool = <MediaItem>[
      for (final it in rated)
        if ((it.communityRating ?? 0) >= 7.0) it,
    ];
    if (pool.length < limit) {
      for (final it in rated) {
        if (pool.length >= limit) break;
        if (!pool.contains(it)) pool.add(it);
      }
    }
    pool.shuffle(rnd);
    return [
      for (final it in pool.take(limit))
        CoverMaterial(
          item: it,
          posterUrl: it.posterUrl!,
          backdropUrl: it.backdropUrl,
        ),
    ];
  }
}

/// 素材图加载器（754 P4 两级取图）：
///
/// - **预览层**：`w=640` 快图（预览画布小，2× 过采样已足够锐），单张 8s
///   超时、并发 3、逐张渐进回调（下一张画一张，绝不全屏转圈）；
/// - **导出层**：`w=1400/q90` 高清，仅按下导出时取（20s 超时），失败回退
///   该图位的快图（宁可略糊不出空）。
class CoverMaterialLoader {
  CoverMaterialLoader({required this.token, http.Client? client})
      : _client = client ?? http.Client();

  final String token;
  final http.Client _client;

  /// 快图/高清档（预览小画布 2× 过采样；导出对齐最大图位 1:1）。
  static const int previewWidth = 640;
  static const int highWidth = 1400;

  final Map<String, ui.Image> _preview = {};

  /// 预览快图（带缓存）；失败返回 null。
  Future<ui.Image?> loadPreview(String rawUrl) async {
    final cached = _preview[rawUrl];
    if (cached != null) return cached;
    final img = await _fetchImage(rawUrl, previewWidth, quality: 85,
        timeout: const Duration(seconds: 8));
    if (img != null) _preview[rawUrl] = img;
    return img;
  }

  /// 渐进加载预览快图：返回与 [materials] 对齐的槽位数组，每就绪一张回调
  /// 一次（[onProgress] 收到同一数组引用）；并发 3。
  Future<List<ui.Image?>> loadAllPreview(
    List<CoverMaterial> materials, {
    void Function(List<ui.Image?> slots)? onProgress,
  }) async {
    final slots = List<ui.Image?>.filled(materials.length, null);
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= materials.length) return;
        slots[i] = await loadPreview(materials[i].posterUrl);
        onProgress?.call(slots);
      }
    }

    await Future.wait([for (var k = 0; k < 3; k++) worker()]);
    return slots;
  }

  /// 导出用高清图集：与 [materials] 对齐；某张失败/未有快图 → null（调用方
  /// 用预览快图兜底或跳过）。用完调用 [disposeHigh] 释放。
  Future<List<ui.Image?>> loadHighSet(
    List<CoverMaterial> materials, {
    void Function(int done, int total)? onProgress,
  }) async {
    final out = List<ui.Image?>.filled(materials.length, null);
    var next = 0;
    var done = 0;
    Future<void> worker() async {
      while (true) {
        final i = next++;
        if (i >= materials.length) return;
        out[i] = await _fetchImage(materials[i].posterUrl, highWidth,
            quality: 90, timeout: const Duration(seconds: 20));
        done++;
        onProgress?.call(done, materials.length);
      }
    }

    await Future.wait([for (var k = 0; k < 3; k++) worker()]);
    return out;
  }

  /// 释放导出临时解码的高清图（预览缓存不动）。
  static void disposeHigh(List<ui.Image?> highs) {
    for (final img in highs) {
      img?.dispose();
    }
  }

  Future<ui.Image?> _fetchImage(
    String rawUrl,
    int width, {
    required int quality,
    required Duration timeout,
  }) async {
    final url = embyImageUrlFor(rawUrl, width, quality: quality) ?? rawUrl;
    try {
      final resp = await _client
          .get(Uri.parse(url), headers: mediaAuthHeaders(url, token))
          .timeout(timeout);
      if (resp.statusCode != 200) return null;
      final codec = await ui.instantiateImageCodec(resp.bodyBytes);
      final frame = await codec.getNextFrame();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    for (final img in _preview.values) {
      img.dispose();
    }
    _preview.clear();
    _client.close();
  }
}

/// 素材加载器工厂（按服务器配置构建，供 UI 层用）。
CoverMaterialLoader createCoverMaterialLoader(EmbyServerConfig server) =>
    CoverMaterialLoader(token: server.accessToken ?? '');
