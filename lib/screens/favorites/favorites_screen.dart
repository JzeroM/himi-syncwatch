import 'package:flutter/material.dart';
import 'package:himi_syncwatch/widgets/glass/glass_refresh_indicator.dart';
import 'package:himi_syncwatch/widgets/skeleton.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/favorites_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/search/global_search_screen.dart';
import 'package:himi_syncwatch/widgets/favorite_episode_card.dart';
import 'package:himi_syncwatch/widgets/favorites_search_bar.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/glass/media_context_menu.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';

/// 收藏页（壳层分支，导航栏 index 1）：电影 / 电视剧 / 集 三分区，
/// 每区全部铺开，右上「查看所有」为可选入口；数据源为当前服务器
/// Emby 收藏（[favoriteItemsProvider]）。背景同主题色三段渐变。
class FavoritesScreen extends ConsumerWidget {
  const FavoritesScreen({super.key});

  /// 722：非 TV 顶栏总高（标题 48 + 搜索条带 44）单一真相源——
  /// AppBar 与 body 顶部避让共用，根治内容钻进顶栏底下的重叠。
  static const double topBarHeight = 92;

  static const double _posterWidth = 110;
  static const double _episodeWidth = 190;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    final aggregateMode =
        ref.watch(settingsProvider.select((s) => s.isTmdbHome));
    final async = aggregateMode
        ? ref.watch(aggregateFavoriteItemsProvider)
        : ref.watch(favoriteItemsProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: tvMode
          // 721 拍板「TV 版不改」：TV 保持无顶栏。
          ? null
          : AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              automaticallyImplyLeading: false,
              centerTitle: true,
              toolbarHeight: 48,
              title: const Text(
                '收藏',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 2,
                  color: Colors.white,
                ),
              ),
              // 721：票券形搜索条（左右半圆缺口，设计稿 v17 1:1）——
              // 点「搜索」/回车跳收藏内结果页（全局搜索同款布局，只搜收藏）。
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(44),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  // 726：票券搜索条居中封顶 560——Windows 宽窗口下不再拉太长
                  // （窄屏 < 560 时仍铺满）。
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: FavoritesSearchBar(
                        accent: UiTokens.navAccent(ref.watch(
                            settingsProvider.select((s) => s.themeColor))),
                        onSearch: (q) => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => GlobalSearchScreen(
                              favoritesMode: true,
                              initialQuery: q,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              flexibleSpace: const GlassBackdrop(),
            ),
      body: AnimatedContainer(
        key: const Key('favoritesBackground'),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          // 698 N44：非首页同款全屏海报氛围洗（main_shell PosterBackdrop 透出）。
                  color: Colors.transparent,
        ),
        child: GlassRefreshIndicator(
          onRefresh: () => aggregateMode
              ? ref.refresh(aggregateFavoriteItemsProvider.future)
              : ref.refresh(favoriteItemsProvider.future),
          child: async.when(
            // 687：骨架屏
            loading: () =>
                const SkeletonPosterGrid(columns: 3, rows: 3),
            error: (e, _) => _centered('收藏加载失败：$e'),
            data: (groups) => groups.isEmpty
                ? _centered(aggregateMode
                    ? '所有服务器都没有收藏'
                    : '还没有收藏，去详情页点爱心收藏吧')
                : _buildSections(
                    context, ref, groups, tvMode, aggregateMode),
          ),
        ),
      ),
    );
  }

  /// 可滚动空态/错误态（RefreshIndicator 需要可滚动子级）。
  Widget _centered(String text) {
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        children: [
          SizedBox(
            height: constraints.maxHeight,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 15),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSections(BuildContext context, WidgetRef ref,
      FavoriteGroups groups, bool tvMode, bool aggregateMode) {
    return ListView(
      padding: EdgeInsets.only(
        // 722：避让高度与顶栏常量对齐（旧 topInsetOf 按单行 56 算 →
        // 内容钻进 92 高顶栏底下，收藏/资源/声网三页重叠根因）。
        top: tvMode
            ? 12
            : GlassConfig.topInsetFor(context, FavoritesScreen.topBarHeight),
        bottom: GlassConfig.bottomReserveOf(context),
      ),
      children: [
        if (aggregateMode && groups.failedServerCount > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              '有 ${groups.failedServerCount} 台服务器收藏加载失败',
              style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
            ),
          ),
        if (groups.movies.isNotEmpty)
          _FavoriteSection(
            title: '电影',
            type: 'movie',
            items: groups.movies,
            cardWidth: _posterWidth,
            episodeStyle: false,
            aggregateMode: aggregateMode,
            onOpen: (entry) => _openEntry(context, entry, aggregateMode),
            onItemLongPress: aggregateMode
                ? null
                : (item, rect) => showPosterCardMenu(context, ref, item, rect),
          ),
        if (groups.series.isNotEmpty)
          _FavoriteSection(
            title: '电视剧',
            type: 'series',
            items: groups.series,
            cardWidth: _posterWidth,
            episodeStyle: false,
            aggregateMode: aggregateMode,
            onOpen: (entry) => _openEntry(context, entry, aggregateMode),
            onItemLongPress: aggregateMode
                ? null
                : (item, rect) => showPosterCardMenu(context, ref, item, rect),
          ),
        if (groups.episodes.isNotEmpty)
          _FavoriteSection(
            title: '集',
            type: 'episode',
            items: groups.episodes,
            cardWidth: _episodeWidth,
            episodeStyle: true,
            aggregateMode: aggregateMode,
            onOpen: (entry) => _openEntry(context, entry, aggregateMode),
          ),
      ],
    );
  }

  void _openEntry(
      BuildContext context, FavoriteEntry entry, bool aggregateMode) {
    final item = entry.item;
    final params = <String, String>{
      if (entry.serverId != null) 'server': entry.serverId!,
      if (aggregateMode) 'aggregate': 'true',
    };
    String query([MapEntry<String, String>? extra]) {
      final all = [...params.entries, if (extra != null) extra];
      if (all.isEmpty) return '';
      return '?${all.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';
    }

    if (item.isEpisode && item.seriesId != null) {
      context.push('/detail/${item.seriesId}${query(MapEntry('episode', item.id))}');
    } else {
      context.push('/detail/${item.id}${query()}');
    }
  }
}

