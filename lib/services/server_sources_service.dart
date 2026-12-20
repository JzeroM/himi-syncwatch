/// 详情页「资源渠道」跨服务器副本查找（多信号匹配）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/services/media_server_service.dart';

/// 「资源渠道」一条：目标片在某台服务器上的落点。
class ServerSourceEntry {
  const ServerSourceEntry({required this.server, required this.item});

  final EmbyServerConfig server;
  final MediaItem item;
}

/// 详情页「资源渠道」跨服务器副本查找。
///
/// 不依赖 TMDB 配置——对每台**已认证**服务器（Emby/飞牛，经
/// [mediaServerFactoryProvider] 分发）：
/// - 当前片所在服务器直接作为一条（当前服务器）；
/// - 其他服务器 `searchItems(目标片名)` 拉候选 → **多信号匹配**：
///   外部 ID（IMDb→豆瓣→TMDB，来自各自刮削）优先；否则归一化
///   「标题+年份+类型」兜底；同命名空间强 ID 互斥不合并（防误并）。
/// - Emby 且目标有 TMDB id 时，额外 `getItemsByProviderIds` 精确反查
///   （更稳），失败/未命中再退回搜索结果。
/// - 同分候选优先有海报；结果按 `serverId|匹配键` 缓存。
class ServerSourcesService {
  ServerSourcesService({required this.serviceFactory});

  /// 服务器类型适配工厂（Emby → EmbyService；飞牛 → FnTvMediaServerService）。
  final MediaServerService Function(EmbyServerConfig server) serviceFactory;

  /// `serverId|匹配键` → 命中条目（null = 该服务器无副本；负面也缓存，
  /// 避免面板反复重建时重复搜索）。
  final Map<String, ServerSourceEntry?> _cache = {};

  /// 目标片的匹配键（强 ID 优先，其次 标题|年份|类型）。
  static String matchKey(MediaItem item) {
    final sig = _strongSig(item);
    if (sig.isNotEmpty) return sig;
    return 'name:${item.type}|${_normTitle(item.name)}|${item.year ?? ''}';
  }

  /// 查找 [item] 在各服务器的副本；当前服务器（[currentServerId]，缺省
  /// [activeServerId]）排首条，其余激活服务器优先。
  ///
  /// 【820 流式出现】`onFound` 每查到一条立即回调（含**当前服务器那条**
  /// ——它无需网络，同步就推）。此前实现用 `Future.wait`，必须等**最慢的
  /// 那台服务器**返回才整块显示，慢服会拖住整个「资源渠道」区块，表现为
  /// 「进详情页要等一会儿才出现」。
  ///
  /// 返回的完整列表语义不变（排序一致、过滤 null），调用方可按需二选一。
  Future<List<ServerSourceEntry>> findSources(
    MediaItem item,
    List<EmbyServerConfig> servers, {
    String? activeServerId,
    String? currentServerId,
    void Function(ServerSourceEntry entry)? onFound,
  }) async {
    final authenticated =
        servers.where((s) => s.isAuthenticated).toList(growable: false);
    if (authenticated.isEmpty) return const [];
    final currentId = currentServerId ?? activeServerId;
    final ordered = <EmbyServerConfig>[
      ...authenticated.where((s) => s.id == currentId),
      ...authenticated.where((s) => s.id != currentId && s.id == activeServerId),
      ...authenticated.where((s) => s.id != currentId && s.id != activeServerId),
    ];
    final key = matchKey(item);
    final futures = ordered.map((server) async {
      if (server.id == currentId) {
        // 当前服务器无需网络：同步推第一条，详情页首帧即见到渠道。
        final entry = ServerSourceEntry(server: server, item: item);
        onFound?.call(entry);
        return entry;
      }
      final ck = '${server.id}|$key';
      final ServerSourceEntry? hit;
      if (_cache.containsKey(ck)) {
        hit = _cache[ck];
      } else {
        hit = await _lookup(server, item);
        _cache[ck] = hit;
      }
      // 每台查完立即推送（谁快谁先出），不等其它慢服务器。
      if (hit != null) onFound?.call(hit);
      return hit;
    });
    final results = await Future.wait(futures);
    return [for (final r in results) if (r != null) r];
  }

