import 'dart:async';

import 'package:flutter/material.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/utils/motion.dart';
import 'package:himi_syncwatch/widgets/skeleton.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/favorites_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/services/global_search_service.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/services/search_history_store.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';
import 'package:himi_syncwatch/widgets/poster_hero.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:himi_syncwatch/widgets/tv/tv_exclude_editable.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import '../../core/ui_tokens.dart';
import 'package:himi_syncwatch/widgets/stagger_reveal.dart';

/// 全局聚合搜索页：左栏服务器筛选 + 右栏资源卡片。
///
/// - 左栏：全部 + 有结果的服务器（保持服务端返回顺序），点选过滤右侧网格
/// - 右栏：2+ 列海报网格，卡片左上带服务器名角标（「全部」视图区分来源）
/// - 底色与首页/分类页一致：主题色三段渐变（未设主题色时应用底色）
/// - 结果携带 server 参数进详情，不切换激活服务器
/// - 输入防抖 280ms：非空打字期间零网络、主区零重建；清空立即回落提示态
/// - 换词保留上一批结果 + 顶部细进度条；结果增量到达（先到先出）
class GlobalSearchScreen extends ConsumerStatefulWidget {
  const GlobalSearchScreen({
    super.key,
    this.roomCode,
    this.favoritesMode = false,
    this.initialQuery = '',
  });

  /// 非空 = 房间模式：选片打开 roomMode 详情挑资源，
  /// 资源数据经本页 pop 带回（资源面板 await 本页 push 的结果）。
  final String? roomCode;

  /// 723 A：**收藏模式**——页面与全局搜索完全一致（左栏/网格/历史/详情），
  /// 只是数据源换成收藏（favoriteItemsProvider），结果只显示收藏里的。
  /// 由收藏页票券搜索条入口传入。
  final bool favoritesMode;

  /// 预填关键词（收藏模式由搜索条带入，直接进入结果）。
  final String initialQuery;

  @override
  ConsumerState<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends ConsumerState<GlobalSearchScreen> {
  final TextEditingController _controller = TextEditingController();

  /// 实时输入值：仅驱动清空按钮（ValueListenableBuilder 局部刷新），
  /// 打字过程不触发整屏 setState。
  final ValueNotifier<String> _liveQuery = ValueNotifier<String>('');

  /// 防抖后的搜索词（驱动搜索与主体切换）。
  String _debouncedQuery = '';

  /// 是否已有输入（false = 显示空词提示；空→非空边界时才翻转）。
  bool _hasInput = false;

  Timer? _debounceTimer;
  StreamSubscription<List<GlobalSearchResult>>? _subscription;

  /// 707：本地搜索历史（防抖后实际搜索的词才记）。
  final SearchHistoryStore _history = SearchHistoryStore();

  /// 最近一批结果（null = 尚无）；换词期间保留旧果不闪空。
  List<GlobalSearchResult>? _results;
  bool _loading = false;

  /// 左栏选中服务器（null = 全部）。
  String? _selectedServerId;

  /// 723 A：收藏模式首搜是否已启动（等 favoriteItemsProvider 就绪）。
  bool _favoriteSearchStarted = false;

  @override
  void initState() {
    super.initState();
    _history.load().then((_) {
      if (mounted) setState(() {});
    });
    // 785：预填关键词不再限收藏模式——顶栏搜索回车 / 底栏「查看全部」带词
    // 进结果页时同样要**带入并立即搜索**（截图现象：词在框里但结果空）。
    if (widget.initialQuery.trim().isNotEmpty) {
      _controller.text = widget.initialQuery;
      _liveQuery.value = widget.initialQuery;
      _hasInput = true;
      _debouncedQuery = widget.initialQuery.trim();
      if (!widget.favoritesMode) {
        // 收藏模式在 build 中等 favoriteItemsProvider 就绪再搜（723 A）；
        // 普通模式首帧后直接启动搜索，结果直接列出。
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _history.add(_debouncedQuery).then((_) {
            if (mounted) setState(() {});
          });
          _startSearch(_debouncedQuery);
        });
      }
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _subscription?.cancel();
    _controller.dispose();
    _liveQuery.dispose();
    super.dispose();
  }

