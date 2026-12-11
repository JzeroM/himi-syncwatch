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
    withPoster.shuffle(random ?? Random());
    return [
      for (final it in withPoster.take(limit))
        CoverMaterial(
          item: it,
          posterUrl: it.posterUrl!,
          backdropUrl: it.backdropUrl,
        ),
    ];
  }
}

/// 素材图加载器：网络图 → [ui.Image]（带鉴权头 + 按 URL 缓存）。
class CoverMaterialLoader {
  CoverMaterialLoader({required this.token, http.Client? client})
      : _client = client ?? http.Client();

  final String token;
  final http.Client _client;
  final Map<String, ui.Image> _cache = {};

  /// 取图目标宽（封面图位最大 ~700px，800 档足够清晰）。
  static const int _fetchWidth = 800;

  /// 加载素材图；失败返回 null（该图位留背景色，不阻塞整图）。
  Future<ui.Image?> load(String rawUrl) async {
    final cached = _cache[rawUrl];
    if (cached != null) return cached;
    final url = embyImageUrlFor(rawUrl, _fetchWidth) ?? rawUrl;
    try {
      final resp = await _client
          .get(Uri.parse(url), headers: mediaAuthHeaders(url, token))
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) return null;
      final codec = await ui.instantiateImageCodec(resp.bodyBytes);
      final frame = await codec.getNextFrame();
      _cache[rawUrl] = frame.image;
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  /// 批量加载（单张失败不影响其它）。
  Future<List<ui.Image>> loadAll(List<CoverMaterial> materials) async {
    final out = <ui.Image>[];
    for (final m in materials) {
      final img = await load(m.posterUrl);
      if (img != null) out.add(img);
    }
    return out;
  }

  void dispose() {
    for (final img in _cache.values) {
      img.dispose();
    }
    _cache.clear();
    _client.close();
  }
}

/// 素材加载器工厂（按服务器配置构建，供 UI 层用）。
CoverMaterialLoader createCoverMaterialLoader(EmbyServerConfig server) =>
    CoverMaterialLoader(token: server.accessToken ?? '');
