import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/providers/palette_provider.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/models/emby_playback_settings.dart';
import 'package:himi_syncwatch/models/hero_rating.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/models/version_preference.dart';
import 'package:himi_syncwatch/services/playback_rules.dart';
import 'package:himi_syncwatch/services/server_error_text.dart';
import 'package:himi_syncwatch/services/player/mpv_session_platform.dart';
import 'package:himi_syncwatch/services/track_migration.dart';
import 'package:himi_syncwatch/utils/emby_image_url.dart';
import 'package:himi_syncwatch/widgets/tv/tv_exclude_editable.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/widgets/home_hero_carousel.dart';
import 'package:himi_syncwatch/screens/shell/main_shell.dart';
import 'package:himi_syncwatch/screens/detail/desktop_select_box.dart';
import 'package:himi_syncwatch/widgets/dots_ellipsis_text.dart';
import 'package:himi_syncwatch/widgets/ratings_badge_row.dart';
import 'package:himi_syncwatch/providers/agora_provider.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/favorites_provider.dart';
import 'package:himi_syncwatch/providers/hero_ratings_provider.dart';
import 'package:himi_syncwatch/providers/media_state_override_provider.dart';
import 'package:himi_syncwatch/providers/native_player_provider.dart';
import 'package:himi_syncwatch/providers/playback_report_provider.dart';
import 'package:himi_syncwatch/providers/playback_settings_provider.dart';
import 'package:himi_syncwatch/providers/room_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/track_provider.dart';
import 'package:himi_syncwatch/providers/trakt_provider.dart';
import 'package:himi_syncwatch/screens/detail/episode_action_dialog.dart';
import 'package:himi_syncwatch/screens/detail/episode_number_picker.dart';
import 'package:himi_syncwatch/screens/detail/media_details_section.dart';
import 'package:himi_syncwatch/screens/detail/series_sections.dart';
import 'package:himi_syncwatch/screens/detail/track_selectors.dart';
import 'package:himi_syncwatch/screens/detail/tmdb_server_sources_section.dart';
import 'package:himi_syncwatch/screens/detail/version_row_nav.dart';
import 'package:himi_syncwatch/widgets/sheet_bottom_safe_area.dart';
import 'package:himi_syncwatch/utils/room_code.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';
import 'package:himi_syncwatch/widgets/poster_hero.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:himi_syncwatch/widgets/app_toast.dart';
import 'package:himi_syncwatch/widgets/tv/tv_option_dialog.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/skeleton.dart';
import '../../core/ui_tokens.dart';
import 'package:himi_syncwatch/widgets/stagger_reveal.dart';

class DetailScreen extends ConsumerStatefulWidget {
  final String itemId;
  final bool roomMode;
  final String? roomCode;

  /// 来源服务器本地配置 id（跨服务器详情）；null = 当前激活服务器。
  final String? serverId;

  /// 外部指定的定位集 id（继续观看/收藏的集条目跳转时传入）。
  /// 非空时优先于 defaultEpisodeTarget 的自动锁定。
  final String? focusEpisodeId;

  /// TMDB 聚合模式：显示跨服务器资源栏。
  final bool aggregate;

  /// 803：入口卡片带过来的条目——**首帧即渲染**详情（hero/标题/元信息），
  /// 让「卡片放大铺满 + 渐隐揭示」时背后不是骨架屏而是真详情；完整数据
  /// （集/季/相似/收藏态）随后异步到达并无缝替换。
  final MediaItem? initialItem;

  const DetailScreen({
    super.key,
    required this.itemId,
    this.roomMode = false,
    this.roomCode,
    this.serverId,
    this.focusEpisodeId,
    this.aggregate = false,
    this.initialItem,
  });

  @override
  ConsumerState<DetailScreen> createState() => _DetailScreenState();


  /// 集横卡默认锁定目标（按服务器阈值）：
  /// 1. 有「可续播」的集（未看完且有进度）→ 取 `(季, 集)` 最大者（当前集）；
  /// 2. 否则取「最后已看完的集」，锁定其后第一个未看完的集（下一未观看集）；
  /// 3. 都没有返回 null（调用方维持首季首集）。
  @visibleForTesting
  static MediaItem? defaultEpisodeTarget(
    List<MediaItem> episodes, [
    EmbyPlaybackSettings settings = EmbyPlaybackSettings.fallback,
  ]) {
    if (episodes.isEmpty) return null;
    MediaItem? pickMax(Iterable<MediaItem> candidates) {
      MediaItem? best;
      for (final e in candidates) {
        if (best == null || _episodeOrder(e) > _episodeOrder(best)) best = e;
      }
      return best;
    }

    final resume = pickMax(
      episodes.where((e) => PlaybackRules.isResumable(e, settings)),
    );
    if (resume != null) return resume;

    final lastWatched = pickMax(
      episodes.where((e) => PlaybackRules.isFinished(e, settings)),
    );
    if (lastWatched == null) return null;

    final lastOrder = _episodeOrder(lastWatched);
    MediaItem? next;
    for (final e in episodes) {
      if (_episodeOrder(e) <= lastOrder) continue;
      if (PlaybackRules.isFinished(e, settings)) continue;
      if (next == null || _episodeOrder(e) < _episodeOrder(next)) next = e;
    }
    return next ?? lastWatched;
  }

  /// 集排序键：季号在高位、集号在低位，便于取「最大集」。
  static int _episodeOrder(MediaItem e) =>
      ((e.parentIndexNumber ?? 0) << 16) | (e.indexNumber ?? 0);

  /// 顶部海报底部可读性压暗罩（761 hero 观感统一）：**单源常量**——与首页
  /// 轮播共用 [HomeHeroCarousel.scrimGradient]（文字区 ~45% 折中档，底边
  /// 归零防接缝台阶），防两页观感分家。
  @visibleForTesting
  static const LinearGradient heroScrimGradient =
      HomeHeroCarousel.scrimGradient;

  /// 轻微文字投影（v1.2.21）：压暗罩底边归零后，浅色海报上的白色片名/
  /// 信息行需兜底对比度。
  @visibleForTesting
  static const List<Shadow> heroTextShadows = [
    Shadow(color: Color(0xAA000000), blurRadius: 4),
  ];

  /// 是否动画：Emby 类型（Genres）含「动画」或「Animation」（忽略大小写）。
  @visibleForTesting
  static bool isAnimationGenres(List<String> genres) => genres.any(
        (g) => g == '动画' || g.toLowerCase() == 'animation',
      );
}

class _DetailScreenState extends ConsumerState<DetailScreen> {
  MediaItem? _item;
  List<MediaItem> _episodes = [];
  List<MediaItem> _similarItems = [];

  /// 649：原生播放器窗口已开着时，点播放只聚焦窗口，不再 push 播放页
  ///（否则会创建第二个原生窗口）。
  ///
  /// 返回 true 表示已处理（调用方应直接 return）。
  Future<bool> _focusNativePlayerIfActive() async {
    if (!ref.read(nativePlayerActiveProvider)) return false;
    await MpvSessionPlatform.focusHostWindow();
    return true;
  }

  /// 本条目所属媒体库的播放阈值（服务器同步；缺省 Emby 默认）。
  EmbyPlaybackSettings _playbackSettings = EmbyPlaybackSettings.fallback;

  /// 剧集的季列表（服务端 Seasons 优先，为空则从集分组合成，见 [_synthSeasons]）。
  List<MediaItem> _seasons = [];

  /// 当前选中季号（与选季下拉/季卡/剧集行联动）。
  int? _selectedSeason;

  /// 选集器选中的集 id（「开始播放」播这一集；切季时重置）。
  String? _selectedEpisodeId;

  /// 剧集正序/倒序（横卡行与选集网格共用）。
  bool _sortDescending = false;

  /// 版本选择器选中的媒体版本 id（null = 未选/默认）。
  /// 选中后字幕/音轨列表切换为该版本的轨，播放入口直接使用该版本。
  String? _selectedMediaSourceId;

  /// 每集的预选轨（key = 集 id）。按集隔离，多集分别设置互不覆盖；
  /// 播放该集时才写入全局 [pendingTrackSelectionProvider] 供播放器消费。
  final Map<String, TrackSelection> _episodeSelections = {};

  /// 每集选中的版本 source id（key = 集 id；null = 服务端默认版本）。
  final Map<String, String?> _episodeSourceIds = {};

  /// 700·③：集可用版本缓存（getItemSources 批量补齐；集行无 files）。
  final Map<String, List<MediaSource>> _episodeSources = {};

  /// 主条目收藏态（电影页=电影；电视剧页=整部剧）。
  bool _isFavorite = false;

  /// 已收藏的集 id 集合（剧集页横卡爱心的乐观态）。
  final Set<String> _favoriteEpisodeIds = {};

  /// 主条目已观看态（电影页=电影；电视剧页=整部剧）。
  bool _isWatched = false;

  /// 已观看的集 id 集合（剧集页横卡对勾的乐观态）。
  final Set<String> _watchedEpisodeIds = {};

  /// 播放进度本地覆盖（标记已观看后置 0，隐藏「继续/从头播放」）。
  int? _resumeMsOverride;

  /// 横卡行挂点与水平滚动控制器：选集后定位高亮卡。
  final _episodeRowKey = GlobalKey();
  final _episodeRowController = ScrollController();

  /// 操作行（开始播放/建房）挂点：选集后垂直滚动的锚，保证按钮可见。
  final _actionRowKey = GlobalKey();

  /// 687：详情页 Hero 落点相关状态。

  bool _isLoading = true;
  String? _error;

  /// 海报内简介浮层开合（v1.1.83：简介默认隐藏，海报上「简介」控件展开，
  /// 正文区原简介块移除——简介只此一份）。
  bool _overviewVisible = false;

  /// 浮层收起按钮焦点：打开后焦点移入浮层（原控件被浮层遮盖），
  /// 关闭随节点销毁由焦点系统回落。
  final _overviewCloseNode = FocusNode(debugLabel: 'overviewClose');

  /// 「可用版本」行 TV ↑/↓ 确定性导航（见 [VersionRowNav]）。
  final _versionRowNav = VersionRowNav();

  @override
  void initState() {
    super.initState();
    // 803：入口卡片带来的条目 → 首帧就有内容（不等网络）。
    final initial = widget.initialItem;
    if (initial != null) {
      _item = initial;
      _isLoading = false;
    }
    _loadDetails();
  }

  @override
  void dispose() {
    _episodeRowController.dispose();
    _overviewCloseNode.dispose();
    _versionRowNav.dispose();
    super.dispose();
  }

