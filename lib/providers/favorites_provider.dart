import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';

/// 收藏条目 + 来源服务器（跨服务器聚合时用于正确进入详情/操作）。
class FavoriteEntry {
  const FavoriteEntry({required this.item, this.server});

  final MediaItem item;
  final EmbyServerConfig? server;

  String get id => item.id;
  String get name => item.name;
  String get type => item.type;
  String? get serverId => server?.id;
}

/// 收藏条目按类型分组（电影 / 电视剧 / 集），供收藏页三分区展示。
class FavoriteGroups {
  const FavoriteGroups({
    this.movies = const [],
    this.series = const [],
    this.episodes = const [],
    this.failedServerCount = 0,
  });

  final List<FavoriteEntry> movies;
  final List<FavoriteEntry> series;
  final List<FavoriteEntry> episodes;
  final int failedServerCount;

  bool get isEmpty => movies.isEmpty && series.isEmpty && episodes.isEmpty;

  /// 按 `Type` 分组（忽略其它类型）。[server] 用于详情页来源服务器。
  static FavoriteGroups fromItems(
    List<MediaItem> items, {
    EmbyServerConfig? server,
  }) {
    return fromEntries([
      for (final item in items) FavoriteEntry(item: item, server: server),
    ]);
  }

  static FavoriteGroups fromEntries(List<FavoriteEntry> entries) {
    final movies = <FavoriteEntry>[];
    final series = <FavoriteEntry>[];
    final episodes = <FavoriteEntry>[];
    for (final entry in entries) {
      switch (entry.item.type) {
        case 'Movie':
          movies.add(entry);
          break;
        case 'Series':
          series.add(entry);
          break;
        case 'Episode':
          episodes.add(entry);
          break;
      }
    }
    return FavoriteGroups(
      movies: movies,
      series: series,
      episodes: episodes,
    );
  }

  static FavoriteGroups failed(int count) =>
      FavoriteGroups(failedServerCount: count);
}

/// 收藏修订号：详情页每次收藏/取消成功后 +1 → 收藏页重新拉取。
final favoritesRevisionProvider = StateProvider<int>((ref) => 0);

/// 收藏聚合结果（**原始全量、未去重**）。`entries` 保持「激活服务器优先 +
/// 服务器列表序 + 各服务器返回序」，供**收藏搜索**展示全部（跨服务器重复
/// 也各显示一条）；`failedServerCount` 供收藏页提示。
class FavoriteAggregate {
  const FavoriteAggregate({required this.entries, this.failedServerCount = 0});
  final List<FavoriteEntry> entries;
  final int failedServerCount;
}

/// **收藏原始聚合（不去重）**：并发读取所有已认证服务器的收藏（含飞牛）。
/// 服务器类型经 [mediaServerFactoryProvider] 分发；单台失败不阻塞其它。
final rawFavoriteAggregateProvider =
    FutureProvider.autoDispose<FavoriteAggregate>((ref) async {
  ref.watch(favoritesRevisionProvider);
  final servers = ref
      .watch(embyServerListProvider)
      .where((s) => s.isAuthenticated)
      .toList(growable: false);
  if (servers.isEmpty) return const FavoriteAggregate(entries: []);
  final activeId = ref.watch(embyConfigProvider)?.id;
  final ordered = <EmbyServerConfig>[
    if (activeId != null) ...servers.where((s) => s.id == activeId),
    ...servers.where((s) => s.id != activeId),
  ];
  final factory = ref.watch(mediaServerFactoryProvider);

  final failed = <String>{};
  final batches = await Future.wait(ordered.map((server) async {
    try {
      final items = await factory(server).getFavoriteItems();
      return [
        for (final item in items) FavoriteEntry(item: item, server: server),
      ];
    } catch (_) {
      failed.add(server.id);
      return <FavoriteEntry>[];
    }
  }));
  return FavoriteAggregate(
    entries: [for (final batch in batches) ...batch],
    failedServerCount: failed.length,
  );
});

/// **收藏页展示数据源 = 恒聚合 + 去重（含 Emby + 飞牛）**。
/// 读 [rawFavoriteAggregateProvider] 后跑多信号并查集去重。
final aggregateFavoriteItemsProvider =
    FutureProvider.autoDispose<FavoriteGroups>((ref) async {
  final raw = await ref.watch(rawFavoriteAggregateProvider.future);
  final activeId = ref.watch(embyConfigProvider)?.id;
  final deduped =
      _dedupeFavoriteEntries(raw.entries, activeServerId: activeId);
  final grouped = FavoriteGroups.fromEntries(deduped);
  return FavoriteGroups(
    movies: grouped.movies,
    series: grouped.series,
    episodes: grouped.episodes,
    failedServerCount: raw.failedServerCount,
  );
});

/// 收藏页列表数据源：委托去重聚合（保持既有调用方/测试注入）。
final favoriteItemsProvider =
    FutureProvider.autoDispose<FavoriteGroups>((ref) async {
  return ref.watch(aggregateFavoriteItemsProvider.future);
});

// ═══════════════════════════════════════════════════════════════════
// 多信号并查集去重（不依赖配置 TMDB；信号来自各服务器刮削元数据）
// ═══════════════════════════════════════════════════════════════════

/// 归一化标题/剧名：小写 + 去空白（含全角空格）+ 去常见中英标点。
String _normTitle(String s) {
  var t = s.toLowerCase();
  t = t.replaceAll(RegExp(r'[\s\u3000]+'), '');
  t = t.replaceAll(RegExp(r'[!-/:-@\[-`{-~]'), '');
  t = t.replaceAll(RegExp(r'[，。、；：！？（）【】《》·—…“”‘’]'), '');
  return t;
}

