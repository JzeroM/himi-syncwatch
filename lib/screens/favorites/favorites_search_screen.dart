import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/favorites_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';
import 'package:himi_syncwatch/widgets/skeleton.dart';

/// 721：收藏内搜索结果页（收藏页票券搜索条 → 本页）。
///
/// 布局与全局搜索出结果页同款：顶部搜索输入条（预填关键词、改词即搜）
/// + 左栏服务器筛选（聚合模式：全部 + 各服务器）+ 右栏海报网格；
/// 数据**只来自收藏**（[favoriteItemsProvider] /
/// [aggregateFavoriteItemsProvider]）按关键词本地过滤（标题/剧名，忽略
/// 大小写）。空词 = 显示全部收藏；无命中显示「没有匹配的收藏」。
class FavoritesSearchScreen extends ConsumerStatefulWidget {
  const FavoritesSearchScreen({
    super.key,
    this.initialQuery = '',
    this.aggregate = false,
  });

  /// 预填关键词（收藏页搜索条带入）。
  final String initialQuery;

  /// 聚合模式（多服务器收藏），带服务器筛选栏。
  final bool aggregate;

  @override
  ConsumerState<FavoritesSearchScreen> createState() =>
      _FavoritesSearchScreenState();
}

class _FavoritesSearchScreenState
    extends ConsumerState<FavoritesSearchScreen> {
  late final TextEditingController _controller;

  /// 当前关键词（驱动过滤；空 = 全部收藏）。
  late String _query;

  /// 服务器筛选（聚合模式；null = 全部）。
  String? _selectedServerId;

  @override
  void initState() {
    super.initState();
    _query = widget.initialQuery;
    _controller = TextEditingController(text: widget.initialQuery);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _matches(MediaItem item, String q) {
    final name = item.name.toLowerCase();
    final series = item.seriesName?.toLowerCase() ?? '';
    return name.contains(q) || series.contains(q);
  }

  void _openEntry(BuildContext context, FavoriteEntry entry) {
    final item = entry.item;
    final params = <String, String>{
      if (entry.serverId != null) 'server': entry.serverId!,
      if (widget.aggregate) 'aggregate': 'true',
    };
    String query([MapEntry<String, String>? extra]) {
      final all = [...params.entries, if (extra != null) extra];
      if (all.isEmpty) return '';
      return '?${all.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';
    }

    if (item.isEpisode && item.seriesId != null) {
      context
          .push('/detail/${item.seriesId}${query(MapEntry('episode', item.id))}');
    } else {
      context.push('/detail/${item.id}${query()}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = widget.aggregate
        ? ref.watch(aggregateFavoriteItemsProvider)
        : ref.watch(favoriteItemsProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        flexibleSpace: const GlassBackdrop(),
        title: TextField(
          key: const ValueKey('favoritesSearchResultField'),
          controller: _controller,
          autofocus: true,
          onChanged: (v) => setState(() => _query = v),
          textInputAction: TextInputAction.search,
          style: TextStyle(color: HimiText.primary(context), fontSize: 16),
          decoration: InputDecoration(
            hintText: '搜索收藏的影片',
            hintStyle: TextStyle(color: HimiText.t54(context)),
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.10),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: async.when(
          loading: () => const SkeletonPosterGrid(columns: 3, rows: 3),
          error: (e, _) => Center(
            child: Text('收藏加载失败：$e',
                style: TextStyle(color: HimiText.secondary(context))),
          ),
          data: (groups) {
            final all = [
              ...groups.movies,
              ...groups.series,
              ...groups.episodes,
            ];
            final q = _query.trim().toLowerCase();
            var hits = q.isEmpty
                ? all
                : all.where((e) => _matches(e.item, q)).toList();

            // 聚合模式服务器筛选（保持服务端顺序，去重）。
            final servers = <String, String>{}; // id -> label
            for (final e in hits) {
              final id = e.serverId;
              if (id != null && !servers.containsKey(id)) {
                servers[id] = e.server?.label ?? id;
              }
            }
            final selectedId = servers.containsKey(_selectedServerId)
                ? _selectedServerId
                : null;
            if (selectedId != null) {
              hits = hits.where((e) => e.serverId == selectedId).toList();
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.aggregate)
                  SizedBox(
                    width: 116,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(8, 8, 0, 16),
                      children: [
                        _ServerChip(
                          key: const ValueKey('favSearchChip_all'),
                          label: '全部',
                          selected: selectedId == null,
                          accent: UiTokens.navAccent(ref
                              .watch(settingsProvider
                                  .select((s) => s.themeColor))),
                          onTap: () =>
                              setState(() => _selectedServerId = null),
                        ),
                        for (final e in servers.entries)
                          _ServerChip(
                            key: ValueKey('favSearchChip_${e.key}'),
                            label: e.value,
                            selected: selectedId == e.key,
                            accent: UiTokens.navAccent(ref
                                .watch(settingsProvider
                                    .select((s) => s.themeColor))),
                            onTap: () =>
                                setState(() => _selectedServerId = e.key),
                          ),
                      ],
                    ),
                  ),
                Expanded(child: _buildResults(context, hits)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context, List<FavoriteEntry> hits) {
    if (hits.isEmpty) {
      return Center(
        child: Text(
          _query.trim().isEmpty ? '还没有收藏，去详情页点爱心收藏吧' : '没有匹配的收藏',
          style: TextStyle(color: HimiText.secondary(context)),
        ),
      );
    }
    return LayoutBuilder(builder: (context, constraints) {
      // 与全局搜索结果网格同款列宽算法（2~6 列自适应）。
      final w = constraints.maxWidth - 20;
      final columns = (w / 170).floor().clamp(2, 6);
      final cellWidth = (w - 8 * (columns - 1)) / columns;
      final childAspectRatio = cellWidth / PosterCard.heightFor(cellWidth);
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(8, 8, 12, 16),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          childAspectRatio: childAspectRatio,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: hits.length,
        itemBuilder: (context, index) {
          final e = hits[index];
          return PosterCard(
            key: ValueKey('favSearchCard_${e.item.id}_${e.serverId ?? ''}'),
            heroTag: 'poster_${e.item.id}_${e.serverId ?? ''}',
            item: e.item,
            width: cellWidth,
            serverBadge: widget.aggregate ? e.server?.label : null,
            // 721：跨服务器图片用来源服务器鉴权（飞牛海报 401 真因）。
            accessToken: e.server?.accessToken,
            userAgent: e.server?.userAgent,
            onTap: () => _openEntry(context, e),
          );
        },
      );
    });
  }
}

/// 左栏服务器筛选片：选中主题色实底，未选中半透明玻璃（与全局搜索同款）。
class _ServerChip extends StatelessWidget {
  const _ServerChip({
    super.key,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.22)
                : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? accent : Colors.white.withValues(alpha: 0.10),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: selected ? Colors.white : Colors.white70,
            ),
          ),
        ),
      ),
    );
  }
}
