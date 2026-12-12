/// 媒体库封面工作室 · 素材采样与加载。
///
/// 从对应媒体库随机抽海报（有图优先，上限 24 张），
/// 并把图加载为 [ui.Image] 供渲染器使用。
///
/// 759-2 取图范围扩大（拍板）：**去掉高分限制**——全库有图条目均匀随机；
/// 条目清单**分页拉全库**（首页单请求即出第一批，后台静默翻页扩池，上限
/// [maxPool]）；**轮换队列**：一批从「未取过」队列出，走完整圈才重洗——
/// 「换一批」= 队列下一批，批间不重复（治「换来换去就那几个」）。
library;

import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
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

/// 全库素材轮换采样器（759-2）。
class CoverMaterialSampler {
  CoverMaterialSampler({
    this.pageSize = 200,
    this.maxPool = 2000,
    this.limit = 24,
  });

  /// 每页条目数（一次 Items 请求）。
  final int pageSize;

  /// 全库清单上限（有图条目；防超大库无界增长）。
  final int maxPool;

  /// 素材上限（参考项目 post1~post24 同口径）。
  final int limit;

  final List<MediaItem> _catalog = [];
  final Set<String> _catalogIds = {};
  List<MediaItem> _unseen = [];
  String? _libraryId;
  bool _loaded = false;
  Future<void>? _expanding;

  /// 重置轮换队列（换库自动触发；测试可显式调）。
  void reset() {
    _catalog.clear();
    _catalogIds.clear();
    _unseen = [];
    _libraryId = null;
    _loaded = false;
    _expanding = null;
  }

  /// 后台扩池完成（测试可 await；无扩池时立即完成）。
  Future<void> get expansionDone async => _expanding;

  /// 出一批素材：**均匀随机**（无评分门槛）+ 批间不重复（队列走完整圈
  /// 才重洗）+ **同系列分散**（761 拍板 A：每批最多 1 张同系列——同封面
  /// 上不出现「变形金刚 1/2/3」并排；批不满时放宽补满不枯竭）。首批只拉
  /// 一页清单即返回（不等全库）；[random] 可注入（测试钉种子）。
  Future<List<CoverMaterial>> sample(
    MediaServerService service,
    String libraryId, {
    Random? random,
  }) async {
    final rnd = random ?? Random();
    if (_libraryId != libraryId) {
      // ignore: avoid_print
      print('RESET lib=$libraryId old=$_libraryId');
      reset();
      _libraryId = libraryId;
    }
    if (!_loaded) {
      // ignore: avoid_print
      print('FETCH#1 lib=$libraryId\n${StackTrace.current.toString().split('\n').take(6).join('\n')}');
      // 首批：单页请求即出图；页满 → 后台静默翻页扩池。
      _loaded = true;
      final got = await _addPage(service, libraryId, 0, rnd);
      if (got >= pageSize && _catalog.length < maxPool) {
        _expanding = _expand(service, libraryId);
      }
    } else if (_unseen.length < limit && _expanding != null) {
      // 队列快空：等后台扩池收尾再出批（避免和扩池抢同一页）。
      await _expanding;
    }
    final batch = <MediaItem>[];
    final skipped = <MediaItem>[];
    final keys = <String>{};
    // 第一轮：同系列去聚簇——同批每系列最多 1 张，撞系列的顺延（skipped
    // 回队尾，下批先出）。每项只判一次（key 只增不减，同批内重试必败）。
    while (batch.length < limit && _unseen.isNotEmpty) {
      final it = _unseen.removeAt(_unseen.length - 1);
      if (keys.add(seriesKeyOf(it.name))) {
        batch.add(it);
      } else {
        skipped.add(it);
      }
    }
    // 放宽补满（同系列扎堆/池小不枯竭）：忽略系列约束，把同圈撞系列顺延
    // 的（skipped）+ 剩余 unseen 打散续出（保持批间不重复），仍不满才全池
    // 回绕。
    _unseen = [...skipped, ..._unseen]..shuffle(rnd);
    while (batch.length < limit && _unseen.isNotEmpty) {
      batch.add(_unseen.removeAt(_unseen.length - 1));
    }
    while (batch.length < limit && _catalog.isNotEmpty) {
      batch.add(_catalog[rnd.nextInt(_catalog.length)]);
    }
    return [
      for (final it in batch)
        CoverMaterial(
          item: it,
          posterUrl: it.posterUrl!,
          backdropUrl: it.backdropUrl,
        ),
    ];
  }