/// 是否拥有"可用海报"（排除 404 的 `local_` 刮削占位）。
bool _hasUsablePoster(MediaItem it) {
  final p = it.posterUrl;
  return p != null && p.isNotEmpty && !p.contains('local_');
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

/// 硬信号键：命中即同一条（不考虑名称误并）。
/// - 单集：剧名 + 季 + 集（避开剧级外部 ID 把整剧并成一条）。
/// - 电影/剧集：IMDb / TMDB / 豆瓣 外部 ID。
List<String> _hardKeys(MediaItem item) {
  if (item.isEpisode) {
    final series = _normTitle(item.seriesName ?? item.name);
    return [
      'ep:$series|${item.parentIndexNumber ?? 0}|${item.indexNumber ?? 0}',
    ];
  }
  final keys = <String>[];
  final imdb = item.providerId('imdb');
  if (imdb != null && imdb.isNotEmpty && imdb != 'tt') keys.add('imdb:$imdb');
  final tmdb = item.tmdbId;
  if (tmdb != null && tmdb.isNotEmpty) keys.add('tmdb:$tmdb');
  final douban = item.doubanId;
  if (douban != null && douban.isNotEmpty) keys.add('douban:$douban');
  return keys;
}

/// 名称信号键（仅电影/剧集；单集已由硬键处理）。
List<String> _nameKeys(MediaItem item) {
  if (item.isEpisode) return const [];
  return ['name:${item.type}|${_normTitle(item.name)}|${item.year ?? ''}'];
}

/// 两签名是否"互斥"（同命名空间但取值不同）——互斥则不允许仅凭名称合并。
bool _sigsConflict(String a, String b) {
  final na = a.split(':').first;
  final nb = b.split(':').first;
  return na == nb && a != b;
}

/// 多信号并查集去重 + 代表项挑选（优先有可用海报 → 其次当前激活服务器）。
List<FavoriteEntry> _dedupeFavoriteEntries(
  List<FavoriteEntry> entries, {
  String? activeServerId,
}) {
  final n = entries.length;
  if (n <= 1) return entries;
  final parent = List<int>.generate(n, (i) => i);
  int find(int x) {
    var r = x;
    while (parent[r] != r) {
      r = parent[r];
    }
    while (parent[x] != r) {
      final nx = parent[x];
      parent[x] = r;
      x = nx;
    }
    return r;
  }

  void union(int a, int b) {
    final ra = find(a);
    final rb = find(b);
    if (ra != rb) parent[rb] = ra;
  }

  // 1) 硬信号键：直接合并。
  final keyOwner = <String, int>{};
  for (var i = 0; i < n; i++) {
    for (final k in _hardKeys(entries[i].item)) {
      final owner = keyOwner[k];
      if (owner == null) {
        keyOwner[k] = i;
      } else {
        union(owner, i);
      }
    }
  }

  // 2) 名称信号：分组内按强签名做冲突保护合并。
  final nameGroups = <String, List<int>>{};
  for (var i = 0; i < n; i++) {
    for (final k in _nameKeys(entries[i].item)) {
      nameGroups.putIfAbsent(k, () => []).add(i);
    }
  }
  nameGroups.forEach((_, idxs) {
    if (idxs.length < 2) return;
    final bySig = <String, List<int>>{};
    final noSig = <int>[];
    for (final i in idxs) {
      final sig = _strongSig(entries[i].item);
      if (sig.isEmpty) {
        noSig.add(i);
      } else {
        bySig.putIfAbsent(sig, () => []).add(i);
      }
    }
    // 签名之间是否两两不冲突（不同命名空间可合并，如 imdb↔tmdb）。
    final sigs = bySig.keys.toList();
    var conflict = false;
    for (var a = 0; a < sigs.length && !conflict; a++) {
      for (var b = a + 1; b < sigs.length; b++) {
        if (_sigsConflict(sigs[a], sigs[b])) {
          conflict = true;
          break;
        }
      }
    }
    if (!conflict) {
      // 全部合并（含无强 ID 的条目）
      final all = [...idxs];
      for (var j = 1; j < all.length; j++) {
        union(all[0], all[j]);
      }
    } else {
      // 有冲突：仅各强签名内部合并 + 无强 ID 条目自成一群，避免桥接误并。
      for (final sub in bySig.values) {
        for (var j = 1; j < sub.length; j++) {
          union(sub[0], sub[j]);
        }
      }
      for (var j = 1; j < noSig.length; j++) {
        union(noSig[0], noSig[j]);
      }
    }
  });

  // 3) 分组 + 代表项。
  final groups = <int, List<FavoriteEntry>>{};
  for (var i = 0; i < n; i++) {
    groups.putIfAbsent(find(i), () => []).add(entries[i]);
  }
  return [
    for (final g in groups.values)
      _pickRepresentative(g, activeServerId: activeServerId),
  ];
}

/// 同组代表项：优先有可用海报的条目 → 其次当前激活服务器 → 再次首个。
FavoriteEntry _pickRepresentative(
  List<FavoriteEntry> group, {
  String? activeServerId,
}) {
  if (group.length == 1) return group.first;
  final sorted = [...group];
  int rank(FavoriteEntry e) {
    var r = 0;
    if (!_hasUsablePoster(e.item)) r += 2;
    final isActive =
        e.serverId != null && activeServerId != null && e.serverId == activeServerId;
    if (!isActive) r += 1;
    return r;
  }

  sorted.sort((a, b) => rank(a).compareTo(rank(b)));
  return sorted.first;
}
