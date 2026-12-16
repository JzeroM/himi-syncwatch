import 'package:flutter/material.dart';
import 'package:himi_syncwatch/widgets/glass/glass_refresh_indicator.dart';
import 'package:himi_syncwatch/widgets/skeleton.dart';
import 'package:himi_syncwatch/widgets/stagger_reveal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/models/category_filter.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/services/server_error_text.dart';
import 'package:himi_syncwatch/utils/poster_grid.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/glass/scroll_glass_scope.dart';
import 'package:himi_syncwatch/widgets/glass/media_context_menu.dart';
import 'package:himi_syncwatch/widgets/media_filter_panel.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';
import 'package:himi_syncwatch/widgets/poster_hero.dart';
import 'package:himi_syncwatch/widgets/tv/tv_app_bar_icon_button.dart';
import 'package:himi_syncwatch/widgets/tv/tv_refresh_hotkey.dart';

enum SortOption {
  // DateLastContentAdded：Series 有新集入库时该字段更新，更新过的剧集
  // 排前（DateCreated 是系列首次入库时间，新集不变故排位不动）
  dateDesc('最近添加', 'DateLastContentAdded', 'Descending'),
  nameAsc('名称 A-Z', 'SortName', 'Ascending'),
  nameDesc('名称 Z-A', 'SortName', 'Descending'),
  yearDesc('年份 ↓', 'ProductionYear', 'Descending'),
  yearAsc('年份 ↑', 'ProductionYear', 'Ascending'),
  ratingDesc('评分 ↓', 'CommunityRating', 'Descending'),
  ratingAsc('评分 ↑', 'CommunityRating', 'Ascending');

  final String label;
  final String sortBy;
  final String sortOrder;
  const SortOption(this.label, this.sortBy, this.sortOrder);
}

enum FilterOption {
  all('全部', null),
  movie('电影', 'Movie'),
  series('剧集', 'Series');

  final String label;
  final String? embyValue;
  const FilterOption(this.label, this.embyValue);
}

FilterOption _defaultFilter(String? collectionType) {
  switch (collectionType) {
    case 'movies':
      return FilterOption.movie;
    case 'tvshows':
      return FilterOption.series;
    default:
      return FilterOption.all;
  }
}

class CategoryScreen extends ConsumerStatefulWidget {
  final String libraryId;
  final String? libraryName;
  final String? collectionType;

  const CategoryScreen({
    super.key,
    required this.libraryId,
    this.libraryName,
    this.collectionType,
  });

  /// 分类页网格列数（全平台）：见设置项「分类页每行海报数」。
  ///
  /// - [columns] 指定值优先（null = 自动）；
  /// - 自动：TV 每行基准 120 逻辑px（1080p 盒子 960 宽 → 8 列），
  ///   宽屏 180（现状），窄屏固定 4（现状）；
  /// - 屏幕保护：每列不低于 80 逻辑px，指定列数放不下时压回
  ///   可显示的最大值（各分支另有上限封顶）。
  @visibleForTesting
  static int gridColumns({
    required double width,
    required bool tvMode,
    int? columns,
    bool? desktop,
  }) =>
      posterGridColumns(
          width: width,
          tvMode: tvMode,
          columns: columns,
          desktop: desktop ?? isDesktopPlatform);