  /// 同系列启发 key（761）：剥尾部括注/序号/副标题——「教父2」「Rocky II」
  /// 「复仇者联盟4：终局之战」聚到同一 key，出批时同 key 只出 1 张。
  ///
  /// 边界保护：纯数字名（「1917」）不剥；前缀不足 2 字不剥（「p29」）；
  /// **罗马数字须带分隔符**（防「Bill→Bi」误伤）；阿拉伯/中文数字可直连
  /// （「战狼2」）。启发式——误合并只会多分散，不会少分散。
  @visibleForTesting
  static String seriesKeyOf(String name) {
    var s = name.trim();
    if (s.isEmpty) return s;
    if (RegExp(r'^\d+$').hasMatch(s)) return s;
    // 尾部括注（「银翼杀手 (2019)」「XX【加长版】」）。
    s = s
        .replaceAll(RegExp(r'\s*[(\[【（][^)\]】）]*[)\]】）]\s*$'), '')
        .trim();
    // 序号尾：直连阿拉伯/中文数字（「战狼2」），罗马数字须带分隔
    // （「Rocky II」）；可选「部/季/篇/集/章」。
    final numTail = RegExp(
        r'(?:[\s:：·.\-–—]+(?:[0-9]{1,4}|[IVXLivxl]{2,8}|[零一二三四五六七八九十百千]{1,6})'
        r'|(?:[0-9]{1,4}|[零一二三四五六七八九十百千]{1,6}))'
        r'\s*(?:部|季|篇|集|章)?$');
    // 副标题尾（「碟中谍6：全面瓦解」的「：全面瓦解」）。
    final subTail = RegExp(r'[\s:：·\-–—]+[^:：·\-–—]*$');
    for (var i = 0; i < 4; i++) {
      final before = s;
      final m = numTail.firstMatch(s);
      if (m != null &&
          m.start > 0 &&
          s.substring(0, m.start).trim().length >= 2) {
        s = s
            .substring(0, m.start)
            .replaceAll(RegExp(r'[\s:：·.\-–—]+$'), '')
            .trim();
      }
      final sub = subTail.firstMatch(s);
      if (sub != null && sub.start >= 2) {
        s = s.substring(0, sub.start).trim();
      }
      if (s == before || s.length < 2) break;
    }
    return s.length < 2 ? name.trim() : s;
  }

  Future<void> _expand(MediaServerService service, String libraryId) async {
    for (var start = pageSize; _catalog.length < maxPool; start += pageSize) {
      final got = await _addPage(service, libraryId, start, Random());
      if (got < pageSize) break;
    }
  }

  /// 拉一页条目清单（元数据，不含图片本体）；有图的进清单与队列。
  /// 返回本页原始条目数（< pageSize = 翻到底）。
  ///
  /// 761：入队后**立即洗牌**——服务端列表按片名/年份排序，顺序入队会让
  /// 「变形金刚 1/2/3」相邻出队扎堆同批（用户实测反馈）。
  Future<int> _addPage(
    MediaServerService service,
    String libraryId,
    int startIndex,
    Random rnd,
  ) async {
    final items = await service.getItems(
      parentId: libraryId,
      limit: pageSize,
      startIndex: startIndex,
      includeItemTypes: 'Movie,Series',
    );
    var added = 0;
    for (final it in items) {
      if ((it.posterUrl ?? '').isEmpty) continue;
      if (_catalogIds.add(it.id)) {
        _catalog.add(it);
        _unseen.add(it);
        added++;
      }
      if (_catalog.length >= maxPool) break;
    }
    if (added > 0) _unseen.shuffle(rnd);
    return items.length;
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