/// 单个分区：标题 + 「查看所有」+ 全部卡片（Wrap 铺开）。
class _FavoriteSection extends StatelessWidget {
  const _FavoriteSection({
    required this.title,
    required this.type,
    required this.items,
    required this.cardWidth,
    required this.episodeStyle,
    required this.aggregateMode,
    required this.onOpen,
    this.onItemLongPress,
  });

  final String title;
  final String type;
  final List<FavoriteEntry> items;
  final double cardWidth;
  final bool episodeStyle;
  final bool aggregateMode;
  final void Function(FavoriteEntry entry) onOpen;

  /// 仅电影/剧集卡片支持长按（单集不加）。
  final void Function(MediaItem item, Rect anchor)? onItemLongPress;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Row(
            children: [
              Text(
                title,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              TextButton(
                key: Key('favoritesViewAll_$type'),
                onPressed: () => context.push(
                  '/favorites/all?type=$type&title=${Uri.encodeComponent(title)}',
                ),
                child: const Text('查看所有'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 12,
            runSpacing: 16,
            children: [
              for (final entry in items)
                SizedBox(
                  width: cardWidth,
                  child: episodeStyle
                      ? FavoriteEpisodeCard(
                          item: entry.item,
                          width: cardWidth,
                          // 721：跨服务器图片用来源服务器鉴权。
                          accessToken: entry.server?.accessToken,
                          userAgent: entry.server?.userAgent,
                          onTap: () => onOpen(entry),
                        )
                      : PosterCard(
                          // 687：Hero 共享元素（收藏 → 详情页）
                          heroTag: 'poster_${entry.item.id}',
                          item: entry.item,
                          width: cardWidth,
                          serverBadge:
                              aggregateMode ? entry.server?.label : null,
                          // 721：跨服务器图片用来源服务器鉴权。
                          accessToken: entry.server?.accessToken,
                          userAgent: entry.server?.userAgent,
                          onTap: () => onOpen(entry),
                          onLongPress: onItemLongPress == null
                              ? null
                              : (rect) => onItemLongPress!(entry.item, rect),
                        ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