  /// 723 A：收藏模式——从**原始收藏聚合（不去重）**本地过滤，组装与全局
  /// 搜索同款 [GlobalSearchResult]，下游渲染/服务器栏/详情跳转完全复用。
  /// 729：搜索**不去重**（同一片在多台服务器各显示一条），与收藏页列表
  /// （去重展示）区分开。
  Stream<List<GlobalSearchResult>> _favoriteStream(String q) {
    final lower = q.toLowerCase();
    final agg = ref.read(rawFavoriteAggregateProvider).valueOrNull;
    if (agg == null) return Stream.value(const []);
    final matched = <GlobalSearchResult>[
      for (final e in agg.entries)
        if (e.item.name.toLowerCase().contains(lower) ||
            (e.item.seriesName?.toLowerCase().contains(lower) ?? false))
          GlobalSearchResult(
            server: e.server ??
                EmbyServerConfig(
                  id: 'local',
                  serverUrl: '',
                  serverName: '收藏',
                  serverId: 'local',
                  username: '',
                  accessToken: '',
                  userId: '',
                ),
            item: e.item,
          ),
    ];
    return Stream.value(matched);
  }

  /// 启动（或清空）搜索订阅：保留旧 [_results]，首批快照到达后替换。
  void _startSearch(String q) {
    _subscription?.cancel();
    _subscription = null;
    if (q.isEmpty) {
      _results = null;
      _loading = false;
      return;
    }
    _loading = true;
    final stream = widget.favoritesMode
        ? _favoriteStream(q)
        : ref
            .read(globalSearchProvider)
            .searchStream(q, ref.read(embyServerListProvider));
    _subscription = stream.listen(
      (snap) {
        if (mounted) setState(() => _results = snap);
      },
      onDone: () {
        if (mounted) setState(() => _loading = false);
      },
      onError: (_) {
        if (mounted) setState(() => _loading = false);
      },
    );
  }