  /// 单服务器副本查找：Emby 优先 ProviderIds 精确反查，退回搜索 + 多信号
  /// 匹配；命中多个取有海报者。
  Future<ServerSourceEntry?> _lookup(
      EmbyServerConfig server, MediaItem item) async {
    final svc = serviceFactory(server);
    final candidates = <MediaItem>[];
    // Emby + 目标有 TMDB id → `AnyProviderIdEquals` 精确反查（更稳）。
    if (svc is EmbyService) {
      final tmdbId = item.tmdbId;
      if (tmdbId != null && tmdbId.isNotEmpty) {
        try {
          candidates.addAll(await svc.getItemsByProviderIds(
            tmdbIds: [tmdbId],
            includeItemTypes: item.isMovie ? 'Movie' : 'Series',
          ));
        } catch (_) {
          // 反查失败退回搜索结果。
        }
      }
    }
    if (candidates.isEmpty) {
      try {
        candidates.addAll(await svc.searchItems(item.name));
      } catch (_) {
        return null;
      }
    }
    final matched = candidates.where((c) => matches(item, c)).toList();
    if (matched.isEmpty) return null;
    // 同分优先有海报（再按候选原序稳定）。
    final withPoster =
        matched.where((c) => (c.posterUrl ?? '').isNotEmpty).toList();
    final best = withPoster.isNotEmpty ? withPoster.first : matched.first;
    return ServerSourceEntry(server: server, item: best);
  }

  /// 多信号匹配（与收藏聚合去重同语义）：
  /// - 强 ID 命中（IMDb/豆瓣/TMDB 任一相等）→ 同片；
  /// - 同命名空间强 ID 不同值 → 互斥，不合并；
  /// - 无冲突时归一化「标题+年份」兜底（年份双方都有且差 >1 年 → 不并）。
  static bool matches(MediaItem target, MediaItem cand) {
    if (cand.isMovie != target.isMovie || cand.isSeries != target.isSeries) {
      return false;
    }
    final ts = _sigSet(target);
    final cs = _sigSet(cand);
    for (final s in ts) {
      if (cs.contains(s)) return true;
    }
    for (final a in ts) {
      for (final b in cs) {
        if (_sigsConflict(a, b)) return false;
      }
    }
    if (_normTitle(cand.name) != _normTitle(target.name)) return false;
    final ty = int.tryParse(target.year ?? '');
    final cy = int.tryParse(cand.year ?? '');
    if (ty != null && cy != null && ty > 0 && cy > 0 && (ty - cy).abs() > 1) {
      return false;
    }
    return true;
  }
}

/// 详情页「资源渠道」服务（跨服务器多信号匹配；不依赖 TMDB 配置）。
final serverSourcesServiceProvider = Provider<ServerSourcesService>((ref) {
  return ServerSourcesService(
    serviceFactory: ref.watch(mediaServerFactoryProvider),
  );
});

// ── 多信号匹配工具（与收藏聚合去重同语义）─────────────────────────

/// 归一化标题：小写 + 去空白（含全角空格）+ 去常见中英标点。
String _normTitle(String s) {
  var t = s.toLowerCase();
  t = t.replaceAll(RegExp(r'[\s\u3000]+'), '');
  t = t.replaceAll(RegExp(r'[!-/:-@\[-`{-~]'), '');
  t = t.replaceAll(RegExp(r'[，。、；：！？（）【】《》·—…“”‘’]'), '');
  return t;
}

/// 单条最优先的强 ID 签名（imdb > tmdb > douban），无则空串。
String _strongSig(MediaItem item) {
  final imdb = item.providerId('imdb');
  if (imdb != null && imdb.isNotEmpty && imdb != 'tt') return 'imdb:$imdb';
  final tmdb = item.tmdbId;
  if (tmdb != null && tmdb.isNotEmpty) return 'tmdb:$tmdb';
  final douban = item.doubanId;
  if (douban != null && douban.isNotEmpty) return 'douban:$douban';
  return '';
}

/// 全部强 ID 签名（命名空间去重保留首值）。
Set<String> _sigSet(MediaItem item) {
  final out = <String>{};
  final imdb = item.providerId('imdb');
  if (imdb != null && imdb.isNotEmpty && imdb != 'tt') out.add('imdb:$imdb');
  final tmdb = item.tmdbId;
  if (tmdb != null && tmdb.isNotEmpty) out.add('tmdb:$tmdb');
  final douban = item.doubanId;
  if (douban != null && douban.isNotEmpty) out.add('douban:$douban');
  return out;
}

/// 两签名是否"互斥"（同命名空间但取值不同）——互斥则不允许仅凭名称合并。
bool _sigsConflict(String a, String b) {
  final na = a.split(':').first;
  final nb = b.split(':').first;
  return na == nb && a != b;
}