  /// 开关简介浮层；打开后 postFrame 把焦点移入浮层收起按钮（TV 遥控器
  /// 可控；手机端 requestFocus 无副作用）。
  void _toggleOverview() {
    setState(() => _overviewVisible = !_overviewVisible);
    if (!_overviewVisible) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _overviewVisible) _overviewCloseNode.requestFocus();
    });
  }

  /// 跨服务器路由透传参数
  String get _serverQuery => widget.serverId != null
      ? '&server=${Uri.encodeComponent(widget.serverId!)}'
      : '';

  /// 解析条目所属媒体库的播放阈值（会话内缓存；失败回退全局/默认）。
  Future<EmbyPlaybackSettings> _resolvePlaybackSettings(MediaItem item) async {
    try {
      return await ref.read(itemPlaybackSettingsProvider((
        serverId: widget.serverId,
        id: item.id,
        parentId: item.parentId,
      )).future);
    } catch (_) {
      return EmbyPlaybackSettings.fallback;
    }
  }

  /// [silent]：静默刷新（从播放器返回时用）——不显示 loading、失败不报错，
  /// 仅替换条目/集/季与收藏/已观看/续播状态。
  Future<void> _loadDetails({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }

    try {
      final embyService = ref.read(mediaServerForProvider(widget.serverId));
      final item = await embyService.getItemDetails(widget.itemId);
      // 818：await 期间页面可能已被 pop（用户快速返回）——此时 setState 会抛
      // `Null check operator used on a null value`（日志 FATAL 的根因）。
      if (!mounted) return;

      if (item != null) {
        _playbackSettings = await _resolvePlaybackSettings(item);
        if (!mounted) return;
        final futures = <Future>[];

        if (item.isSeries) {
          futures.add(
            embyService
                .getItems(
              parentId: widget.itemId,
              includeItemTypes: 'Episode',
              sortBy: 'ParentIndexNumber,IndexNumber',
              // AlternateMediaSources：Emby 4.9.x 起批量端点对非管理员
              // 每条只回 1 个 MediaSource，需显式请求该字段才返回全部版本
              fields:
                  'ImageTags,PrimaryImageAspectRatio,ProductionYear,Overview,Genres,MediaStreams,MediaSources,AlternateMediaSources,PremiereDate,UserData,Path',
            )
                .then((episodes) {
              _episodes = episodes;
            }),
          );
          futures.add(embyService.getSeasons(widget.itemId).then((seasons) {
            _seasons = seasons;
          }));
        }

        futures.add(
          embyService.getSimilarItems(widget.itemId).then((similar) {
            _similarItems = similar;
          }),
        );

        await Future.wait(futures);
        // 818：episodes/similar 回填后页面可能已销毁，后续 setState 前必须确认。
        if (!mounted) return;
      }

      MediaItem? autoLockTarget;
      if (item != null && item.isSeries) {
        // 700·③：多版本批量补齐（后台，不阻塞首屏；版本 UI 就绪后自动补显）。
        unawaited(_enrichEpisodeSources());
        // 服务端季列表为空时按集分组兜底，保证分季 UI 永远可用
        if (_seasons.isEmpty) _seasons = _synthSeasons(_episodes);
        // 外部指定的定位集优先（继续观看/收藏的集条目跳转）；
        // 否则默认锁定到「有进度优先、其次已观看」的最大集
        final focusId = widget.focusEpisodeId;
        if (focusId != null) {
          autoLockTarget = _episodes.where((e) => e.id == focusId).firstOrNull;
        }
        autoLockTarget ??=
            DetailScreen.defaultEpisodeTarget(_episodes, _playbackSettings);
        if (autoLockTarget != null) {
          _selectedSeason = autoLockTarget.parentIndexNumber ?? 0;
          _selectedEpisodeId = autoLockTarget.id;
        } else {
          _selectedSeason = _seasons.isEmpty
              ? null
              : SeriesSections.seasonNumber(_seasons.first, 0);
        }
      }

      final wasOfferResume = _offerResume;
      setState(() {
        _item = item;
        _isFavorite = item?.isFavorite ?? false;
        _favoriteEpisodeIds
          ..clear()
          ..addAll(_episodes.where((e) => e.isFavorite).map((e) => e.id));
        _isWatched = item?.isWatched ?? false;
        _watchedEpisodeIds
          ..clear()
          ..addAll(_episodes.where((e) => e.isWatched).map((e) => e.id));
        _resumeMsOverride = null;
        _isLoading = false;
      });
      // 横卡默认水平滚动锁定到目标集（等本帧布局完成后再滚）
      if (autoLockTarget != null) _scheduleEpisodeRowLock(autoLockTarget);
      // 继续播放按钮状态（默认 ↔ 继续）发生变化 → 立即刷新首页「继续观看」栏
      if (_offerResume != wasOfferResume) {
        ref.read(resumeRevisionProvider.notifier).state++;
      }
    } catch (e) {
      if (silent) return; // 静默刷新失败：保留原内容，不弹错误页
      // 818：异常可能发生在页面销毁之后（或 setState 本身抛），再 setState 会
      // 二次崩成 FATAL——先查 mounted。
      if (!mounted) return;
      setState(() {
        _error = serverErrorText(e);
        _isLoading = false;
      });
    }
  }

  /// 详情页操作成功后写入跨页乐观覆盖，保证首页/分类等快照列表的
  /// 长按弹窗重新打开时显示最新收藏/已看状态。
  void _applyMediaStateOverride({
    required String itemId,
    bool? favorite,
    bool? watched,
  }) {
    final notifier = ref.read(mediaStateOverrideProvider.notifier);
    if (favorite != null) notifier.setFavorite(itemId, favorite);
    if (watched != null) notifier.setWatched(itemId, watched);
  }

  /// 收藏 / 取消收藏主条目（电影=电影；电视剧=整部剧）。乐观更新，
  /// 失败回滚并提示；成功 bump 收藏修订号让收藏页重取。
  Future<void> _toggleFavorite() async {
    final item = _item;
    if (item == null) return;
    final next = !_isFavorite;
    setState(() => _isFavorite = next);
    final ok = await ref
        .read(mediaServerForProvider(widget.serverId))
        .setFavorite(item.id, next);
    if (!mounted) return;
    if (!ok) {
      setState(() => _isFavorite = !next);
      showAppToast(context, '收藏操作失败，请检查网络');
      return;
    }
    _applyMediaStateOverride(itemId: item.id, favorite: next);
    ref.read(favoritesRevisionProvider.notifier).state++;
  }

  /// 收藏 / 取消收藏某一集（剧集页横卡爱心/操作面板）。乐观更新，
  /// 失败回滚+提示；返回是否成功（操作面板据此回滚本地状态）。
  Future<bool> _toggleEpisodeFavorite(String episodeId) async {
    final next = !_favoriteEpisodeIds.contains(episodeId);
    setState(() {
      if (next) {
        _favoriteEpisodeIds.add(episodeId);
      } else {
        _favoriteEpisodeIds.remove(episodeId);
      }
    });
    final ok = await ref
        .read(mediaServerForProvider(widget.serverId))
        .setFavorite(episodeId, next);
    if (!mounted) return false;
    if (!ok) {
      setState(() {
        if (next) {
          _favoriteEpisodeIds.remove(episodeId);
        } else {
          _favoriteEpisodeIds.add(episodeId);
        }
      });
      showAppToast(context, '收藏操作失败，请检查网络');
      return false;
    }
    _applyMediaStateOverride(itemId: episodeId, favorite: next);
    ref.read(favoritesRevisionProvider.notifier).state++;
    return true;
  }

  /// 标记 / 取消已观看主条目（电影=电影；电视剧=整部剧）。电视剧标记时
  /// 乐观地把该剧所有集的对勾一并置为已看/未看（Emby 会级联），失败整体回滚。
  Future<void> _toggleWatched() async {
    final item = _item;
    if (item == null) return;
    final next = !_isWatched;
    final prevEpisodes = Set<String>.from(_watchedEpisodeIds);
    final prevResume = _resumeMsOverride;
    setState(() {
      _isWatched = next;
      // 标记已观看/取消后清除本地续播进度 → 播放控件恢复原形态、隐藏「从头播放」
      _resumeMsOverride = 0;
      if (item.isSeries) {
        if (next) {
          _watchedEpisodeIds.addAll(_episodes.map((e) => e.id));
        } else {
          _watchedEpisodeIds.clear();
        }
      }
    });
    final ok = await ref
        .read(mediaServerForProvider(widget.serverId))
        .setWatched(item.id, next);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _isWatched = !next;
        _resumeMsOverride = prevResume;
        _watchedEpisodeIds
          ..clear()
          ..addAll(prevEpisodes);
      });
      showAppToast(context, '标记已观看失败，请检查网络');
      return;
    }
    _applyMediaStateOverride(itemId: item.id, watched: next);
    if (item.isSeries) {
      for (final episode in _episodes) {
        _applyMediaStateOverride(itemId: episode.id, watched: next);
      }
    }
    // 标记已观看会清除服务器续播位置 → 即时刷新首页「继续观看」栏
    ref.read(resumeRevisionProvider.notifier).state++;
    if (!next) return;
    final trakt = ref.read(traktProvider.notifier);
    if (item.isMovie) {
      unawaited(trakt.reportWatched(
        serverConfigId: widget.serverId ?? '',
        itemId: item.id,
      ));
    } else if (item.isSeries) {
      unawaited(trakt.reportSeriesHistory(
        serverConfigId: widget.serverId ?? '',
        series: item,
        episodes: _episodes,
        watched: true,
      ));
    }
  }

  /// 标记 / 取消某一集已观看（剧集页横卡对勾/操作面板）。乐观更新，
  /// 失败回滚+提示；返回是否成功（操作面板据此回滚本地状态）。
  Future<bool> _toggleEpisodeWatched(String episodeId) async {
    final next = !_watchedEpisodeIds.contains(episodeId);
    setState(() {
      if (next) {
        _watchedEpisodeIds.add(episodeId);
      } else {
        _watchedEpisodeIds.remove(episodeId);
      }
    });
    final ok = await ref
        .read(mediaServerForProvider(widget.serverId))
        .setWatched(episodeId, next);
    if (!mounted) return false;
    if (!ok) {
      setState(() {
        if (next) {
          _watchedEpisodeIds.remove(episodeId);
        } else {
          _watchedEpisodeIds.add(episodeId);
        }
      });
      showAppToast(context, '标记已观看失败，请检查网络');
      return false;
    }
    _applyMediaStateOverride(itemId: episodeId, watched: next);
    // 标记该集已观看清除其续播位置 → 即时刷新首页「继续观看」栏
    ref.read(resumeRevisionProvider.notifier).state++;
    if (next) {
      unawaited(ref.read(traktProvider.notifier).reportWatched(
            serverConfigId: widget.serverId ?? '',
            itemId: episodeId,
          ));
    }
    return true;
  }

  /// 服务端季列表为空时的兜底：按集的 `parentIndexNumber` 分组合成季
  /// （无季海报，`childCount` = 组内集数），保证分季 UI 始终可用。
  List<MediaItem> _synthSeasons(List<MediaItem> episodes) {
    final numbers =
        episodes.map((e) => e.parentIndexNumber ?? 0).toSet().toList()..sort();
    return [
      for (final n in numbers)
        MediaItem(
          id: 'season_$n',
          name: '第$n季',
          type: 'Season',
          indexNumber: n,
          childCount:
              episodes.where((e) => (e.parentIndexNumber ?? 0) == n).length,
        ),
    ];
  }

  /// 点击剧集卡：仅设为选中集（图片描边高亮），不进播放器。
  /// 播放统一走「开始播放」→ [_playEpisode]。
  void _selectEpisode(MediaItem ep) {
    if (_selectedEpisodeId != ep.id) {
      setState(() => _selectedEpisodeId = ep.id);
    }
  }

  /// TV 剧集横卡 OK：打开三项操作面板（播放/收藏/已观看），
  /// 不再直接进播放器。面板切换收藏/已观看后保持打开并更新文案。
  Future<void> _openEpisodeActions(MediaItem ep) async {
    if (!mounted) return;
    if (_selectedEpisodeId != ep.id) {
      setState(() => _selectedEpisodeId = ep.id);
    }
    final resume = !_watchedEpisodeIds.contains(ep.id) &&
        PlaybackRules.isResumable(ep, _playbackSettings);
    await showEpisodeActionDialog(
      context: context,
      episodeId: ep.id,
      title: '第${ep.indexNumber ?? 0}集 ${ep.name}',
      resume: resume,
      favorited: _favoriteEpisodeIds.contains(ep.id),
      watched: _watchedEpisodeIds.contains(ep.id),
      onToggleFavorite: () => _toggleEpisodeFavorite(ep.id),
      onToggleWatched: () => _toggleEpisodeWatched(ep.id),
      onPlay: (resume) => unawaited(_playEpisode(ep, resume: resume)),
    );
  }

  /// 从指定集开播：整部序列化进 [pendingRoomEpisodesProvider] 后跳播放器。
  /// [resume] 为真且该集有进度时携带 `startMs` 续播；否则从头播放并乐观清
  /// 本地续播态。返回详情页后静默刷新，读取最新进度/已观看。
  /// 698 N72：Qt 双窗口单人态「同资源播放中」判定——同资源详情按钮禁用。
  bool get _qtPlayingThis {
    final qt = MpvSessionPlatform.activeQtAdapter;
    if (qt == null || !qt.isAlive) return false;
    final playingId = ref.read(currentPlayingItemIdProvider);
    return playingId != null && playingId == _item?.id;
  }

  /// 698 N77：构建期**响应式**版本——用 [ref.watch] 订阅，播放中资源
  /// 变化时详情页重建，「播放/建房」按钮实时变灰/恢复。
  bool get _qtPlayingThisWatch {
    final qt = MpvSessionPlatform.activeQtAdapter;
    if (qt == null || !qt.isAlive) return false;
    final playingId = ref.watch(currentPlayingItemIdProvider);
    return playingId != null && playingId == _item?.id;
  }

  Future<void> _playEpisode(MediaItem ep, {bool resume = false}) async {
    // 698 N72：Qt 双窗口单人——同资源播放中禁用（异资源正常换源播放）。
    if (_qtPlayingThis) {
      if (mounted) {
        showAppToast(context, '该资源正在播放中（可在播放窗控制）');
      }
      return;
    }
    // 该集的预选轨写入全局槽（播放器 _autoSelectDefaultTracks 消费一次）；
    // 无选择时显式置 null，防止残留上一次的电影/他集预选
    final selection = _episodeSelections[ep.id];
    ref.read(pendingTrackSelectionProvider.notifier).state =
        (selection != null && !selection.isEmpty) ? selection : null;
    final episodesJson = _episodes
        .map((e) => {
              'id': e.id,
              'name': e.name,
              'season': e.parentIndexNumber ?? 0,
              'number': e.indexNumber ?? 0,
              'poster': e.posterUrl ?? '',
              'seriesName': _item!.name,
              if (widget.serverId != null) 'serverId': widget.serverId,
            })
        .toList();
    ref.read(pendingRoomEpisodesProvider.notifier).state = episodesJson;
    if (!mounted) return;
    if (!resume) {
      final wasWatched = _watchedEpisodeIds.contains(ep.id);
      setState(() => _resumeMsOverride = 0);
      _hideResumeOptimistically(ep.id);
      // 已观看的集重播 → 乐观复位未观看 + 服务器取消，重回续播列表
      _unwatchTargetOptimistically(ep.id, isSeries: true);
      unawaited(_clearPlaybackPosition(ep.id));
      unawaited(ref.read(traktProvider.notifier).resetItemProgress(
            serverConfigId: widget.serverId ?? '',
            itemId: ep.id,
            removeWatched: wasWatched,
          ));
    }
    final query = StringBuffer('isHost=true$_serverQuery');
    // 多版本：播可用版本栏当前生效版本（未选则偏好最高）；单版本不下发
    final sourceId = _epHasVersions(ep)
        ? _episodeEffectiveSourceId(ep)
        : _episodeSourceIds[ep.id];
    if (sourceId != null) {
      query.write('&mediaSourceId=$sourceId');
    }
    final logo = !widget.roomMode ? _item?.logoUrl : null;
    if (logo != null) {
      query.write('&logo=${Uri.encodeComponent(logo)}');
    }
    if (resume && ep.playbackPositionMs > 0) {
      query.write('&startMs=${ep.playbackPositionMs}');
    }
    // 弹幕错源排除线索：类型 + 剧集年份（同名不同版本/年份区分用）
    query.write('&kind=series');
    final seriesYear = _item?.year;
    if (seriesYear != null && seriesYear.isNotEmpty) {
      query.write('&year=$seriesYear');
    }
    query.write(
        '&anim=${DetailScreen.isAnimationGenres(_item?.genres ?? const []) ? 1 : 0}');
    // 649：原生播放器已开着 → 只聚焦窗口，不重复 push（否则开第二个窗口）。
    if (await _focusNativePlayerIfActive()) return;
    if (!mounted) return;
    await context.push('/player/${ep.id}?$query');
    if (mounted) {
      _clearResumeHidden(ep.id);
      await _loadDetails(silent: true);
    }
  }

  Future<void> _clearPlaybackPosition(String itemId) async {
    final svc = ref.read(mediaServerForProvider(widget.serverId));
    try {
      final ok = await svc
          .clearPlaybackPosition(itemId)
          .timeout(const Duration(seconds: 2), onTimeout: () => false);
      if (!ok) {
        debugPrint('详情页: 清除续播进度失败 $itemId');
      }
    } catch (error) {
      debugPrint('详情页: 清除续播进度异常 $itemId: $error');
    }
  }

  /// 点「重播」：立即把该条加入首页「继续观看」乐观隐藏集合 + bump 修订号
  /// → 首页即时移除该条（不等服务器上报）。
  void _hideResumeOptimistically(String id) {
    final notifier = ref.read(resumeOptimisticHiddenProvider.notifier);
    if (!notifier.state.contains(id)) {
      notifier.state = {...notifier.state, id};
    }
    ref.read(resumeRevisionProvider.notifier).state++;
  }

  /// 从头播放「已观看」目标：乐观复位为未观看并调用服务器取消 `Played`，
  /// 使该条重新进入 Emby 续播列表（随后进度上报成功即回填首页栏）。
  /// 电影=主条目 [isSeries]=false；电视剧=该集 [isSeries]=true。
  void _unwatchTargetOptimistically(String targetId, {required bool isSeries}) {
    if (isSeries) {
      if (!_watchedEpisodeIds.contains(targetId)) return;
      setState(() => _watchedEpisodeIds.remove(targetId));
    } else {
      if (!_isWatched) return;
      setState(() => _isWatched = false);
    }
    unawaited(
      ref
          .read(mediaServerForProvider(widget.serverId))
          .setWatched(targetId, false),
    );
  }

  /// 从播放器返回/上报成功：解除乐观隐藏，交回服务器真相驱动显示。
  void _clearResumeHidden(String id) {
    final notifier = ref.read(resumeOptimisticHiddenProvider.notifier);
    if (notifier.state.contains(id)) {
      notifier.state = {...notifier.state}..remove(id);
    }
    ref.read(resumeRevisionProvider.notifier).state++;
  }

  /// 当前选中季的集（按集号正序）。
  List<MediaItem> _seasonEpisodesOf(int? season) => _episodes
      .where((e) => (e.parentIndexNumber ?? 0) == (season ?? 0))
      .toList()
    ..sort((a, b) => (a.indexNumber ?? 0).compareTo(b.indexNumber ?? 0));

  /// 当前选中版本的 MediaSource（未选或已失效返回 null）。
  ///
  /// 语义是「**显式**选中」——多版本两步流程与建房的 gating 依赖它：为
  /// null 即视为"还没选"，需要再弹一次版本选择器。展示用请走
  /// [_effectiveSource]。
  MediaSource? _selectedSource(MediaItem item) {
    final id = _selectedMediaSourceId;
    if (id == null) return null;
    for (final s in item.mediaSources) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// 展示用生效版本：显式选中 → 否则版本偏好最高。
  ///
  /// 底部媒体信息、视频/音频流列表、顶部附加信息徽章、字幕/音轨选择器
  /// 都取它——否则会出现「可用版本高亮 4K 版、信息区却是 1080p 版」的
  /// 错位（v1.1.233：未选版本时详情页信息也跟随偏好最高版本）。
  MediaSource? _effectiveSource(MediaItem item) =>
      _selectedSource(item) ??
      preferredSource(item.mediaSources, _versionPreferenceOrder);

  /// 底部媒体信息区块的选中版本：电影 = 主条目生效源；剧集 = 目标集生效源。
  MediaSource? _detailsSelectedSource(MediaItem item) {
    if (!item.isSeries) return _effectiveSource(item);
    final ep = _targetEpisode();
    return ep == null ? null : _episodeEffectiveSource(ep);
  }

  /// 当前生效的字幕流：生效版本 → 该版本的轨；否则回退顶层流（默认行为）。
  List<MediaStream> _currentSubtitleStreams() {
    final item = _item;
    if (item == null) return const [];
    final source = _effectiveSource(item);
    if (source != null) return source.subtitleStreams;
    return item.mediaStreams.where((s) => s.type == 'Subtitle').toList();
  }

  /// 当前生效的音轨流（同上）。
  List<MediaStream> _currentAudioStreams() {
    final item = _item;
    if (item == null) return const [];
    final source = _effectiveSource(item);
    if (source != null) return source.audioStreams;
    return item.mediaStreams.where((s) => s.type == 'Audio').toList();
  }

  // ---- 每集（方案 A）：选择器绑到选中集 ----

  /// 目标集（选择器与播放入口绑它）：选中集 → 当前季第一集（与
  /// [_startPlaySeries] 的回退一致）；非剧集或无集时 null。
  MediaItem? _targetEpisode() {
    if (_item?.isSeries != true || _episodes.isEmpty) return null;
    final selected = _selectedEpisodeId;
    if (selected != null) {
      for (final e in _episodes) {
        if (e.id == selected) return e;
      }
    }
    final seasonEpisodes = _seasonEpisodesOf(_selectedSeason);
    if (seasonEpisodes.isNotEmpty) return seasonEpisodes.first;
    return _episodes.first;
  }

  /// 续播目标：电影=主条目；电视剧=当前选中集（播放按钮播的就是它）。
  MediaItem? get _resumeItem =>
      _item == null ? null : (_item!.isSeries ? _targetEpisode() : _item);

  int get _resumeMs =>
      _resumeMsOverride ?? _resumeItem?.playbackPositionMs ?? 0;

  double get _resumePct {
    final item = _resumeItem;
    if (item == null) return 0;
    return PlaybackRules.resumePercentage(item).clamp(0.0, 100.0);
  }

  /// 播放目标是否已观看：电影=主条目；电视剧=当前选中集（播放按钮播的就是它）。
  bool get _targetWatched {
    final item = _item;
    if (item == null) return false;
    if (!item.isSeries) return _isWatched;
    final target = _targetEpisode();
    return target != null && _watchedEpisodeIds.contains(target.id);
  }

  /// 是否展示「继续」形态：目标有进度、未标记已观看，且按服务器阈值可续播。
  bool get _offerResume {
    if (_resumeMs <= 0 || _targetWatched) return false;
    final target = _resumeItem;
    if (target == null) return false;
    return PlaybackRules.isResumable(target, _playbackSettings);
  }

  /// `mm:ss` / `h:mm:ss`。
  String _formatPosition(int ms) {
    final total = (ms / 1000).floor();
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  /// 目标集选中版本的 MediaSource；未选或已失效回退 null。
  MediaSource? _episodeSelectedSource(MediaItem ep) {
    final sourceId = _episodeSourceIds[ep.id];
    if (sourceId != null) {
      for (final s in _sourcesOf(ep)) {
        if (s.id == sourceId) return s;
      }
    }
    return null;
  }

  /// 目标集展示用生效版本：显式选中 → 否则版本偏好最高（见 [_effectiveSource]）。
  MediaSource? _episodeEffectiveSource(MediaItem ep) =>
      _episodeSelectedSource(ep) ??
      preferredSource(_sourcesOf(ep), _versionPreferenceOrder);

  /// 700·③：集可用版本——集行（season/episode/list）无 files → `ep.mediaSources`
  /// 恒空，版本 UI 全靠 [_episodeSources]（getItemSources 批量补齐）。
  List<MediaSource> _sourcesOf(MediaItem ep) =>
      ep.mediaSources.isNotEmpty
          ? ep.mediaSources
          : (_episodeSources[ep.id] ?? const []);

  /// 集是否多版本（版本标签/播放 sourceId 下发条件）。
  bool _epHasVersions(MediaItem ep) => _sourcesOf(ep).length > 1;

  /// 700·③：剧集多版本批量补齐（限流 4 并发、失败静默、逐集一次）。
  /// 选集面板版本单选 / 横卡版本标签 / 播放 mediaSourceId 依赖它。
  Future<void> _enrichEpisodeSources() async {
    final service = ref.read(mediaServerForProvider(widget.serverId));
    const limit = 4;
    var next = 0;
    Future<void> worker() async {
      while (next < _episodes.length) {
        final i = next++;
        final ep = _episodes[i];
        if (ep.mediaSources.isNotEmpty ||
            _episodeSources.containsKey(ep.id)) {
          continue;
        }
        try {
          final sources = await service.getItemSources(ep.id);
          if (!mounted || sources.isEmpty) continue;
          setState(() {
            _episodeSources[ep.id] = sources;
          });
        } catch (_) {}
      }
    }

    await Future.wait([for (var k = 0; k < limit; k++) worker()]);
  }

  /// 目标集选中版本的字幕流；未选版本回退该集顶层流。
  List<MediaStream> _episodeSubtitleStreams(MediaItem ep) {
    final source = _episodeEffectiveSource(ep);
    if (source != null) return source.subtitleStreams;
    return ep.mediaStreams.where((s) => s.type == 'Subtitle').toList();
  }

  /// 目标集选中版本的音轨流（同上）。
  List<MediaStream> _episodeAudioStreams(MediaItem ep) {
    final source = _episodeEffectiveSource(ep);
    if (source != null) return source.audioStreams;
    return ep.mediaStreams.where((s) => s.type == 'Audio').toList();
  }

  /// 版本偏好顺序（设置页可调）。
  List<VersionPreference> get _versionPreferenceOrder =>
      ref.read(settingsProvider).versionPreferenceOrder;

  /// 多版本按偏好排序（高优先级在前）。
  List<MediaSource> _sortedSources(List<MediaSource> sources) =>
      sortSourcesByPreference(sources, _versionPreferenceOrder);

  /// 目标集当前生效版本 id：显式选中 → 否则偏好最高。
  String? _episodeEffectiveSourceId(MediaItem ep) =>
      _episodeEffectiveSource(ep)?.id;

  /// 切换目标集的版本（「可用版本」栏点击/焦点）：写该集选中版本，
  /// 预选轨按语言迁移到新版本（匹配不到则清空该轨预选）。
  void _onEpisodeVersionSelected(MediaItem ep, MediaSource source) {
    // setState 前取切换前的流，供语言迁移比对
    final oldSelection = _episodeSelections[ep.id];
    final oldAudio = _episodeAudioStreams(ep);
    final oldSubtitle = _episodeSubtitleStreams(ep);
    setState(() {
      _episodeSourceIds[ep.id] = source.id;
      if (oldSelection != null && !oldSelection.isEmpty) {
        final migrated = migrateTrackSelection(
          oldSelection,
          oldAudio: oldAudio,
          newAudio: source.audioStreams,
          oldSubtitle: oldSubtitle,
          newSubtitle: source.subtitleStreams,
        );
        if (migrated == null) {
          _episodeSelections.remove(ep.id);
        } else {
          _episodeSelections[ep.id] = migrated;
        }
      }
    });
  }

  /// 写目标集的预选轨（[TrackActionRow] 的 onSelectionChanged）。
  void _setEpisodeSelection(String episodeId, TrackSelection next) {
    setState(() {
      if (next.isEmpty) {
        _episodeSelections.remove(episodeId);
      } else {
        _episodeSelections[episodeId] = next;
      }
    });
  }

  /// 切换版本（联动核心）：
  /// 1. 记录选中版本，字幕/音轨图标与选择器的流列表随之切换
  /// 2. 已有预选轨按「语言 + 类型」迁移到新版本；匹配不到则清空该轨预选
  ///    （迁移逻辑见 [migrateTrackSelection] 纯函数，与每集版本切换共用）
  void _onVersionSelected(MediaSource source) {
    final selection = ref.read(pendingTrackSelectionProvider);
    // setState 前取切换前的流，供迁移比对
    final oldAudio = _currentAudioStreams();
    final oldSubtitle = _currentSubtitleStreams();

    setState(() => _selectedMediaSourceId = source.id);
    if (selection == null || selection.isEmpty) return;

    final migrated = migrateTrackSelection(
      selection,
      oldAudio: oldAudio,
      newAudio: source.audioStreams,
      oldSubtitle: oldSubtitle,
      newSubtitle: source.subtitleStreams,
    );
    ref.read(pendingTrackSelectionProvider.notifier).state = migrated;
  }

  /// 当前版本已选中则直接使用，否则（多版本）弹选择器。
  Future<MediaSource?> _resolveSourceForPlayback(MediaItem item) async {
    final picked = _selectedSource(item);
    if (picked != null) return picked;
    if (!item.hasMultipleVersions) return null;
    return _showVersionPicker();
  }

  /// 高亮集：选中集属于当前季则用它，否则回退该季第一集。
  String? _highlightEpisodeId(List<MediaItem> seasonEpisodes) {
    if (seasonEpisodes.isEmpty) return null;
    final selected = _selectedEpisodeId;
    if (selected != null && seasonEpisodes.any((e) => e.id == selected)) {
      return selected;
    }
    return seasonEpisodes.first.id;
  }

  /// 切换选中季：高亮/选中集随季重置。
  void _onSeasonChanged(int n) {
    setState(() {
      _selectedSeason = n;
      _selectedEpisodeId = null;
    });
  }

  /// 当前选中季的显示名（Emby 自带季名；按选中季号匹配季列表）。
  String _seasonTitleOf(int? seasonNumber) {
    for (var i = 0; i < _seasons.length; i++) {
      if (SeriesSections.seasonNumber(_seasons[i], i) == seasonNumber) {
        return SeriesSections.seasonTitle(_seasons[i], i);
      }
    }
    return '第 ${seasonNumber ?? 0} 季';
  }

  /// 打开数字网格选集器（仅选中高亮，不直接播放）。
  void _openEpisodePicker() {
    final seasonEpisodes = _seasonEpisodesOf(_selectedSeason);
    if (seasonEpisodes.isEmpty) return;
    showEpisodeNumberPicker(
      context,
      seasonTitle: _seasonTitleOf(_selectedSeason),
      episodes: seasonEpisodes,
      highlightEpisodeId: _highlightEpisodeId(seasonEpisodes),
      sortDescending: _sortDescending,
      onToggleSort: () => setState(() => _sortDescending = !_sortDescending),
      onSelect: (ep) {
        setState(() => _selectedEpisodeId = ep.id);
        // 等 sheet 关闭动画（350ms）结束后再滚动定位横卡
        Future<void>.delayed(const Duration(milliseconds: 350), () {
          if (mounted) _scrollToEpisode(ep);
        });
      },
      tvMode: ref.read(settingsProvider.select((s) => s.tvMode)),
    );
  }

  /// 选集后定位：水平 jumpTo 该集图片卡；垂直以操作行（开始播放/建房）
  /// 为锚滚动，保证按钮完整可见且页面不过分靠下（无操作行时锚横卡行）。
  void _scrollToEpisode(MediaItem ep) {
    _jumpEpisodeRowTo(ep);

    final actionCtx = _actionRowKey.currentContext;
    final anchorCtx = actionCtx ?? _episodeRowKey.currentContext;
    if (anchorCtx == null) return;
    final scrollable = Scrollable.maybeOf(anchorCtx);
    if (scrollable == null) return;
    final position = scrollable.position;
    final viewport = scrollable.context.findRenderObject() as RenderBox?;
    final anchorBox = anchorCtx.findRenderObject() as RenderBox?;
    if (viewport == null || anchorBox == null) return;
    final anchorTop =
        anchorBox.localToGlobal(Offset.zero, ancestor: viewport).dy;
    // 操作行顶贴 pinned SliverAppBar 下沿留 8px；锚横卡行时直接顶对齐+8
    final topInset = MediaQuery.of(anchorCtx).padding.top;
    final barHeight = kToolbarHeight;
    final targetOffset =
        (position.pixels + anchorTop - (topInset + barHeight + 8))
            .clamp(0.0, position.maxScrollExtent);
    if (position.pixels != targetOffset) {
      position.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  /// 进详情页默认锁定：等本帧布局完成后再水平滚动到目标集卡；若此刻
  /// 控制器尚未就绪（首帧），短延时兜底重试一次。
  void _scheduleEpisodeRowLock(MediaItem ep) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_jumpEpisodeRowTo(ep)) return;
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (mounted) _jumpEpisodeRowTo(ep);
      });
    });
  }

  /// 仅水平滚动集卡行到 [ep] 所在位置（不做页面垂直滚动）。
  /// 返回 true = 已处理（控制器就绪或该集不在当前季）；false = 控制器未就绪。
  bool _jumpEpisodeRowTo(MediaItem ep) {
    if (!_episodeRowController.hasClients) return false;
    final list = _seasonEpisodesOf(_selectedSeason);
    final ordered = _sortDescending ? list.reversed.toList() : list;
    final index = ordered.indexWhere((e) => e.id == ep.id);
    if (index < 0) return true; // 不在当前季：无需滚动
    final max = _episodeRowController.position.maxScrollExtent;
    final target = (index * SeriesSections.episodeCardStride).clamp(0.0, max);
    if (_episodeRowController.offset != target) {
      _episodeRowController.jumpTo(target);
    }
    return true;
  }

  /// 剧集页「开始播放」：播选集器选中的集（未选则该季第一集）。
  /// 多版本直接播「可用版本」栏当前生效版本（未选则偏好最高）。
  Future<void> _startPlaySeries({bool resume = false}) async {
    final seasonEpisodes = _seasonEpisodesOf(_selectedSeason);
    if (seasonEpisodes.isEmpty) return;
    final selected = _selectedEpisodeId;
    final target = selected != null
        ? seasonEpisodes.firstWhere(
            (e) => e.id == selected,
            orElse: () => seasonEpisodes.first,
          )
        : seasonEpisodes.first;
    await _playEpisode(target, resume: resume);
  }

  /// 开始播放：多版本直接播「可用版本」栏当前生效版本（未选则偏好最高）。
  /// [resume] 为真且当前条目有进度时携带 `startMs` 续播。
  Future<void> _startPlay({bool resume = false}) async {
    final item = _item;
    if (item == null) return;

    final MediaSource? source = _effectiveSource(item);

    ref.read(pendingRoomMovieProvider.notifier).state = {
      'id': item.id,
      'name': item.name,
      'poster': item.posterUrl ?? '',
      if (widget.serverId != null) 'serverId': widget.serverId,
    };

    final query = StringBuffer('isHost=true$_serverQuery');
    // 仅多版本显式下发：单版本保持服务端默认源（不写 mediaSourceId）
    if (item.hasMultipleVersions && source != null) {
      query.write('&mediaSourceId=${source.id}');
    }
    final logo = !widget.roomMode ? item.logoUrl : null;
    if (logo != null) {
      query.write('&logo=${Uri.encodeComponent(logo)}');
    }
    if (resume && item.playbackPositionMs > 0) {
      query.write('&startMs=${item.playbackPositionMs}');
    }
    // 弹幕错源排除线索：类型 + 年份（同名不同版本/年份区分用）
    query.write('&kind=movie');
    final movieYear = item.year;
    if (movieYear != null && movieYear.isNotEmpty) {
      query.write('&year=$movieYear');
    }
    query.write('&anim=${DetailScreen.isAnimationGenres(item.genres) ? 1 : 0}');
    if (!mounted) return;
    // 从头播放：乐观清本地续播态（主控件立刻恢复默认）+ 首页立即移除该条
    if (!resume) {
      final wasWatched = _isWatched;
      setState(() => _resumeMsOverride = 0);
      _hideResumeOptimistically(item.id);
      // 已观看的电影重播 → 乐观复位未观看 + 服务器取消，重回续播列表
      _unwatchTargetOptimistically(item.id, isSeries: false);
      unawaited(_clearPlaybackPosition(item.id));
      unawaited(ref.read(traktProvider.notifier).resetItemProgress(
            serverConfigId: widget.serverId ?? '',
            itemId: item.id,
            removeWatched: wasWatched,
          ));
    }
    // 649：原生播放器已开着 → 只聚焦窗口，不重复 push。
    if (await _focusNativePlayerIfActive()) return;
    if (!mounted) return;
    await context.push('/player/${item.id}?${query.toString()}');
    if (mounted) {
      _clearResumeHidden(item.id);
      await _loadDetails(silent: true);
    }
  }

  Future<void> _createRoom() async {
    // 698 N72：Qt 双窗口单人——同资源播放中开房禁用（会中断当前播放）。
    if (_qtPlayingThis) {
      if (mounted) {
        showAppToast(context, '该资源正在播放中，无法开房');
      }
      return;
    }
    if (_item == null) return;

    final agoraConfig = ref.read(agoraConfigProvider);
    if (agoraConfig == null || !agoraConfig.isConfigured) {
      if (mounted) {
        showAppToast(context, '请先在「声网配置」页填写 App ID 和 App Certificate');
      }
      return;
    }

    // 1. 版本（图标行已选直接用；未选且多版本弹选择器）
    MediaSource? selectedSource = await _resolveSourceForPlayback(_item!);
    if (_item!.hasMultipleVersions && selectedSource == null) return;

    // 2. 电视剧 → 集数多选弹窗（含每集版本单选）
    _EpisodePickResult? episodePick;
    if (_item!.isSeries && _episodes.isNotEmpty) {
      episodePick = await _showEpisodePicker();
      if (episodePick == null) return;
    }

    // 3. Token 数量弹窗
    final tokenCount = await _showTokenCountDialog();
    if (tokenCount == null) return;

    // 4. 构建房间码（仅含连接信息，媒体数据通过 RTM 发送）
    final channel = RoomCode.generateChannelId();

    final roomCode = RoomCode.encode(
      appId: agoraConfig.appId,
      appCertificate: agoraConfig.appCertificate,
      channel: channel,
      tokenCount: tokenCount,
    );

    if (mounted) {
      final query = StringBuffer(
        'roomCode=${Uri.encodeComponent(roomCode)}&isHost=true$_serverQuery',
      );
      if (selectedSource != null) {
        query.write('&mediaSourceId=${selectedSource.id}');
      }
      // 电视剧：通过 Riverpod provider 传递完整剧集数据（避免 URL 编码问题）
      if (episodePick != null && episodePick.episodes.isNotEmpty) {
        final pick = episodePick; // 闭包内使用，避免可空类型丢失提升
        final seriesName = _item!.name;
        final episodesJson = pick.episodes
            .map((e) => {
                  'id': e.id,
                  'name': e.name,
                  'season': e.parentIndexNumber ?? 0,
                  'number': e.indexNumber ?? 0,
                  'poster': e.posterUrl ?? '',
                  'seriesName': seriesName,
                  // 该集单选的版本（null = 默认，不下发）
                  if (pick.sourceIds[e.id] != null)
                    'mediaSourceId': pick.sourceIds[e.id],
                  if (widget.serverId != null) 'serverId': widget.serverId,
                })
            .toList();
        ref.read(pendingRoomEpisodesProvider.notifier).state = episodesJson;
      }
      // 电影：通过 Riverpod provider 传递电影数据
      if (!_item!.isSeries) {
        final movieData = {
          'id': _item!.id,
          'name': _item!.name,
          'poster': _item!.posterUrl ?? '',
          if (widget.serverId != null) 'serverId': widget.serverId,
        };
        ref.read(pendingRoomMovieProvider.notifier).state = movieData;
      }
      // 649：原生播放器已开着 → 只聚焦窗口，不重复 push。
      if (await _focusNativePlayerIfActive()) return;
      if (!mounted) return;
      context.push('/player/${_item!.id}?$query');
    }
  }

  Future<void> _addResourceToRoom() async {
    if (_item == null || widget.roomCode == null) return;

    Map<String, dynamic> result;

    if (_item!.isSeries && _episodes.isNotEmpty) {
      // 电视剧：弹出集数选择（含每集版本单选）
      final episodePick = await _showEpisodePicker();
      if (episodePick == null || episodePick.episodes.isEmpty) return;

      final episodesJson = episodePick.episodes
          .map((e) => {
                'id': e.id,
                'name': e.name,
                'season': e.parentIndexNumber ?? 0,
                'number': e.indexNumber ?? 0,
                'poster': e.posterUrl ?? '',
                'seriesName': _item!.name,
                // 该集单选的版本（null = 默认，不下发）
                if (episodePick.sourceIds[e.id] != null)
                  'mediaSourceId': episodePick.sourceIds[e.id],
              })
          .toList();

      result = {
        'itemId': _item!.id,
        'name': _item!.name,
        'poster': _item!.posterUrl ?? '',
        'isSeries': true,
        'seriesName': _item!.name,
        'episodes': episodesJson,
        if (widget.serverId != null) 'serverId': widget.serverId,
      };
    } else {
      // 电影：支持版本选择（图标行已选直接用，未选才弹）
      String? selectedMediaSourceId;
      if (widget.roomMode == true && _item!.hasMultipleVersions) {
        final already = _selectedSource(_item!);
        if (already != null) {
          selectedMediaSourceId = already.id;
        } else {
          final selectedSource = await _showVersionPicker();
          if (selectedSource == null) return;
          selectedMediaSourceId = selectedSource.id;
        }
      }
      result = {
        'itemId': _item!.id,
        'name': _item!.name,
        'poster': _item!.posterUrl ?? '',
        'isSeries': false,
        if (selectedMediaSourceId != null)
          'mediaSourceId': selectedMediaSourceId,
        if (widget.serverId != null) 'serverId': widget.serverId,
      };
    }

    if (mounted) {
      Navigator.of(context).pop(result);
    }
  }

  /// 建房（电影）版本弹层：按版本偏好排序，未选时高亮偏好最高。
  ///
  /// gating 仍由 [_resolveSourceForPlayback] 负责（显式选过就不弹）。
  Future<MediaSource?> _showVersionPicker() async {
    if (_item == null || !_item!.hasMultipleVersions) return null;
    final sources = _sortedSources(_item!.mediaSources);
    final highlightedId = _effectiveSource(_item!)?.id;
    final primary = Theme.of(context).colorScheme.primary;
    return showModalBottomSheet<MediaSource>(
      context: context,
      builder: (ctx) => SheetBottomSafeArea(
        avoidSides: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '选择版本',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            ...sources.map((source) {
              final selected = source.id == highlightedId;
              return ListTile(
                leading: Icon(
                  selected ? Icons.check_circle : Icons.movie,
                  color: selected ? primary : null,
                ),
                title: Text(
                  source.name,
                  // 710：不跟随主题色；795 跟随主题亮度（亮色深字保证弹层可读）。
                  style: selected
                      ? TextStyle(
                          color: HimiText.primary(context),
                          fontWeight: FontWeight.w600)
                      : null,
                ),
                subtitle: Text(source.displayLabel),
                onTap: () => Navigator.pop(ctx, source),
              );
            }),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// 选集面板行尾的版本标签：未选显示「默认」，选中显示版本名。
  String _pickedVersionLabel(MediaItem ep, String? sourceId) {
    if (sourceId == null) return '默认';
    for (final s in _sourcesOf(ep)) {
      if (s.id == sourceId) return s.name;
    }
    return '默认';
  }

  /// 选集面板的每集版本单选弹层：居中弹层，每集只能勾一个版本。
  /// TV 遥控 D-pad 上下切换 + OK 选择（不用 RadioGroup——其内层方向键
  /// Shortcut 会劫持 TV 导航导致弹层首次方向键即关闭跳选）。
  void _openPickerVersionSelector(
    MediaItem ep,
    Map<String, String?> versionByEp,
    void Function(void Function()) setSheetState,
  ) {
    showTvOptionDialog<String?>(
      context: context,
      title: '选择版本 - S${ep.parentIndexNumber ?? 0}E${ep.indexNumber ?? 0}',
      currentValue: versionByEp[ep.id],
      onSelected: (v) {
        versionByEp[ep.id] = v;
        setSheetState(() {});
      },
      options: [
        TvOptionEntry<String?>(
          value: null,
          label: '默认（服务器选择）',
          key: Key('epVersionDefault_${ep.id}'),
        ),
        // 按版本偏好排序（高优先级在前），与详情页「可用版本」一致。
        for (final source in _sortedSources(_sourcesOf(ep)))
          TvOptionEntry<String?>(
            value: source.id,
            label: source.name,
            subtitle: source.displayLabel,
            key: Key('epVersion_${ep.id}_${source.id}'),
          ),
      ],
    );
  }

  /// 选集面板结果：所选集 + 每集选中的版本 source id（null = 默认版本）。
  /// 每集只能单选一个版本（面板内 Radio 单选组）。
  Future<_EpisodePickResult?> _showEpisodePicker() async {
    final selected = Set<String>.from(_episodes.map((e) => e.id));
    // 面板内每集版本选择（初始继承方案 A 的 per-episode 版本，确认后回写）：
    // 显式选过的沿用；未选的多版本集默认填「版本偏好最高」——建房默认源
    // 与详情页一致（v1.1.233），仍可在弹层改选「默认（服务器选择）」。
    final versionByEp = <String, String?>{
      for (final e in _episodes)
        e.id: _episodeSourceIds[e.id] ?? _episodeEffectiveSource(e)?.id,
    };

    return showModalBottomSheet<_EpisodePickResult>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SheetBottomSafeArea(
            avoidSides: true,
            child: DraggableScrollableSheet(
              initialChildSize: 0.7,
              minChildSize: 0.4,
              maxChildSize: 0.9,
              expand: false,
              builder: (ctx, scrollController) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '选择要一起看的集数',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            setSheetState(() {
                              if (selected.length == _episodes.length) {
                                selected.clear();
                              } else {
                                selected.addAll(_episodes.map((e) => e.id));
                              }
                            });
                          },
                          child: Text(
                            selected.length == _episodes.length ? '取消全选' : '全选',
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollController,
                      itemCount: _episodes.length,
                      itemBuilder: (ctx, i) {
                        final ep = _episodes[i];
                        final isSelected = selected.contains(ep.id);
                        return CheckboxListTile(
                          value: isSelected,
                          onChanged: (v) {
                            setSheetState(() {
                              if (v == true) {
                                selected.add(ep.id);
                              } else {
                                selected.remove(ep.id);
                              }
                            });
                          },
                          secondary: SizedBox(
                            width: 48,
                            height: 32,
                            child: EmbyImage(
                              url: ep.posterUrl,
                              fit: BoxFit.cover,
                              cacheWidth:
                                  (48 * MediaQuery.devicePixelRatioOf(context))
                                      .round(),
                            ),
                          ),
                          title: Text(
                            'S${ep.parentIndexNumber ?? 0}E${ep.indexNumber ?? 0} - ${ep.name}',
                            style: const TextStyle(fontSize: 14),
                          ),
                          subtitle: _epHasVersions(ep)
                              ? InkWell(
                                  key: Key('episodeVersionPick_${ep.id}'),
                                  onTap: () => _openPickerVersionSelector(
                                    ep,
                                    versionByEp,
                                    setSheetState,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.layers, size: 14),
                                        const SizedBox(width: 4),
                                        Text(
                                          '版本: ${_pickedVersionLabel(ep, versionByEp[ep.id])}',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : null,
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Text(
                          '已选 ${selected.length} 集',
                          style: TextStyle(color: Colors.grey[400]),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          onPressed: selected.isEmpty
                              ? null
                              : () {
                                  // 版本选择回写 per-episode map（与方案 A 互通）
                                  setState(() {
                                    _episodeSourceIds.addAll(versionByEp);
                                  });
                                  final result = _episodes
                                      .where((e) => selected.contains(e.id))
                                      .toList();
                                  Navigator.pop(
                                    ctx,
                                    _EpisodePickResult(
                                      result,
                                      Map<String, String?>.of(versionByEp),
                                    ),
                                  );
                                },
                          child: const Text('确认'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<int?> _showTokenCountDialog() async {
    final controller = TextEditingController(text: '2');
    // 防御性：建房入口当前 TV 不渲染（if (!tvMode)），但弹窗字段仍
    // 统一屏蔽焦点（遥控器无输入法）
    final tvMode = ref.read(settingsProvider.select((s) => s.tvMode));
    return showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('建房设置'),
        content: tvExcludeEditable(
          tvMode: tvMode,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('房间最大人数', style: TextStyle(fontSize: 14)),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                autofocus: !tvMode,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final n = int.tryParse(controller.text.trim());
              if (n != null && n > 0 && n <= 100) {
                Navigator.pop(ctx, n);
              }
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  /// 798：详情返回（单点逻辑）——固定返回键与旧逻辑保持一致：单人 Qt
  /// 双窗口播放中连弹 player + detail 两层，其余普通 pop。
  void _handleDetailBack() {
    final qt = MpvSessionPlatform.activeQtAdapter;
    final router = GoRouter.of(context);
    final topIsPlayer = router.state.uri.path.startsWith('/player/');
    if (!widget.roomMode && qt != null && qt.isAlive && topIsPlayer) {
      router.pop(); // 弹掉隐身的 player → 详情
      router.pop(); // 弹掉详情 → 上一级
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    // 700（背景方案换代）：详情色源 = **该片背景图**（backdrop 优先、竖图
    // 兜底）写入全局氛围背景（首页/详情/全站同层渐变）；返回首页由
    // home 自动重写回轮播色源。
    final heroItem = _item;
    if (heroItem != null) {
      final art = ref.read(ambientArtworkProvider);
      if (art?.id != heroItem.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ref.read(ambientArtworkProvider.notifier).state = (
              id: heroItem.id,
              url: heroItem.backdropUrl ?? heroItem.posterUrl,
            );
          }
        });
      }
    }
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));

    final content = _isLoading
        ? const SkeletonDetail()
        : _error != null
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(_error!, style: const TextStyle(color: Colors.red)),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _loadDetails,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              )
            : _buildContent();

    final light = Theme.of(context).brightness == Brightness.light;
    return Scaffold(
      extendBody: true,
      // 698 N47：透明透出全局背景层（详情 hero 海报氛围是内容层设计，
      // 由 detailBackground 保留）。
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: [
          content,
          // 798：返回键固定常驻（所有主题一致，不随 hero/正文滚动）。
          // 亮色系用深色半透玻璃底 + 白图标，压在海报图或亮底上都清晰。
          Positioned(
            left: 0,
            top: MediaQuery.paddingOf(context).top,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: GlassContainer(
                borderRadius: const BorderRadius.all(Radius.circular(24)),
                padding: EdgeInsets.zero,
                showShadow: false,
                tint: light ? const Color(0x66000000) : GlassConfig.panelTint,
                fallbackColor: light
                    ? const Color(0x66000000)
                    : GlassConfig.fallbackColor,
                child: IconButton(
                  key: const ValueKey('detailBackButton'),
                  icon: TintableIcon(
                    ComponentIcons.back,
                    color: light ? Colors.white : HimiText.primary(context),
                    fallback: Icons.arrow_back,
                  ),
                  onPressed: _handleDetailBack,
                ),
              ),
            ),
          ),
          // 700（背景方案换代）：详情背景 = 全局沉浸式氛围渐变（该片背景图
          // 色源，TV/非 TV 统一）；本 Stack 仅承载内容与 Hero 落点。
          // 762 M1：Hero 落点已迁入 hero 块大图（0×0 占位退役）。
        ],
      ),
      // 播放/建房按钮已统一进内容流（_buildActionRow），仅一起看房间
      // （roomMode）手机端保留胶囊底栏的「加入资源」入口。
      bottomNavigationBar: !tvMode && _item != null && widget.roomMode
          ? _buildBottomBar()
          : null,
    );
  }

  /// 非 TV 正文氛围背景（方案 A）：同一张 backdrop 低分辨率解码 → 高斯模糊
  /// 铺满正文 → 竖向压暗罩。因为颜色直接来自海报本身，正文与顶部清晰海报
  /// 天然同色同调、无色相跳变；模糊尺度大也避免了硬接缝。顶部海报仍用清晰


  /// 708 桌面 lead：hero 下一行布局——
  /// 左列 [操作行 / 徽章+类型合一行 / 简介 / 评分行]，
  /// 右列 [版本/音轨/字幕 三下拉框]（纵向等距，总高对齐左列）。
  ///
  /// 751：不再包 IntrinsicHeight——其子树含 GlassContainer（LayoutBuilder），
  /// intrinsic 计算在 debug 必炸「LayoutBuilder does not support returning
  /// intrinsic dimensions」断言，release 静默返 0 还会把右列高度挤没。
  /// Row 自然高度 = 最高子项，视觉语义不变。
  Widget _buildDesktopLead(MediaItem item, {required bool tv}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  KeyedSubtree(
                    key: _actionRowKey,
                    child: _buildActionRow(),
                  ),
                  const SizedBox(height: 12),
                  // 徽章行 + 类型行合成一行（用户拍板）。
                  if (item.communityRating != null ||
                      item.year != null ||
                      item.runtimeText != null ||
                      _metaSize(item) != null ||
                      item.genres.isNotEmpty)
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 6,
                      children: [
                        if (_metaRowHasChips(item))
                          _buildMetaRow(item, alignCenter: false),
                        if (item.genres.isNotEmpty)
                          Text(
                            item.genres.join(' / '),
                            style: TextStyle(
                              fontSize: 13,
                              color: HimiText.secondary(context),
                            ),
                          ),
                      ],
                    ),
                  _buildOverviewLine(item, tv: tv, alignStart: true),
                  _buildRatingsLine(item),
                ],
              ),
            ),
            const SizedBox(width: 20),
            SizedBox(
              width: 280,
              child: _buildDesktopSelectColumn(item),
            ),
          ],
      ),
    );
  }

  /// 708 桌面：三下拉框纵向等距（首贴顶、末贴底）。
  Widget _buildDesktopSelectColumn(MediaItem item) {
    final ep = item.isSeries ? _targetEpisode() : null;
    final showVersions = !item.isSeries
        ? item.hasMultipleVersions
        : (ep != null && _epHasVersions(ep));

    // 版本当前值：电影=主条目生效源；剧集=当前集生效源。
    final MediaSource? effectiveSource =
        ep != null ? _episodeEffectiveSource(ep) : _effectiveSource(item);

    final audioStreams = _currentAudioStreams();
    final subtitleStreams = _currentSubtitleStreams();
    final providerSelection = ref.watch(pendingTrackSelectionProvider);
    final selection = item.isSeries
        ? (_episodeSelections[ep?.id] ?? providerSelection)
        : providerSelection;

    final audioIndex = selection?.audioIndex;
    final subtitleIndex = selection?.subtitleIndex;

    String audioLabel = '跟随默认';
    for (final a in audioStreams.where((s) => s.type == 'Audio')) {
      if (a.index == audioIndex) audioLabel = a.displayInfo;
    }
    String subtitleLabel = '跟随默认';
    if (subtitleIndex == -1) {
      subtitleLabel = '关闭字幕';
    } else {
      for (final sub
          in subtitleStreams.where((s) => s.type == 'Subtitle')) {
        if (sub.index == subtitleIndex) subtitleLabel = sub.displayInfo;
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showVersions)
          DesktopSelectBox(
            label: '版本',
            value: effectiveSource?.name ?? '',
            onTap: (anchor) async {
              final ep2 = item.isSeries ? _targetEpisode() : null;
              final sources = _sortedSources(
                  ep2 != null ? _sourcesOf(ep2) : item.mediaSources);
              final currentId = effectiveSource?.id ?? '';
              final picked = await showAnchorMenu(
                context,
                anchor: anchor,
                entries: [
                  for (final src in sources)
                    (src.name, src.id == currentId),
                ],
              );
              if (picked == null || !mounted) return;
              final source = sources[picked];
              if (ep2 != null) {
                _onEpisodeVersionSelected(ep2, source);
              } else {
                _onVersionSelected(source);
              }
            },
          ),
        if (showVersions) const SizedBox(height: 16),
        if (audioStreams.length > 1)
          DesktopSelectBox(
            label: '音轨',
            value: audioLabel,
            onTap: (anchor) async {
              final options = audioStreams
                  .where((s) => s.type == 'Audio')
                  .toList();
              final picked = await showAnchorMenu(
                context,
                anchor: anchor,
                entries: [
                  ('跟随默认', audioIndex == null),
                  for (final a in options)
                    (a.displayInfo, a.index == audioIndex),
                ],
              );
              if (picked == null || !mounted) return;
              final value = picked == 0 ? null : options[picked - 1].index;
              _applyDesktopTrackSelection(
                item, audio: value, subtitle: subtitleIndex);
            },
          ),
        if (audioStreams.length > 1) const SizedBox(height: 16),
        if (subtitleStreams.isNotEmpty)
          DesktopSelectBox(
            label: '字幕',
            value: subtitleLabel,
            onTap: (anchor) async {
              final options = subtitleStreams
                  .where((s) => s.type == 'Subtitle')
                  .toList();
              final picked = await showAnchorMenu(
                context,
                anchor: anchor,
                entries: [
                  ('跟随默认', subtitleIndex == null),
                  ('关闭字幕', subtitleIndex == -1),
                  for (final sub in options)
                    (sub.displayInfo, sub.index == subtitleIndex),
                ],
              );
              if (picked == null || !mounted) return;
              final value = picked == 0
                  ? null
                  : picked == 1
                      ? -1
                      : options[picked - 2].index;
              _applyDesktopTrackSelection(
                item, audio: audioIndex, subtitle: value);
            },
          ),
      ],
    );
  }

  /// 桌面音轨/字幕选择写入（与 showAudioSelector/showSubtitleSelector 同源）。
  void _applyDesktopTrackSelection(
    MediaItem item, {
    required int? audio,
    required int? subtitle,
  }) {
    final next = TrackSelection(audioIndex: audio, subtitleIndex: subtitle);
    if (item.isSeries) {
      final ep = _targetEpisode();
      if (ep != null) {
        _setEpisodeSelection(ep.id, next);
        return;
      }
    }
    ref.read(pendingTrackSelectionProvider.notifier).state = next;
  }

  /// meta 行是否有内容（无徽章时合行只留类型）。
  bool _metaRowHasChips(MediaItem item) {
    final video =
        _metaStreams(item).where((s) => s.type == 'Video').firstOrNull;
    return item.communityRating != null ||
        (item.year != null && item.year!.isNotEmpty) ||
        item.runtimeText != null ||
        (video?.resolutionShortLabel != null) ||
        ((video?.hdrShortLabel ?? '').isNotEmpty) ||
        (_metaSize(item) != null && _metaSize(item)! > 0);
  }

  /// 操作区（简介上方）：
  /// - 非 TV：第一行播放/建房主按钮（玻璃质感、各占约半行），第二行
  ///   字幕/音轨选择器图标行（[TrackActionRow] 内部按轨道有无自适应显隐）
  /// - TV：单行合排——播放按钮缩小居行首，版本/字幕/音轨图标行紧随其后
  ///
  /// 按钮外层 [GlassContainer] 提供模糊+高光描边（glassUi 关闭时降级深色
  /// 纯色）。TV 模式下 [TvFocusable] 提供焦点环/放大，第一个按钮 autofocus；
  /// ExcludeFocus 防止内外双焦点节点浪费方向键（Enter 走外层 onTap，
  /// 触摸走按钮 onPressed，两处引用同一方法，各只触发一次）。
  Widget _buildActionRow() {
    final item = _item!;
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    // 708 桌面：按钮行不拉伸（Expanded → min + 播放钮限宽 260）。
    final isDesk = isDesktopLayout(context);
    var isFirst = true;

    // 玻璃按钮统一外观：透明底、白字、主色图标；TV 合行时紧凑
    // （shrinkWrap 去掉 48 最小点击区 → 约 40 高、宽度随内容），
    // 非 TV 占半行高 48。
    // 783：样式提取到 [_glassButtonStyle] 单源——底栏「加入资源」也复用，
    // 与播放按钮观感永远一致。
    ButtonStyle glassStyle({bool compact = false}) =>
        _glassButtonStyle(context, compact: compact, isDesk: isDesk);

    Widget action({
      required Future<void> Function() run,
      required double radius,
      required Widget button,
    }) {
      final glass = GlassContainer(
        borderRadius: BorderRadius.circular(radius),
        padding: EdgeInsets.zero,
        child: button,
      );
      if (!tvMode) return glass;
      final autofocus = isFirst;
      isFirst = false;
      return TvFocusable(
        autofocus: autofocus,
        radius: radius,
        onTap: run,
        child: ExcludeFocus(child: glass),
      );
    }

    // 统一玻璃操作按钮：同一 GlassContainer 圆角/同一最小尺寸/同一水平
    // 内边距，图标+文字水平垂直居中；[progress] 非空时叠加续播进度填充
    // （同一结构，保证 播放/继续/建房/加入资源 大小形状完全一致）。
    Widget glassButton({
      required IconData icon,
      required String label,
      required Future<void> Function()? onPressed,
      double? progress,
      double radius = 14,
    }) {
      // 698 N77：onPressed == null 即禁用态（同资源播放中）——图标/文字灰化。
      final disabled = onPressed == null;
      // 710：播放/建房图标不跟随主题色；795 跟随主题亮度（暗色白/亮色深）
      // 保证亮色系下玻璃上的图标可读。
      final accent =
          HimiText.primary(context).withValues(alpha: disabled ? 0.35 : 1.0);
      final labelColor = HimiText.primary(context)
          .withValues(alpha: disabled ? 0.35 : 1.0);
      final button = FilledButton(
        onPressed: onPressed,
        style: glassStyle(compact: tvMode),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: accent, size: tvMode ? 20 : 24),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: labelColor,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
          ],
        ),
      );
      if (progress == null) return button;
      // 进度填充自带与胶囊一致的**左圆角**：iOS(Impeller) 上液态玻璃会插入
      // 自有合成层，外层 GlassContainer 的 ClipRRect 对内部方角 ColoredBox
      // 裁剪不可靠 → 直角戳出胶囊圆角（表现为「进度条溢出按钮」）。这里直接
      // 给填充裁左圆角（左贴胶囊圆角、右端保持直边），不再依赖外层裁剪。
      return Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius:
                  BorderRadius.horizontal(left: Radius.circular(radius)),
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: progress.clamp(0.0, 1.0),
                child: ColoredBox(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Colors.white.withValues(alpha: 0.18)
                        : Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.14)),
              ),
            ),
          ),
          button,
        ],
      );
    }

    final children = <Widget>[];
    if (widget.roomMode) {
      // TV 模式取消房间模式：房间相关操作全部隐藏
      if (!tvMode) {
        children.add(action(
          run: _addResourceToRoom,
          radius: 14,
          button: glassButton(
            icon: Icons.add,
            label: '加入资源',
            onPressed: _addResourceToRoom,
          ),
        ));
      }
    } else {
      // 698 N77：单人 Qt 双窗口「同资源播放中」→ 播放/建房按钮视觉禁用；
      // 异资源不受影响（playingThis 仅当播放中资源 == 当前详情资源）。
      final playingThis = _qtPlayingThisWatch;
      // 剧集无集数据时隐藏播放按钮（点了无事发生会误导）
      if (!item.isSeries || _episodes.isNotEmpty) {
        final offerResume = _offerResume;
        Future<void> play() => item.isSeries
            ? _startPlaySeries(resume: offerResume)
            : _startPlay(resume: offerResume);
        children.add(action(
          run: play,
          radius: 14,
          button: glassButton(
            icon: Icons.play_arrow,
            label: offerResume
                ? (tvMode ? '继续' : '继续 ${_formatPosition(_resumeMs)}')
                : (tvMode ? '播放' : '开始播放'),
            onPressed: playingThis ? null : play,
            progress: (offerResume && !playingThis) ? (_resumePct / 100) : null,
          ),
        ));
      }
      // TV 模式取消房间模式：不提供建房入口
      if (!tvMode) {
        children.add(action(
          run: _createRoom,
          radius: 14,
          button: glassButton(
            icon: Icons.group_add,
            label: '建房',
            onPressed: playingThis ? null : _createRoom,
          ),
        ));
      }
    }

    // 708 桌面：字幕/音轨图标钮隐藏（右侧下拉框接管）。
    final trackRow = _buildTrackActionRow(item, hideTrackSelectors: isDesk);

    // TV：单行合排——播放（缩小）居行首，版本/字幕/音轨图标行紧随；
    // 无可播放项（剧集无集数据 / TV 房间模式无入口）时仅图标行。
    // TV 下 children 至多一个（建房/加入资源均为非 TV 才加入）。
    if (tvMode) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            children[i],
          ],
          if (children.isNotEmpty) const SizedBox(width: 8),
          trackRow,
        ],
      );
    }

    if (isDesk) {
      // 708 桌面：单行左对齐、不拉伸（播放钮限宽 260），收藏/观看等
      // 圆钮随行（字幕/音轨已隐藏，交给右侧下拉框）。
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            if (i == 0)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: children[i],
              )
            else
              children[i],
          ],
          const SizedBox(width: 12),
          // 751 P1：`trackRow is Row` 恒 false（TrackActionRow 非 Row 子类）
          // → 重播/收藏/标记观看整行被丢。无条件拼接（字幕/音轨已由
          // hideTrackSelectors 隐藏，交给右侧下拉框）。
          trackRow,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: children[i]),
            ],
          ],
        ),
        const SizedBox(height: 4),
        // 图标行整行居中（版本/字幕/音轨/收藏/已观看）
        Align(alignment: Alignment.center, child: trackRow),
      ],
    );
  }

  /// 选择器图标行：电影绑主条目（全局预选 provider）；剧集绑选中集
  /// （方案 A：每集独立的版本/预选，见 [_episodeSelections]/
  /// [_episodeSourceIds]，互不覆盖）。
  Widget _buildTrackActionRow(MediaItem item,
      {bool hideTrackSelectors = false}) {
    final target = item.isSeries ? _targetEpisode() : null;
    if (target == null) {
      return TrackActionRow(
        item: item,
        hideTrackSelectors: hideTrackSelectors,
        subtitleStreams: _currentSubtitleStreams(),
        audioStreams: _currentAudioStreams(),
        // 主爱心：电影收藏电影、电视剧收藏整部剧（与选中集无关）
        isFavorite: _isFavorite,
        onToggleFavorite: _toggleFavorite,
        isWatched: _isWatched,
        onToggleWatched: _toggleWatched,
        onPlayFromBeginning: _offerResume ? () => _startPlay() : null,
      );
    }
    return TrackActionRow(
      item: target,
      hideTrackSelectors: hideTrackSelectors,
      subtitleStreams: _episodeSubtitleStreams(target),
      audioStreams: _episodeAudioStreams(target),
      // 非 null（可能是空选择）以区别于电影模式的「读全局 provider」
      selection: _episodeSelections[target.id] ?? const TrackSelection(),
      onSelectionChanged: (next) => _setEpisodeSelection(target.id, next),
      // 主爱心/已观看仍是整部剧（每集收藏/已看在横卡上）
      isFavorite: _isFavorite,
      onToggleFavorite: _toggleFavorite,
      isWatched: _isWatched,
      onToggleWatched: _toggleWatched,
      onPlayFromBeginning: _offerResume ? () => _startPlaySeries() : null,
    );
  }

  /// 783：玻璃操作按钮统一样式**单源**——播放/继续/建房/加入资源 共用。
  ///
  /// 透明底（玻璃容器透出）、主色文字、白图标；TV 紧凑态 shrinkWrap。
  ButtonStyle _glassButtonStyle(
    BuildContext context, {
    bool compact = false,
    bool isDesk = false,
  }) =>
      FilledButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: HimiText.primary(context),
        minimumSize: Size(0, compact ? 40 : 48),
        // TV 紧凑态补水平内边距：否则图标+文字贴到玻璃胶囊边缘。
        // 非 TV 手机靠 Expanded 撑宽居中，无需内边距；**桌面（708 去
        // Expanded 改 min 不拉伸）必须自带内距**，否则文字贴边、
        // 胶囊「没包住内容」（真机反馈）。
        padding: EdgeInsets.symmetric(
          horizontal: compact || isDesk ? 16 : 0,
          vertical: compact ? 10 : 14,
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        shadowColor: Colors.transparent,
        tapTargetSize: compact
            ? MaterialTapTargetSize.shrinkWrap
            : MaterialTapTargetSize.padded,
      );

  /// roomMode 胶囊底栏（仅手机端渲染）：一起看房间下唯一入口「加入资源」。
  Widget _buildBottomBar() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: GlassContainer(
          borderRadius: const BorderRadius.all(Radius.circular(24)),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                // 783：观感对齐播放按钮（[glassStyle] 同源：透明底 + 白图标
                // + 主色文字，图标+文字结构一致）；**文案保持「加入资源」**。
                child: FilledButton(
                  onPressed: _addResourceToRoom,
                  style: _glassButtonStyle(context),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add,
                          color: HimiText.primary(context), size: 24),
                      const SizedBox(width: 8),
                      Text(
                        '加入资源',
                        style: TextStyle(
                          color: HimiText.primary(context),
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 正文内容流：SliverAppBar（清晰海报）+ 各 Sliver 区块。
  Widget _buildContent() {
    if (_item == null) return const SizedBox();
    final item = _item!;
    // TV 适配：横幅降高、标题降档、间距收紧（540 逻辑高屏）
    final tv = ref.watch(settingsProvider.select((s) => s.tvMode));
    // 「可用版本」栏数据源：电影=主条目；剧集=当前选中集（多版本才显示）
    final targetEp = item.isSeries ? _targetEpisode() : null;
    // 708 桌面：版本职责由右侧下拉框接管，正文不再渲染「可用版本」区块。
    final isDesk = isDesktopLayout(context);
    final showMovieVersions =
        !item.isSeries && item.hasMultipleVersions && !isDesk;
    // 700：可见条件走 _epHasVersions（含 _episodeSources 批量补齐缓存）——
    // 此前直读 targetEp.hasMultipleVersions（MediaItem getter 只看
    // ep.mediaSources，飞牛集行恒空）→ 补齐了版本也不显示。
    final showSeriesVersions = item.isSeries &&
        targetEp != null &&
        _epHasVersions(targetEp) &&
        !isDesk;

    // 762 整体滚动（拍板 C）：hero 是滚动内容第一块（非 AppBar/Flexible-
    // SpaceBar）——与正文同容器**同速滚动**，物理上不可能「内容盖图」；
    // 返回键在 hero 内随图滚走（顶部无常驻控件）。
    final heroHeight = HomeHeroCarousel.detailHeightOf(context, wide: tv);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          // 803：Hero 飞行退役——卡片展开改为**路由级容器变换**
          // （[CardExpandTransition]：卡片放大铺满全屏 + 后半程渐隐，
          // 详情在背后同步渐显）。Hero 若同时飞会双重动画，故落点关闭
          // （`enabled: false`）；返回逆播同样由路由层负责。
          child: PosterHero(
            tag: posterHeroTag(item.id),
            enabled: false,
            child: SizedBox(
              key: const Key('detailHeroBlock'),
              height: heroHeight,
              child: Stack(
              fit: StackFit.expand,
              children: [
                // 729：TV 与手机/Windows 一致——铺清晰主图 + 压暗渐变，
                // 底部渐隐入同源取色氛围底（此前 TV 被 !tv 跳过 → 没主图）。
                ...[
                  // 满幅大图（N7-A 构图回归，SenPlayer 同款）：横版背景图
                  // cover 满幅（无 backdrop 用封面兜底）。698 N11：过渡回退
                  // 803：亮暗统一 62% 起渐隐柔和溶解进
                  // 同源虚化氛围层（撤 N9 σ12 模糊坡双层，回单层清晰图）。
                  // 698 N5-A/N7-D：hero 槽宁大勿糊（q90、cap 3000）+ 同宽解码。
                  // 763 M1 撤下（拍板）：全站统一帘幕转场，Hero 落点退役。
                  Builder(builder: (context) {
                    final dpr = MediaQuery.devicePixelRatioOf(context);
                    final width = MediaQuery.sizeOf(context).width;
                    final heroUrl = item.backdropUrl ?? item.posterUrl;
                    if (heroUrl == null || heroUrl.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    final brightness = Theme.of(context).brightness;
                    final lightHero = brightness == Brightness.light;
                    const scrim = DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: DetailScreen.heroScrimGradient,
                      ),
                    );
                    final image = EmbyImage(
                      url: embyImageUrlForSlot(
                              heroUrl, EmbyImageSlot.hero, width, dpr) ??
                          heroUrl,
                      fit: BoxFit.cover,
                      cacheWidth: embyImageSlotWidth(
                          EmbyImageSlot.hero, width, dpr),
                      // 786（G2）：hero 采样 high——放大不发糊。
                      filterQuality: FilterQuality.high,
                    );
                    // 700（流畅度）：固化渐隐着色+大图层——SliverAppBar 折叠
                    // 时只搬合成层，不逐帧重算 ShaderMask。
                    return RepaintBoundary(
                      child: ShaderMask(
                        // 761 hero 观感统一：渐隐起点/形态与首页轮播同款；
                        // 798：亮色用更柔长淡出，并把压暗罩纳入同一遮罩
                        //（避免黑罩压暗已淡出区域的亮色氛围背景 → 分割感）。
                        shaderCallback: (rect) => HomeHeroCarousel
                            .imageFadeGradientFor(brightness)
                            .createShader(rect),
                        blendMode: BlendMode.dstIn,
                        child: lightHero
                            ? Stack(
                                fit: StackFit.expand,
                                children: [image, scrim],
                              )
                            : image,
                      ),
                    );
                  }),
                  // 可读性压暗（暗色系兄弟层；亮色系已在 ShaderMask 内）。
                  if (Theme.of(context).brightness == Brightness.dark)
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: DetailScreen.heroScrimGradient,
                      ),
                    ),
                ],
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Column(
                    // 标题 Logo 与附加信息行水平居中；简介按钮仍是左对齐的
                    // Row（其内部 mainAxisAlignment.start）。
                    crossAxisAlignment: CrossAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 标题艺术字（Logo 图）：有则替换文字片名（房间模式
                      // 不加 logo；图 404/加载失败回退文字片名）
                      if (!widget.roomMode && item.logoUrl != null)
                        EmbyImage(
                          // 698 N5-A：Logo 槽位不抠质量（cap 800/q100）；原图
                          // 常为数 MB 透明 PNG，按显示需要追加尺寸提示 + 同宽
                          // 解码。
                          // 708：Windows logo 放大（360 宽/120 高），其余 180/60。
                          url: embyImageUrlForSlot(
                                  item.logoUrl,
                                  EmbyImageSlot.logo,
                                  HomeHeroCarousel.logoWidthOf(),
                                  MediaQuery.devicePixelRatioOf(context)) ??
                              item.logoUrl,
                          height: tv
                              ? 44
                              : (HomeHeroCarousel.logoWidthOf() > 180
                                  ? 120
                                  : 60),
                          fit: BoxFit.contain,
                          // logo 多为大尺寸透明 PNG，按显示需要限解码宽
                          cacheWidth: embyImageSlotWidth(
                              EmbyImageSlot.logo,
                              HomeHeroCarousel.logoWidthOf(),
                              MediaQuery.devicePixelRatioOf(context)),
                          placeholder: const SizedBox.shrink(),
                          errorWidget: Text(
                            item.name,
                            style: TextStyle(
                              color: HimiText.primary(context),
                              fontSize: tv ? 20 : 24,
                              fontWeight: FontWeight.bold,
                              shadows: DetailScreen.heroTextShadows,
                            ),
                          ),
                        )
                      else
                        Text(
                          item.name,
                          style: TextStyle(
                            color: HimiText.primary(context),
                            fontSize: tv ? 20 : 24,
                            fontWeight: FontWeight.bold,
                            shadows: DetailScreen.heroTextShadows,
                          ),
                        ),
                      // 708 桌面：meta/简介/评分行移到 hero 下的 lead 区
                      //（操作行→徽章类型→简介→评分行），hero 只留 logo+标题。
                      if (!isDesktopLayout(context)) ...[
                        const SizedBox(height: 8),
                        _buildMetaRow(item, onMedia: true),
                        _buildOverviewLine(item, tv: tv),
                        _buildRatingsLine(item),
                      ],
                    ],
                  ),
                ),
                // 简介浮层：盖满海报，半透明黑底白字，限高滚动；点遮罩
                // 或收起按钮关闭（TV 焦点打开时已移入收起按钮）
                if (_overviewVisible &&
                    item.overview != null &&
                    item.overview!.isNotEmpty)
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: _toggleOverview,
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.72),
                        // 顶部下移到返回按钮下方，避免「简介/收起」被返回控件遮挡
                        padding: EdgeInsets.fromLTRB(16,
                            MediaQuery.of(context).padding.top + 56, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '简介',
                                  style: TextStyle(
                                    color: HimiText.primary(context),
                                    fontSize: tv ? 16 : 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const Spacer(),
                                TvFocusable(
                                  onTap: _toggleOverview,
                                  focusNode: _overviewCloseNode,
                                  child: GlassContainer(
                                    borderRadius: const BorderRadius.all(
                                        Radius.circular(14)),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 3),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.expand_less,
                                            size: 14, color: HimiText.secondary(context)),
                                        const SizedBox(width: 5),
                                        Text(
                                          '收起',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: HimiText.primary(context),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: SingleChildScrollView(
                                child: Text(
                                  item.overview!,
                                  style: TextStyle(
                                    color: HimiText.primary(context),
                                    fontSize: 14,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 708 桌面：lead 单块（操作行+右三下拉框 / 徽章类型 / 简介 /
                // 评分行），替代 genres 行 + 操作行的旧排布。
                if (isDesk) ...[
                  _buildDesktopLead(item, tv: tv),
                  // 710：评分行与正文（相似推荐等）保持距离——
                  // 708 替换时丢了原 actionRow 后的 SizedBox，评分行
                  // 紧贴正文（真机反馈「会覆盖」）。
                  const SizedBox(height: 16),
                ] else ...[
                  if (item.genres.isNotEmpty) ...[
                    // 类型流水文本（最终拍板：无胶囊、不可点击跳转）。
                    Center(
                      key: const ValueKey('genreRow'),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final g in item.genres)
                            Text(
                              g,
                              style: TextStyle(
                                fontSize: 13,
                                color: HimiText.secondary(context),
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(height: tv ? 12 : 16),
                  ],
                  // 非 TV roomMode 的入口统一走底部胶囊（避免双入口）
                  if (!(widget.roomMode &&
                      !ref.watch(
                          settingsProvider.select((s) => s.tvMode)))) ...[
                    KeyedSubtree(
                      key: _actionRowKey,
                      child: _buildActionRow(),
                    ),
                    SizedBox(height: tv ? 12 : 16),
                  ],
                ],
                // 简介已移至海报内浮层（v1.1.83：海报上「简介」控件展开，
                // 正文区不再重复渲染）
                // 顶部「版本/音频/字幕」媒体信息块已移除：底部媒体信息区块
                // （MediaDetailsSection）已覆盖，避免重复。
                // 电影「可用版本」栏位于操作行下方（TV 也渲染，可切换）。
                if (showMovieVersions) ...[
                  _buildMediaSources(item),
                  const SizedBox(height: 20),
                ],
                // 751 P2：「资源渠道」所有模式恒显示（服务器模式也显示，
                // 含飞牛多信号匹配）；副本 <2 时组件内部自动隐藏。
                // 753：移到「可用版本」下方（用户拍板版式）。
                if (item.isMovie || item.isSeries) ...[
                  // 820：分段揭示——各段错峰淡入上移，进场有「内容依次落位」
                  // 的节奏（hero 不动，避免与卡片放大转场打架）。
                  StaggerReveal(
                    index: 0,
                    itemKey: '${item.id}-sources',
                    child: TmdbServerSourcesSection(
                      item: item,
                      currentServerId:
                          widget.serverId ?? ref.read(embyConfigProvider)?.id,
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
                if (item.isSeries && _seasons.isNotEmpty) ...[
                  StaggerReveal(
                    index: 1,
                    itemKey: '${item.id}-series',
                    child: SeriesSections(
                    seasons: _seasons,
                    episodes: _episodes,
                    selectedSeason: _selectedSeason,
                    onSeasonSelected: _onSeasonChanged,
                    onEpisodeSelect: _selectEpisode,
                    onEpisodeActions: _openEpisodeActions,
                    onToggleSort: () =>
                        setState(() => _sortDescending = !_sortDescending),
                    onOpenEpisodePicker: _openEpisodePicker,
                    sortDescending: _sortDescending,
                    highlightEpisodeId: _selectedEpisodeId,
                    episodeRowKey: _episodeRowKey,
                    episodeRowController: _episodeRowController,
                    favoriteIds: _favoriteEpisodeIds,
                    onToggleFavorite: _toggleEpisodeFavorite,
                    watchedIds: _watchedEpisodeIds,
                    onToggleWatched: _toggleEpisodeWatched,
                    tvMode: ref.watch(settingsProvider.select((s) => s.tvMode)),
                    // 剧集「可用版本」栏插在剧集横卡下方、播出季上方
                    // （随选中集切换数据源；showSeriesVersions 已含 targetEp
                    // 非空判定——去掉冗余比较）。
                    versionBar: showSeriesVersions
                        ? _buildMediaSources(item, episode: targetEp)
                        : null,
                    ),
                  ),
                ],
                // 相似推荐：仅 TV 保留在正文（非 TV 移入底部媒体信息区块顶部）
                if (tv && _similarItems.isNotEmpty) ...[
                  Text(
                    '相似推荐',
                    style: TextStyle(
                      fontSize: tv ? 16 : 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  // RepaintBoundary：隔离焦点动画/卡片缩放触发的重绘，
                  // 避免沿滚动链向上传播放大整页绘制成本（TV 卡顿）。
                  RepaintBoundary(
                    child: SizedBox(
                      height: PosterCard.heightFor(88),
                      child: ListView.builder(
                        // TV 焦点框放大溢出内容盒，默认 clip 会裁边
                        clipBehavior: Clip.none,
                        scrollDirection: Axis.horizontal,
                        itemCount: _similarItems.length,
                        itemBuilder: (context, index) {
                          final sim = _similarItems[index];
                          return SizedBox(
                            width: 96,
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              child: PosterCard(
                                key: ValueKey('posterCard_${sim.id}'),
                                item: sim,
                                width: 88,
                                onTap: () {
                                  final q = widget.serverId != null
                                      ? '?server=${Uri.encodeComponent(widget.serverId!)}'
                                      : '';
                                  context.push('/detail/${sim.id}$q');
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
                // 底部媒体信息（相似推荐/外部链接/工作室/媒体信息/视频/音频；TV 不渲染）
                // 剧集：媒体信息与视频/音频取「当前选中集」；外部链接/工作室取剧集本身。
                // 选中版本的流/路径/大小经 selectedSource 传入，切版本后随之更新。
                if (!tv &&
                    MediaDetailsSection.hasContent(
                      item,
                      similarItems: _similarItems,
                      streamsItem: item.isSeries ? _targetEpisode() : null,
                      selectedSource: _detailsSelectedSource(item),
                    )) ...[
                  const SizedBox(height: 20),
                  MediaDetailsSection(
                    item: item,
                    streamsItem: item.isSeries ? _targetEpisode() : null,
                    selectedSource: _detailsSelectedSource(item),
                    similarItems: _similarItems,
                    onOpenSimilar: (sim) {
                      final q = widget.serverId != null
                          ? '?server=${Uri.encodeComponent(widget.serverId!)}'
                          : '';
                      context.push('/detail/${sim.id}$q');
                    },
                  ),
                ],
                SizedBox(height: tv ? 48 : 120),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 「可用版本」区块：按版本偏好排序、当前生效版本高亮，**可切换**。
  ///
  /// 数据源：电影 = 主条目；剧集 = [episode]（当前选中集）。
  /// 非 TV：点某版本 = 选中（信息/流随之更新），再点「开始播放」进播放器。
  /// TV：焦点移到某版本 = 选中，按 OK = 用该版本直接播放。
  Widget _buildMediaSources(MediaItem item, {MediaItem? episode}) {
    // 687：只订阅 tvMode——旧写法监听整个 AppSettings，改任意无关设置
    // 都会重建这一整块（版本行可能很多，滚动时尤其明显）。
    final tv = ref.watch(settingsProvider.select((s) => s.tvMode));
    final primary = Theme.of(context).colorScheme.primary;
    // 按「版本偏好」排序（高优先级在前）。集走 _sourcesOf（含批量补齐
    // 缓存——集行无 files，ep.mediaSources 恒空，700）。
    final ordered = _sortedSources(
        episode != null ? _sourcesOf(episode) : item.mediaSources);
    // TV 行序导航 id（版本 id 可能为空，拼索引保证唯一）。
    final navIds = <String>[
      for (var i = 0; i < ordered.length; i++) '${ordered[i].id}#$i',
    ];
    if (tv) _versionRowNav.sync(navIds);
    // 高亮：显式选中 → 否则偏好最高（与详情页信息区同一来源）。
    final selectedId = episode != null
        ? _episodeEffectiveSource(episode)?.id
        : _effectiveSource(item)?.id;

    void select(MediaSource source) {
      if (episode != null) {
        _onEpisodeVersionSelected(episode, source);
      } else {
        _onVersionSelected(source);
      }
    }

    void play(MediaSource source) {
      select(source);
      if (episode != null) {
        _playEpisode(episode);
      } else {
        _startPlay();
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '可用版本',
          style: TextStyle(
            fontSize: tv ? 16 : 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        ...ordered.asMap().entries.map((entry) {
          final index = entry.key;
          final source = entry.value;
          final selected = source.id == selectedId;
          final tile = GlassContainer(
            borderRadius: const BorderRadius.all(Radius.circular(14)),
            padding: EdgeInsets.zero,
            // 透明 Material：ListTile 有 onTap 时，外层 DecoratedBox 会遮住
            // 其水波纹（框架断言），补一层透明 Material 承接墨水绘制。
            child: Material(
              type: MaterialType.transparency,
              child: ListTile(
                key: ValueKey('mediaSource_${source.id}'),
                leading: Icon(
                  selected ? Icons.check_circle : Icons.movie_creation_outlined,
                  color: selected ? primary : null,
                ),
                title: Text(
                  source.name,
                  // 710：不跟随主题色；795 跟随主题亮度保证弹层可读。
                  style: selected
                      ? TextStyle(
                          color: HimiText.primary(context),
                          fontWeight: FontWeight.w600)
                      : null,
                ),
                subtitle: Text(source.displayLabel),
                dense: true,
                // 非 TV 点击即选中；TV 由 TvFocusable 接管触屏点击
                onTap: tv ? null : () => select(source),
              ),
            ),
          );
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: tv
                ? TvFocusable(
                    radius: 14,
                    // 稳定节点 + 行序 ↑/↓ 确定性导航（防框架遍历乱跳）。
                    focusNode: _versionRowNav.nodeFor(navIds[index]),
                    onKeyEvent: _versionRowNav.handleKeyEvent,
                    // 焦点移到该版本即选中（信息/流随之更新）
                    onFocusChange: (focused) {
                      if (focused) select(source);
                    },
                    // OK：用该版本直接播放
                    onTap: () => play(source),
                    child: tile,
                  )
                : tile,
          );
        }),
      ],
    );
  }

  /// 顶部附加信息行（居中）：评分 — 年份 — 时长 — 分辨率简称 —
  /// 视频范围 — 视频大小（不可用项自动省略）。
  ///
  /// 电影取主条目（选中版本优先）；剧集的分辨率/范围/大小取当前选中集
  /// （选中版本优先）的视频流与大小，评分/年份仍取剧集本身。
  /// 708：简介行（2 行 + 展开钮，与 hero 内同款；桌面从 hero 移入 lead）。
  Widget _buildOverviewLine(
    MediaItem item, {
    required bool tv,
    bool alignStart = false,
  }) {
    if (item.overview == null || item.overview!.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        // 698 N13/N16/N24/N26/N27/N31：简介 2 行居中（TV 1 行防溢出），
        // 三点省略号仅末行行尾；点开浮层展开全部简介。
        DotsEllipsisText(
          item.overview!,
          maxLines: tv ? 1 : 2,
          // 710 桌面 lead：左对齐（hero 内保持居中原样）。
          textAlign: alignStart ? TextAlign.start : TextAlign.center,
          lastLineInset: 48,
          trailing: TvFocusable(
            onTap: _toggleOverview,
            child: GlassContainer(
              borderRadius: const BorderRadius.all(Radius.circular(10)),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Semantics(
                button: true,
                label: _overviewVisible ? '收起简介' : '展开简介',
                child: Icon(
                  _overviewVisible ? Icons.unfold_less : Icons.subject,
                  size: 14,
                  color: HimiText.secondary(context),
                ),
              ),
            ),
          ),
          style: TextStyle(
            color: HimiText.secondary(context),
            fontSize: 13,
            height: 1.5,
            shadows: DetailScreen.heroTextShadows,
          ),
        ),
      ],
    );
  }

  /// 708：多平台评分行（与首页轮播同款；桌面从 hero 移入 lead）。
  Widget _buildRatingsLine(MediaItem item) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: HeroRatingsLoader(
        query: HeroRatingQuery.fromMediaItem(item),
        service: ref.watch(heroRatingsServiceProvider),
        iconSize: 15,
        alignment: WrapAlignment.center,
        textStyle: TextStyle(
          color: HimiText.primary(context),
          fontSize: 12,
          fontWeight: FontWeight.w600,
          shadows: DetailScreen.heroTextShadows,
        ),
      ),
    );
  }

  Widget _buildMetaRow(MediaItem item,
      {bool alignCenter = true, bool onMedia = false}) {
    // 798：onMedia=true（手机 hero 图上的叠加行）恒用白系+投影；
    // false（桌面 lead/页面背景）走主题文字色（亮色深字），不再漏白。
    final primaryColor = onMedia ? Colors.white : HimiText.primary(context);
    final secondaryColor =
        onMedia ? Colors.white70 : HimiText.secondary(context);
    final textShadows = onMedia ? DetailScreen.heroTextShadows : null;
    final chips = <Widget>[];
    void gap() {
      if (chips.isNotEmpty) chips.add(const SizedBox(width: 16));
    }

    if (item.communityRating != null) {
      gap();
      chips.add(const Icon(Icons.star, size: 16, color: Colors.amber));
      chips.add(const SizedBox(width: 4));
      chips.add(Text(
        item.communityRating!.toStringAsFixed(1),
        style: TextStyle(
            color: primaryColor,
            fontWeight: FontWeight.bold,
            // 698 N10-C：等宽数字（tnum）。
            fontFeatures: [ui.FontFeature.tabularFigures()],
            shadows: textShadows),
      ));
    }
    if (item.year != null && item.year!.isNotEmpty) {
      gap();
      chips.add(Text(item.year!,
          style: TextStyle(
              color: secondaryColor,
              fontFeatures: [ui.FontFeature.tabularFigures()],
              shadows: textShadows)));
    }
    if (item.runtimeText != null) {
      gap();
      chips.add(Text(item.runtimeText!,
          style: TextStyle(
              color: secondaryColor,
              fontFeatures: [ui.FontFeature.tabularFigures()],
              shadows: textShadows)));
    }

    final video =
        _metaStreams(item).where((s) => s.type == 'Video').firstOrNull;
    final resolution = video?.resolutionShortLabel;
    if (resolution != null) {
      gap();
      chips.add(_MetaBadge(text: resolution, onMedia: onMedia));
    }
    final range = video?.hdrShortLabel;
    if (range != null && range.isNotEmpty) {
      gap();
      chips.add(_MetaBadge(text: range, onMedia: onMedia));
    }
    final size = _metaSize(item);
    if (size != null && size > 0) {
      gap();
      chips.add(Text(MediaDetailsSection.formatSize(size),
          style: TextStyle(color: secondaryColor, shadows: textShadows)));
    }

    if (chips.isEmpty) return const SizedBox.shrink();
    final row = Row(mainAxisSize: MainAxisSize.min, children: chips);
    // 710 桌面 lead：左对齐（hero 内保持居中原样）。
    if (!alignCenter) return row;
    return Center(child: row);
  }

  /// 附加信息行取数的流：电影=主条目（选中源优先）；剧集=当前选中集。
  List<MediaStream> _metaStreams(MediaItem item) {
    if (item.isSeries) {
      final ep = _targetEpisode();
      if (ep == null) return const [];
      final src = _episodeEffectiveSource(ep);
      if (src != null && src.mediaStreams.isNotEmpty) return src.mediaStreams;
      return ep.mediaStreams;
    }
    final src = _effectiveSource(item);
    if (src != null && src.mediaStreams.isNotEmpty) return src.mediaStreams;
    return item.mediaStreams;
  }

  /// 附加信息行的大小：电影=主条目（生效源优先）；剧集=当前选中集。
  int? _metaSize(MediaItem item) {
    if (item.isSeries) {
      final ep = _targetEpisode();
      if (ep == null) return null;
      final src = _episodeEffectiveSource(ep);
      final epSources = _sourcesOf(ep);
      return src?.size ??
          (epSources.isNotEmpty ? epSources.first.size : null);
    }
    final src = _effectiveSource(item);
    return src?.size ??
        (item.mediaSources.isNotEmpty ? item.mediaSources.first.size : null);
  }
}

/// 顶部附加信息徽章（分辨率简称 / 视频范围）：半透明白描边小胶囊。
class _MetaBadge extends StatelessWidget {
  final String text;
  final bool onMedia;
  const _MetaBadge({required this.text, this.onMedia = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(
            color: onMedia ? Colors.white70 : HimiText.t38(context)),
        borderRadius: BorderRadius.circular(UiTokens.radiusXs),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: onMedia ? Colors.white : HimiText.primary(context),
          fontSize: 12,
          fontWeight: FontWeight.w600,
          shadows: onMedia ? DetailScreen.heroTextShadows : null,
        ),
      ),
    );
  }
}

/// 选集面板（建房/加入资源）的结果：所选集 + 每集单选的版本。
class _EpisodePickResult {
  final List<MediaItem> episodes;
  final Map<String, String?> sourceIds;
  const _EpisodePickResult(this.episodes, this.sourceIds);
}