  void _onChanged(String v) {
    final wasEmpty = _liveQuery.value.trim().isEmpty;
    _liveQuery.value = v;
    _debounceTimer?.cancel();

    if (v.trim().isEmpty) {
      // 删到空：立即回落提示态（高频动作不防抖）
      if (_hasInput) {
        setState(() {
          _hasInput = false;
          _debouncedQuery = '';
          _selectedServerId = null;
          _startSearch('');
        });
      }
      return;
    }

    if (wasEmpty) {
      // 空→非空边界：仅此翻转（提示态→等待）；其余打字零重建
      setState(() => _hasInput = true);
    }
    _debounceTimer = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      final q = v.trim();
      if (q == _debouncedQuery) return;
      setState(() {
        _debouncedQuery = q;
        _startSearch(q);
      });
      // 707：只记录真正发起搜索的词（去重置顶，上限 10）。
      _history.add(q).then((_) {
        if (mounted) setState(() {});
      });
    });
  }

  void _clear() {
    _debounceTimer?.cancel();
    _controller.clear();
    _liveQuery.value = '';
    setState(() {
      _hasInput = false;
      _debouncedQuery = '';
      _selectedServerId = null;
      _startSearch('');
    });
  }

  Future<void> _openDetail(GlobalSearchResult r) async {
    final serverId = r.server.id;
    final itemId = r.item.id;
    final roomCode = widget.roomCode;
    if (roomCode == null) {
      Navigator.of(context).pop();
      context.push('/detail/$itemId?server=${Uri.encodeComponent(serverId)}');
      return;
    }
    // 房间模式：详情打开挑资源，返回的资源数据带回调用方（资源面板）。
    // 详情直接返回 null（未选资源）时留在本页，可继续挑选。
    final data = await context.push<Map<String, dynamic>>(
      '/detail/$itemId?server=${Uri.encodeComponent(serverId)}'
      '&roomMode=true&roomCode=${Uri.encodeComponent(roomCode)}',
    );
    if (data != null && mounted) Navigator.of(context).pop(data);
  }

  @override
  Widget build(BuildContext context) {
    // 主题色三段渐变底（与首页/分类页一致）
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));

    // 723 A：收藏模式——收藏 provider 就绪后启动预填词的搜索（首帧
    // initState 时数据未到，valueOrNull 为 null → 必须等 ready）。
    if (widget.favoritesMode && _debouncedQuery.isNotEmpty) {
      final favAsync = ref.watch(rawFavoriteAggregateProvider);
      final wasReady = _favoriteSearchStarted;
      if (favAsync.hasValue && !wasReady) {
        _favoriteSearchStarted = true;
        _startSearch(_debouncedQuery);
      } else if (favAsync.isLoading && wasReady) {
        _favoriteSearchStarted = false;
      }
    }

    // 786：桌面 frameless 下顶部让出标题行（44）——系统三钮在上，本页
    // 搜索栏落在其下方，不再压在三钮上（此前标题栏等于 0）。
    final chromeInset = WindowControls.isSupported &&
            WindowControls.frameless.value
        ? 44.0
        : 0.0;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: EdgeInsets.only(top: chromeInset),
        child: Container(
        key: const Key('searchBackground'),
        decoration:
            BoxDecoration(
              // 698 N44：非首页同款全屏海报氛围洗（main_shell PosterBackdrop 透出）。
                  color: Colors.transparent,),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 12, 4),
                child: Row(
                  children: [
                    IconButton(
                      key: const ValueKey('globalSearchBack'),
                      // 705：换自绘 back PNG（Material 箭头兜底）。
                      icon: TintableIcon(
                        ComponentIcons.back,
                        color: HimiText.primary(context),
                        fallback: Icons.arrow_back,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      // TV 下输入框屏蔽焦点 + 不抢占（directional 下方向键
                      // 被文本编辑快捷键吞掉，打开即卡死；TV 搜索走扫码/
                      // 资源面板）。
                      child: tvExcludeEditable(
                        tvMode: tvMode,
                        child: TextField(
                          key: const ValueKey('globalSearchField'),
                          controller: _controller,
                          autofocus: !tvMode,
                          style: TextStyle(color: HimiText.primary(context)),
                          decoration: InputDecoration(
                            hintText: '输入关键词搜索全部服务器',
                            hintStyle: TextStyle(color: HimiText.t54(context)),
                            filled: true,
                            // 799：亮色系搜索框用高不透明浅白底 + 清晰描边
                            //（原先 fill 近白且无边框，在亮色氛围底上看不清）。
                            fillColor: HimiColors.of(context).isDark
                                ? HimiColors.of(context).inputFill
                                : const Color(0xE6FFFFFF),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(UiTokens.radiusMd),
                              borderSide: HimiColors.of(context).isDark
                                  ? BorderSide.none
                                  : BorderSide(
                                      color: HimiColors.of(context).border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(UiTokens.radiusMd),
                              borderSide: HimiColors.of(context).isDark
                                  ? BorderSide.none
                                  : BorderSide(
                                      color: HimiColors.of(context).border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(UiTokens.radiusMd),
                              borderSide: BorderSide(
                                color: Theme.of(context).colorScheme.primary,
                                width: 1.5,
                              ),
                            ),
                            suffixIcon: ValueListenableBuilder<String>(
                              valueListenable: _liveQuery,
                              builder: (context, v, _) => v.isEmpty
                                  ? const SizedBox.shrink()
                                  : IconButton(
                                      key: const ValueKey('globalSearchClear'),
                                      icon: Icon(Icons.clear,
                                          color: HimiText.secondary(context)),
                                      onPressed: _clear,
                                    ),
                            ),
                          ),
                          onChanged: _onChanged,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: _buildBody()),
            ],
          ),
        ),
      ),
      ),
    );
  }

  /// 707：历史芯片——主体填入并搜索，× 单条删除（不触发搜索）。
  Widget _historyChip(String term) {
    return Container(
      key: ValueKey('searchHistory_$term'),
      decoration: BoxDecoration(
        color: HimiColors.of(context).inputFill,
        borderRadius: BorderRadius.circular(UiTokens.radiusMd),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () {
              _controller.text = term;
              _liveQuery.value = term;
              setState(() {
                _hasInput = true;
                _debouncedQuery = term;
                _startSearch(term);
              });
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Text(
                term,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: HimiText.primary(context),
                  fontSize: 12,
                ),
              ),
            ),
          ),
          InkWell(
            key: ValueKey('searchHistoryRemove_$term'),
            onTap: () async {
              await _history.remove(term);
              if (mounted) setState(() {});
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 10, 8),
              child: Icon(Icons.close, size: 14, color: HimiText.t62(context)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (!_hasInput) {
      // 707：空态 = 搜索历史芯片网格（无历史时保留原提示）。
      final history = _history.entries;
      if (history.isEmpty) {
        return Center(
          child: Text('输入关键词，搜索所有服务器',
              style: TextStyle(color: HimiText.secondary(context))),
        );
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Row(
            children: [
              Text(
                '搜索历史',
                style: TextStyle(
                  color: HimiText.primary(context),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              TextButton(
                key: const ValueKey('searchHistoryClearAll'),
                onPressed: () async {
                  await _history.clear();
                  if (mounted) setState(() {});
                },
                child: Text('全部清空',
                    style: TextStyle(color: HimiText.t62(context), fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final term in history)
                _historyChip(term),
            ],
          ),
        ],
      );
    }
    final results = _results;
    if (results == null) {
      // 687：骨架屏
      return const SkeletonPosterGrid(rows: 3);
    }
    if (results.isEmpty) {
      return _loading
          ? const SkeletonPosterGrid(rows: 3)
          : Center(
              child: Text('未找到结果', style: TextStyle(color: HimiText.secondary(context))),
            );
    }

    // 按服务器分组（保持服务端返回顺序，去重）
    final servers = <EmbyServerConfig>[];
    for (final r in results) {
      if (!servers.any((s) => s.id == r.server.id)) servers.add(r.server);
    }
    // 选中服务器在新结果中消失（换词后无结果）→ 回落全部
    final selectedId = servers.any((s) => s.id == _selectedServerId)
        ? _selectedServerId
        : null;
    final shown = selectedId == null
        ? results
        : results.where((r) => r.server.id == selectedId).toList();

    return Column(
      children: [
        // 换词/增量搜索中：保留上一批结果，仅顶部细进度条示意
        if (_loading)
          const LinearProgressIndicator(
            key: Key('searchProgressLine'),
            minHeight: 2,
          ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: 116, child: _buildServerRail(servers, selectedId)),
              // 700（补充 #4）：筛选/结果切换微动效——淡入 + 轻微上移，
              // 消除「闪变」（按当前结果集 key 触发过渡）。
              Expanded(
                child: AnimatedSwitcher(
                  duration: Motion.of(context, const Duration(milliseconds: 220)),
                  switchInCurve: MotionCurve.soft,
                  switchOutCurve: MotionCurve.soft,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.04),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey('${selectedId}_${shown.length}'),
                    child: _buildGrid(shown),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 左栏：全部 + 各服务器筛选片。
  Widget _buildServerRail(
    List<EmbyServerConfig> servers,
    String? selectedId,
  ) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 8, 0, 16),
      children: [
        _ServerChip(
          key: const ValueKey('serverChip_all'),
          label: '全部',
          selected: selectedId == null,
          onTap: () => setState(() => _selectedServerId = null),
        ),
        for (final s in servers)
          _ServerChip(
            key: ValueKey('serverChip_${s.id}'),
            label: s.serverName,
            selected: selectedId == s.id,
            onTap: () => setState(() => _selectedServerId = s.id),
          ),
      ],
    );
  }

  /// 右栏：海报网格（列数随可用宽度 2~6）。
  Widget _buildGrid(List<GlobalSearchResult> results) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 与 GridView 水平 padding（8 + 12）一致，保证列宽精确不溢出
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
          itemCount: results.length,
          itemBuilder: (context, index) {
            final r = results[index];
            // 820：搜索结果也走错峰入场（此前瞬间铺满、与分类页节奏不一致）。
            return StaggerReveal(
              index: index,
              itemKey: '${r.item.id}_${r.server.id}',
              child: PosterCard(
              key: ValueKey('posterCard_${r.item.id}_${r.server.id}'),
              // 773（A）：Hero 标签统一 [posterHeroTag]（详情落点配对）。
              // 旧「来源后缀防同页冲突」退役——同帧重复由 PosterHero 去重
              // 兜底（后者降级不参与飞行，不崩）。
              heroTag: posterHeroTag(r.item.id),
              item: r.item,
              width: cellWidth,
              serverBadge: r.server.serverName,
              // 721：跨服务器图片必须用**来源服务器**鉴权。
              accessToken: r.server.accessToken,
              userAgent: r.server.userAgent,
              onTap: () => _openDetail(r),
              ),
            );
          },
        );
      },
    );
  }
}

/// 左栏服务器筛选片：选中 accent 实底，未选中半透明玻璃。
class _ServerChip extends StatelessWidget {
  const _ServerChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF6366F1);
    final hc = HimiColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TvFocusable(
        radius: 12,
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
          decoration: BoxDecoration(
            color: selected ? accent : hc.inputFill,
            borderRadius: BorderRadius.circular(UiTokens.radiusMd),
            border: Border.all(
              color: selected ? accent : hc.border,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected
                  ? Theme.of(context).colorScheme.onPrimary
                  : HimiText.primary(context),
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