  @override
  ConsumerState<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends ConsumerState<CategoryScreen> {
  final ScrollController _scrollController = ScrollController();
  final int _pageSize = 30;

  List<MediaItem> _items = [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  String? _error;
  int _startIndex = 0;
  bool _hasMore = true;

  /// 700（补充 C#6）：请求竞态守卫代号——发起新加载即递增，晚到的旧响应
  /// 代号不匹配则丢弃，防快速切筛选/排序时闪回旧数据。
  int _loadGen = 0;

  SortOption _sortOption = SortOption.dateDesc;
  late FilterOption _filterOption;

  /// 服务端筛选条件（播放状态/类型/年份/分级），与排序并存。
  CategoryFilter _mediaFilter = CategoryFilter.empty;

  /// 筛选面板可选项缓存（进页预取 + 打开面板时懒加载；类型范围变更后失效）。
  MediaFilterOptions? _filterOptions;

  /// 在途的可选项请求（预取与打开面板共享，去重避免重复网络往返）。
  Future<MediaFilterOptions>? _filterOptionsFuture;

  /// 筛选面板打开中（防重入：连点只会弹出一个面板）。
  bool _filterOpening = false;

  bool get _showFilterChips =>
      widget.collectionType != 'movies' && widget.collectionType != 'tvshows';

  /// 飞牛影视（拍板 700）：去掉「全部/电影/剧集」tab——库是啥显示啥，
  /// 隐藏 type 约束由适配器按库分类下发；Emby 保持原 tab 行为。
  bool get _isFnos => ref
      .watch(embyConfigProvider.select((c) => c?.serverType == ServerTypes.fnos));

  @override
  void initState() {
    super.initState();
    _filterOption = _defaultFilter(widget.collectionType);
    _scrollController.addListener(_onScroll);
    // 进页即后台预取可选项（v1.1.235）：让首次打开筛选面板连选项都瞬时，
    // 不必等网络往返。失败/未完成不影响主列表加载。
    _prefetchFilterOptions();
    _loadFirstPage();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      _loadMore();
    }
  }

  Future<void> _loadFirstPage() async {
    // 700（补充 C#6）：请求竞态守卫——快速切筛选/排序/服务器时，旧请求的
    // 响应晚到也不得回写状态（防闪回旧数据）。generation 递增即作废旧代。
    final gen = ++_loadGen;
    setState(() {
      _isLoading = true;
      _error = null;
      _items = [];
      _startIndex = 0;
      _hasMore = true;
    });

    try {
      final embyService = ref.read(mediaServerProvider);
      final items = await embyService.getItems(
        parentId: widget.libraryId,
        limit: _pageSize,
        startIndex: 0,
        includeItemTypes: _filterOption.embyValue,
        fields:
            'ImageTags,PrimaryImageAspectRatio,ProductionYear,CommunityRating,IndexNumber,UserData',
        sortBy: _sortOption.sortBy,
        sortOrder: _sortOption.sortOrder,
        filters: _mediaFilter.watchStatusParam,
        genres: _mediaFilter.genresParam,
        years: _mediaFilter.yearsParam,
        officialRatings: _mediaFilter.ratingsParam,
        filterTags: _mediaFilter.fnosFilterTags,
      );

      if (!mounted || gen != _loadGen) return; // 竞态：已发起更新请求
      setState(() {
        _items = items;
        _startIndex = items.length;
        _hasMore = items.length >= _pageSize;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || gen != _loadGen) return;
      setState(() {
        _error = serverErrorText(e);
        _isLoading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || !_hasMore) return;
    final gen = _loadGen;
    setState(() => _isLoadingMore = true);

    try {
      final embyService = ref.read(mediaServerProvider);
      final moreItems = await embyService.getItems(
        parentId: widget.libraryId,
        limit: _pageSize,
        startIndex: _startIndex,
        includeItemTypes: _filterOption.embyValue,
        fields:
            'ImageTags,PrimaryImageAspectRatio,ProductionYear,CommunityRating,IndexNumber,UserData',
        sortBy: _sortOption.sortBy,
        sortOrder: _sortOption.sortOrder,
        filters: _mediaFilter.watchStatusParam,
        genres: _mediaFilter.genresParam,
        years: _mediaFilter.yearsParam,
        officialRatings: _mediaFilter.ratingsParam,
        filterTags: _mediaFilter.fnosFilterTags,
      );

      if (!mounted || gen != _loadGen) return; // 竞态：期间已换筛选/重载
      if (moreItems.isNotEmpty) {
        setState(() {
          _items.addAll(moreItems);
          _startIndex += moreItems.length;
          _hasMore = moreItems.length >= _pageSize;
        });
      } else {
        setState(() => _hasMore = false);
      }
    } catch (_) {}

    if (!mounted || gen != _loadGen) return;
    setState(() => _isLoadingMore = false);
  }

  void _onSortChanged(SortOption? value) {
    if (value == null || value == _sortOption) return;
    setState(() => _sortOption = value);
    _loadFirstPage();
  }

  /// 后台预取筛选面板可选项（进页调用一次；类型范围变更后失效重取）。
  ///
  /// 复用在途 future 去重：预取与打开面板共享同一请求，避免重复网络往返。
  /// 失败/未完成不影响主列表，面板侧仍可走 optionsFuture 先弹后填。
  void _prefetchFilterOptions() {
    if (_filterOptions != null || _filterOptionsFuture != null) return;
    final future = ref.read(mediaServerProvider).getFilterOptions(
          parentId: widget.libraryId,
          includeItemTypes: _filterOption.embyValue,
        );
    _filterOptionsFuture = future;
    future.then((options) {
      if (!mounted) return;
      setState(() => _filterOptions = options);
    }).whenComplete(() {
      if (mounted) _filterOptionsFuture = null;
    });
  }

  void _onFilterChanged(FilterOption value) {
    if (value == _filterOption) return;
    setState(() {
      _filterOption = value;
      // 库内类型范围变化 → 面板可选项需按新范围重取
      _filterOptions = null;
      _filterOptionsFuture = null;
    });
    // 按新范围重新预取，让下次打开面板仍瞬时
    _prefetchFilterOptions();
    _loadFirstPage();
  }

  /// 打开筛选面板；确认后应用新筛选并重置分页重载。
  ///
  /// 防重入（v1.1.234）：面板 await 期间再次点击会被忽略，否则会弹出两个
  /// 叠加的筛选面板。
  ///
  /// 先弹后填（v1.1.235）：不再 await 可选项请求——命中缓存直接传 options，
  /// 未命中则把预取的 future 传给面板（面板立即弹出，选项就绪后补上）。
  Future<void> _openFilterPanel() async {
    if (_filterOpening) return;
    setState(() => _filterOpening = true);
    try {
      final cached = _filterOptions;
      final result = await showMediaFilterPanel(
        context,
        current: _mediaFilter,
        options: cached,
        optionsFuture: cached == null
            ? (_filterOptionsFuture ??= _fetchFilterOptions())
            : null,
        tvMode: ref.read(settingsProvider.select((s) => s.tvMode)),
      );
      if (result == null || !mounted || result == _mediaFilter) return;
      setState(() => _mediaFilter = result);
      _loadFirstPage();
    } finally {
      if (mounted) setState(() => _filterOpening = false);
    }
  }

  /// 拉取可选项并写回缓存（供 _openFilterPanel 在无缓存且无预取时兜底）。
  Future<MediaFilterOptions> _fetchFilterOptions() async {
    final options = await ref.read(mediaServerProvider).getFilterOptions(
          parentId: widget.libraryId,
          includeItemTypes: _filterOption.embyValue,
        );
    if (mounted) setState(() => _filterOptions = options);
    return options;
  }

  @override
  Widget build(BuildContext context) {
    // 主题色三段渐变背景（null 时保持应用底色，与首页/详情页一致）

    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: const TvBackButton(),
        title: Text(widget.libraryName ?? '分类'),
        flexibleSpace: const GlassBackdrop(),
        actions: [
          TvAppBarIconButton(
            key: const Key('categoryFilterButton'),
            icon: Icons.filter_list,
            color: _mediaFilter.isNotEmpty
                ? Theme.of(context).colorScheme.primary
                : null,
            tooltip: '筛选',
            // 打开期间置灰：配合防重入守卫，杜绝连点弹出两个面板
            onPressed: _filterOpening ? null : _openFilterPanel,
          ),
          TvMenuIconButton<SortOption>(
            icon: Icons.sort,
            tooltip: '排序',
            onSelected: _onSortChanged,
            itemsBuilder: (context) => SortOption.values.map((opt) {
              return PopupMenuItem(
                value: opt,
                child: Row(
                  children: [
                    if (opt == _sortOption)
                      const Icon(Icons.check, size: 18, color: Colors.green)
                    else
                      const SizedBox(width: 18),
                    const SizedBox(width: 8),
                    Text(opt.label),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
      body: AnimatedContainer(
        key: const Key('categoryBackground'),
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          // 698 N44：非首页同款全屏海报氛围洗（main_shell PosterBackdrop 透出）。
                  color: Colors.transparent,
        ),
        child: Column(
          children: [
            // extendBodyBehindAppBar：内容从屏顶开始，先给 AppBar 留位
            SizedBox(height: GlassConfig.topInsetOf(context)),
            if (!_isFnos && _showFilterChips) _buildFilterChips(),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChips() {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: FilterOption.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final opt = FilterOption.values[index];
          final selected = opt == _filterOption;
          return FilterChip(
            label: Text(opt.label),
            selected: selected,
            onSelected: (_) => _onFilterChanged(opt),
            selectedColor: Theme.of(context).colorScheme.primaryContainer,
            checkmarkColor: Theme.of(context).colorScheme.primary,
          );
        },
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      // 687：骨架屏（形状预告内容布局，感知速度比转圈快）。
      // 802：列数与真实网格同源（设置项/宽度响应式）。
      return LayoutBuilder(
        builder: (context, constraints) => SkeletonPosterGrid(
          columns: CategoryScreen.gridColumns(
            width: constraints.maxWidth,
            tvMode: ref.watch(settingsProvider.select((s) => s.tvMode)),
            columns: ref.watch(settingsProvider.select((s) => s.categoryColumns)),
          ),
          rows: 3,
          spacing: 8,
          padding: const EdgeInsets.all(8),
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(_error!, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loadFirstPage,
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }

    if (_items.isEmpty) {
      return Center(
        child: Text(
          _mediaFilter.isNotEmpty ? '筛选无匹配项' : '暂无内容',
          key: const Key('categoryEmptyText'),
        ),
      );
    }

    return TvRefreshHotkey(
      onRefresh: _loadFirstPage,
      child: GlassRefreshIndicator(
        onRefresh: _loadFirstPage,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columns = CategoryScreen.gridColumns(
              width: constraints.maxWidth,
              tvMode: ref.watch(settingsProvider.select((s) => s.tvMode)),
              columns:
                  ref.watch(settingsProvider.select((s) => s.categoryColumns)),
            );
            // 按列宽精确匹配 2:3 海报 + 文字区，海报完整不裁切
            final cellWidth =
                (constraints.maxWidth - 8 * 2 - 8 * (columns - 1)) / columns;
            // 700（流畅度）：主轴定高 [mainAxisExtent] 直接给 sliver 精确
            // 行高——免 childAspectRatio 除法估算滚动范围，惯性手感更实。
            final mainAxisExtent = PosterCard.heightFor(cellWidth);

            // 703d：ScrollGlassScope 广播滚动态（StaggerReveal 进场动画
            // 滚动中直出终态，不与滚动抢帧）；703e S1：边缘渐进模糊融解。
            return ScrollGlassScope(
              child: CustomScrollView(
              controller: _scrollController,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(8),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisExtent: mainAxisExtent,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      // 687：入场 stagger（只播一次）+ 每项独立图层
                      (context, index) => StaggerReveal(
                        index: index,
                        // 688：用 item id 作稳定标识（防滚动回收后重播）
                        itemKey: _items[index].id,
                        child: RepaintBoundary(
                          child: PosterCard(
                            key: ValueKey('posterCard_${_items[index].id}'),
                            // 687：Hero 共享元素
                            heroTag: posterHeroTag(_items[index].id),
                            item: _items[index],
                            width: cellWidth,
                            onTap: () =>
                                context.push('/detail/${_items[index].id}'),
                            onLongPress: (rect) => showPosterCardMenu(
                                context, ref, _items[index], rect),
                          ),
                        ),
                      ),
                      childCount: _items.length,
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _buildFooter(),
                ),
                SliverToBoxAdapter(
                  child:
                      SizedBox(height: MediaQuery.of(context).padding.bottom),
                ),
              ],
            ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFooter() {
    if (_isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (!_hasMore && _items.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: Text(
            '已加载全部 ${_items.length} 项',
            style: TextStyle(color: Colors.grey[500], fontSize: 13),
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }
}
