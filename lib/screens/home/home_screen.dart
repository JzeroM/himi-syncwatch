import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:himi_syncwatch/services/log_service.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/widgets/empty_state.dart';
import 'package:himi_syncwatch/widgets/glass/glass_refresh_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/screens/shell/shell_nav_visibility.dart';
import 'package:himi_syncwatch/screens/shell/desktop_shell.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/screens/shell/shell_side_drawer.dart'
    show kShellDesktopBreakpoint;
import 'package:himi_syncwatch/widgets/horizontal_row_coordinator.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/widgets/tv/tv_refresh_hotkey.dart';
import 'package:himi_syncwatch/models/media_counts.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/hero_ratings_provider.dart';
import 'package:himi_syncwatch/providers/playback_report_provider.dart';
import 'package:himi_syncwatch/providers/palette_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/tmdb_provider.dart';
import 'package:himi_syncwatch/screens/home/tmdb_home_view.dart';
import 'package:himi_syncwatch/screens/cover_studio/cover_studio_sheet.dart';
import 'package:himi_syncwatch/services/cover_studio/local_library_cover_store.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/services/media_server_service.dart';
import 'package:himi_syncwatch/services/server_error_text.dart';
import 'package:himi_syncwatch/utils/emby_image_url.dart';
import 'package:himi_syncwatch/services/home_hero_cache.dart';
import 'package:himi_syncwatch/services/image_selection.dart';
import 'package:himi_syncwatch/services/media_auth_headers.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';
import 'package:himi_syncwatch/utils/motion.dart';
import 'package:himi_syncwatch/widgets/home_hero_carousel.dart';
import 'package:himi_syncwatch/widgets/continue_watching_card.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/skeleton.dart';
import 'package:himi_syncwatch/widgets/slide_hide.dart';
import 'package:himi_syncwatch/widgets/glass/scroll_glass_scope.dart';
import 'package:himi_syncwatch/widgets/hover_scroll_row.dart';
import 'package:himi_syncwatch/widgets/glass/media_context_menu.dart';
import 'package:himi_syncwatch/widgets/poster_card.dart';
import 'package:himi_syncwatch/widgets/poster_hero.dart';
import 'package:himi_syncwatch/widgets/sweep_highlight.dart';
import 'package:himi_syncwatch/widgets/server_title_dropdown.dart';
import 'package:himi_syncwatch/widgets/top_capsule_actions.dart';
import 'package:himi_syncwatch/widgets/stats_panel.dart';
import 'package:himi_syncwatch/widgets/update/update_prompt.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, this.qrScan, this.imageScan});

  /// 测试注入点：返回房间码模拟扫码结果；为 null 时走真实 `/scan` 路由。
  @visibleForTesting
  final Future<String?> Function()? qrScan;

  /// 测试注入点：Windows 图片扫码结果（见 [RoomMenuButton.imageScan]）。
  final Future<String?> Function()? imageScan;

  /// 716（W-C）测试注入点：强制启用/禁用「顶栏胶囊随滚动隐藏」。
  /// null = 按平台判定（桌面三端常驻，手机/TV 隐藏）。
  @visibleForTesting
  static bool Function()? debugCapsuleScrollHideOverride;

  /// 轮播接缝对齐层底部渐隐（v1.2.16）：层高 = 2×hero（0~0.5 为与清晰
  /// 轮播图同裁切的虚化副本，0.5 为接缝；0.5~0.73 为镜像延伸段渐隐区，
  /// 之后交叉溶解回全屏虚化氛围层）。
  @visibleForTesting
  static const LinearGradient ambientSeamFadeGradient =
      HomeHeroBackground.seamFadeGradient;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _CategoryData {
  final LibraryFolder folder;
  final List<MediaItem> items;
  _CategoryData({required this.folder, required this.items});
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  List<_CategoryData> _categories = [];
  List<LibraryFolder> _libraries = [];

  /// 「继续观看」条目（有播放进度的视频；空则不渲染该栏）。
  List<MediaItem> _resumeItems = [];

  /// 电影/电视剧/集计数（null = 未加载或加载失败，底部面板隐藏）。
  MediaCounts? _counts;
  bool _isLoading = true;
  String? _error;
  bool _initialized = false;

  /// 加载请求序号：切换/刷新并发时丢弃过期结果，防止旧数据覆盖新内容。
  int _loadSeq = 0;

  /// 788：轮播图预热延迟定时器（dispose 取消——测试环境防悬挂 Timer）。
  Timer? _heroWarmTimer;

  /// 789：本次轮播是否来自磁盘缓存（媒体加载完成后据此保持展示不闪）。
  bool _heroRestored = false;

  /// 790：图片探测会话缓存（id → 挑好的宽图；miss 集合防重复探测）。
  final Map<String, _HeroWidePick?> _heroProbeCache = {};
  final Set<String> _heroProbeMiss = {};

  /// 791：手机封面探测放行集合（不重复请求）。
  final Set<String> _heroPosterOk = {};

  /// 790：桌面/TV 走宽图（只认 Backdrop），手机走封面（Primary）。
  bool get _heroWantsWide =>
      ref.read(settingsProvider).tvMode ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  /// 首页轮播候选（每次加载随机抽取，最多 6 条）。
  List<HomeHeroItem> _heroItems = [];
  int _heroIndex = 0;
  final PageController _heroController = PageController();

  /// 启动静默检查更新定时器（首屏渲染后触发，dispose 时取消）。
  Timer? _updateCheckTimer;

  /// 688：首页纵向滚动控制器。
  ///
  /// 【为什么不用 PageStorageKey】它会把偏移量持久化到磁盘 → 重启应用
  /// 后首页落在上次位置（用户反馈「初始不在开头」）。用 controller
  /// 可以精确控制：切 tab 回来时主动 jumpTo(0)。
  final ScrollController _homeScrollController = ScrollController();

  /// 703d：顶栏两胶囊（标题/搜索钮）滚动期瞬时隐藏、停止 120ms 后显示。
  /// 取代旧「轻微上移淡出」（每滚动像素重建子树 + 玻璃胶囊陪跑）。
  final ValueNotifier<bool> _capsulesVisible = ValueNotifier(true);
  Timer? _capsuleRestoreTimer;

  /// 716（W-C）：胶囊是否随滚动隐藏——**桌面三端常驻不隐藏**（用户拍板：
  /// Win/macOS/Linux 首页顶栏两胶囊滚动时保持可见）；手机/TV 沿用 703d。
  /// 判定与 main_shell `_isDesktopPlatform` 同构（平台集合一致，防漂移
  /// 见 test/home/capsule_scroll_hide_716_test.dart）。
  bool get _capsuleScrollHideEnabled {
    final override = HomeScreen.debugCapsuleScrollHideOverride;
    if (override != null) return override();
    return !(defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);
  }

  /// 688：横向栏互斥回正协调器（仅首页作用域）。
  final HorizontalRowCoordinator _rowCoordinator = HorizontalRowCoordinator();

  @override
  void dispose() {
    _homeScrollController.dispose();
    _heroWarmTimer?.cancel();
    _capsuleRestoreTimer?.cancel();
    _capsulesVisible.dispose();
    _updateCheckTimer?.cancel();
    _heroController.dispose();
    super.dispose();
  }

  /// 703d：竖向滚动即瞬时隐藏顶栏胶囊，停止 120ms 后恢复（无淡化动画）。
  /// 716（W-C）：桌面三端直接短路——胶囊常驻，滚动不隐藏。
  bool _handleCapsuleScroll(ScrollNotification notification) {
    if (!_capsuleScrollHideEnabled) return false;
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollUpdateNotification ||
        notification is OverscrollNotification) {
      _capsuleRestoreTimer?.cancel();
      if (_capsulesVisible.value) _capsulesVisible.value = false;
    } else if (notification is ScrollEndNotification) {
      _capsuleRestoreTimer?.cancel();
      _capsuleRestoreTimer = Timer(const Duration(milliseconds: 120), () {
        if (mounted) _capsulesVisible.value = true;
      });
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    // 789：启动先读盘渲染上次的轮播集（图已落盘 → 秒出，不等媒体元数据）。
    unawaited(_restoreHeroFromCache());
    _init();
    // 688：切回首页时回到顶部（用户明确要求「每次都回顶部」）。
    //
    // 监听分支代数：MainShell 切走首页时 bump(0)，回到首页时再触发一次。
    // 用 post-frame 是因为此时列表可能还没挂载。
    ref.listenManual<int>(
      shellBranchEpochProvider.select((m) => m[0] ?? 0),
      (previous, next) {
        if (previous == next) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_homeScrollController.hasClients) return;
          _homeScrollController.jumpTo(0);
        });
      },
    );
    // 检测更新（v1.2.30）：延迟 3s 避开首屏加载高峰；门槛（永不提醒 /
    // 24h 节流 / 忽略此版本）与失败静默都在 checkAndPromptUpdate 内处理。
    _updateCheckTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      unawaited(checkAndPromptUpdate(context, ref, manual: false));
    });
  }

  Future<void> _init() async {
    // 711：首屏耗时打点——「打开软件等好久」的终点通常是首页数据到位。
    final w = Stopwatch()..start();
    try {
      final authService = ref.read(embyAuthServiceProvider);
      final serverIds = await authService.listServerIds();
      LogService().log(
          'Boot', '首页 _init：读服务器列表 +${w.elapsedMilliseconds}ms'
              '（${serverIds.length} 个）');

      if (serverIds.isEmpty) {
        setState(() {
          _isLoading = false;
          _initialized = true;
        });
        return;
      }

      // 并行读取各服务器 session：顺序读在服务器多时明显拖慢首屏
      final sessions = await Future.wait(
        serverIds.map((sid) => authService.loadSession(sid)),
      );
      final savedId = await authService.loadSelectedServerId();
      // 用户自定义顺序；不在序里的（如新加的）排尾部
      final order = await authService.loadServerOrder();

      final configs = <EmbyServerConfig>[];
      final seenServerIds = <String>{};
      EmbyServerConfig? activeConfig;

      for (var i = 0; i < serverIds.length; i++) {
        final session = sessions[i];
        if (session == null) continue;
        final config = EmbyServerConfig.fromJson(session);
        if (seenServerIds.contains(config.serverId)) {
          await authService.deleteSession(serverIds[i]);
          continue;
        }
        seenServerIds.add(config.serverId);
        configs.add(config);
        if (activeConfig == null || config.id == savedId) {
          activeConfig = config;
        }
      }

      if (order.isNotEmpty) {
        final rank = <String, int>{
          for (var i = 0; i < order.length; i++) order[i]: i
        };
        final sorted = [...configs]..sort((a, b) {
            final ra = rank[a.id] ?? order.length;
            final rb = rank[b.id] ?? order.length;
            if (ra != rb) return ra.compareTo(rb);
            return configs.indexOf(a).compareTo(configs.indexOf(b));
          });
        configs
          ..clear()
          ..addAll(sorted);
      }

      LogService().log('Boot',
          '首页 _init：会话/排序加载 +${w.elapsedMilliseconds}ms');
      ref.read(embyServerListProvider.notifier).setList(configs);

      if (activeConfig != null) {
        ref.read(embyConfigProvider.notifier).setConfig(activeConfig);
        // TMDB 首页不预加载 Emby 媒体，避免启动时两套首页请求互相抢带宽。
        final tmdbMode = ref.read(settingsProvider).isTmdbHome;
        // 立即结束首屏全屏转圈，媒体内容由 _loadMedia 渐进填充
        setState(() {
          _initialized = true;
          if (tmdbMode) _isLoading = false;
        });
        LogService().log(
            'Boot', '首页 _init 完成 +${w.elapsedMilliseconds}ms');
        if (!tmdbMode) unawaited(_loadMedia());
      } else {
        setState(() {
          _isLoading = false;
          _initialized = true;
        });
      }
    } catch (e) {
      // 安全存储读取/会话解析异常：不能停在永久转圈，改为错误态可重试
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _initialized = true;
        _error = _errorText(e);
      });
    }
  }

  /// 面向用户的错误文案：按异常类型分级（飞牛公网入口/网络层给明确提示）。
  static String _errorText(Object e) => serverErrorText(e);

  Future<void> _loadMedia([MediaServerService? serviceOverride, bool rotateHero = false]) async {
    final seq = ++_loadSeq;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      await _loadOnce(serviceOverride, seq, rotateHero: rotateHero);
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = _errorText(e);
        _isLoading = false;
      });
    }
  }

  /// 单次加载；首次失败自动短退避重试一次，二次仍失败则抛出交给
  /// [_loadMedia] 展示错误态（v1.2.19：失败不再静默成空白）。
  Future<void> _loadOnce(
    MediaServerService? serviceOverride,
    int seq, {
    int attempt = 0,
    bool rotateHero = false,
  }) async {
    final MediaServerService embyService =
        serviceOverride ?? ref.read(mediaServerProvider);
    try {
      // 库列表与计数并发发起；计数到齐后单独填充统计面板，不阻塞首屏
      final libsFuture = embyService.getLibraries();
      unawaited(embyService.getItemCounts().then((counts) {
        if (!mounted || seq != _loadSeq) return;
        setState(() => _counts = counts);
      }).catchError((_) {}));
      // 继续观看（不阻塞首屏）
      unawaited(embyService.getResumeItems().then((items) {
        if (!mounted || seq != _loadSeq) return;
        _logResumeProgress(items);
        setState(() => _resumeItems = items);
      }).catchError((_) {}));
      final libs = await libsFuture;

      // 每库并发取内容；哪个先回就先追加哪个分类，首屏尽快出内容。
      // slots 按库顺序占位，避免乱序返回打乱服务端排序。
      final slots = List<_CategoryData?>.filled(libs.length, null);
      final futures = <Future<void>>[
        for (var i = 0; i < libs.length; i++)
          embyService
              .getItems(
            parentId: libs[i].id,
            limit: 20,
            includeItemTypes: 'Movie,Series',
            fields:
                'ImageTags,BackdropImageTags,PrimaryImageAspectRatio,ProductionYear,CommunityRating,CriticRating,CustomRating,IndexNumber,Genres,UserData,Overview,ProviderIds',
            // DateLastContentAdded：剧集有新集数入库时 Series 的该字段会
            // 更新，更新过的剧集能浮到最前；DateCreated 是系列首次入库
            // 时间，新集不会变——表现为"更新了还排在后面"
            sortBy: 'DateLastContentAdded',
            sortOrder: 'Descending',
          )
              .then((items) {
            if (!mounted || seq != _loadSeq) return;
            slots[i] = _CategoryData(folder: libs[i], items: items);
            _applyCategories(libs, slots);
          }),
      ];
      await Future.wait(futures);

      if (!mounted || seq != _loadSeq) return;
      // 兜底：库为空或全部同步完成时确保转圈结束
      if (_isLoading) setState(() => _isLoading = false);
      // 790：库齐了再解析轮播（探测挑图/缓存/换组），不阻塞分类先出。
      await _resolveHeroes(rotateHero: rotateHero);
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      if (attempt == 0) {
        // 自动重试一次：短退避后重跑（首次失败常为瞬时网络抖动）
        await Future<void>.delayed(const Duration(milliseconds: 800));
        if (!mounted || seq != _loadSeq) return;
        await _loadOnce(serviceOverride, seq, attempt: 1, rotateHero: rotateHero);
        return;
      }
      rethrow;
    }
  }

  /// 只刷新「继续观看」栏（不触发整页 loading，避免闪转圈）。
  Future<void> _refreshResume() async {
    final seq = _loadSeq;
    try {
      final items = await ref.read(mediaServerProvider).getResumeItems();
      if (!mounted || seq != _loadSeq) return;
      _logResumeProgress(items);
      setState(() => _resumeItems = items);
    } catch (_) {}
  }

  /// 752：媒体库封面工作室入口（每库独立）。返回后若封面有变，
  /// 本地覆盖重新映射到媒体库栏。
  ///
  /// 753 P1：玻璃菜单 pop 转场（220ms）完成后再开弹层，避开同帧
  /// pop/push 路由呈现竞态（Windows「点击即挂」根因嫌疑）；防重入锁
  /// 防双事件重复 push 搞乱路由栈。
  bool _coverStudioOpening = false;

  Future<void> _openCoverStudio(LibraryFolder lib) async {
    if (_coverStudioOpening) {
      LogService().log('Cover', '入口防重入：忽略重复点击');
      return;
    }
    _coverStudioOpening = true;
    try {
      final server = ref.read(embyConfigProvider);
      if (server == null) return;
      LogService().log('Cover', '入口点击：${lib.name}（延时 260ms 避开菜单转场）');
      await Future<void>.delayed(const Duration(milliseconds: 260));
      if (!mounted) return;
      final changed = await showCoverStudioSheet(
        context,
        library: lib,
        server: server,
        service: ref.read(mediaServerProvider),
      );
      if (changed == true && mounted) {
        // 762 M5：设为封面成功 → 对应库卡一次高光扫过（确认瞬间点缀）。
        CoverSweep.request(lib.id);
        setState(() {
          _libraries = [
            for (final l in _libraries)
              LocalLibraryCoverStore.applyTo(l, server.id),
          ];
        });
      }
    } catch (e) {
      LogService().log('Cover', '入口异常：$e');
    } finally {
      _coverStudioOpening = false;
    }
  }

  /// 704：续看进度诊断（debug 包输出——真机跑一次即知 pct/pos/run 三元组
  /// 实况；release 零开销）。
  void _logResumeProgress(List<MediaItem> items) {
    assert(() {
      for (final it in items) {
        debugPrint(
            'RSM ${it.id} pct=${it.playedPercentage} posMs=${it.playbackPositionMs} '
            'runTicks=${it.runTimeTicks} '
            'srcRun=${it.mediaSources.isEmpty ? null : it.mediaSources.first.runTimeTicks}');
      }
      return true;
    }());
  }

  /// 按当前已返回的 [slots] 重建分类与媒体库栏（过滤空库、保持服务端排序），
  /// 首个分类到达即结束转圈。
  void _applyCategories(List<LibraryFolder> libs, List<_CategoryData?> slots) {
    final categories = [
      for (final s in slots)
        if (s != null && s.items.isNotEmpty) s,
    ];
    final nonEmptyIds = {for (final c in categories) c.folder.id};
    // 752：本地自定义封面优先于服务端封面（工作室「设为封面（本机）」产物）。
    final serverId = ref.read(embyConfigProvider)?.id;
    setState(() {
      _categories = categories;
      _libraries = [
        for (final lib in libs)
          if (nonEmptyIds.contains(lib.id))
            serverId == null ? lib : LocalLibraryCoverStore.applyTo(lib, serverId),
      ];
      _isLoading = false;
    });
  }

  /// 789：启动先读盘渲染上次的轮播集——媒体元数据还没加载完就先出图
  ///（图片上次已由 `CachedNetworkImageProvider` 落盘，零网络）。
  /// 790：解析轮播——候选池 → 探测挑图（分辨率/压缩质量）→ 决定展示集合
  ///（启动保持缓存组 / 手动刷新换新组）→ 为下一次启动抽新集合并
  /// **先持久化**，再后台预热图片。
  Future<void> _resolveHeroes({required bool rotateHero}) async {
    if (_categories.isEmpty) return;
    final rawPool = _heroPool(_categories);
    final qualified = await _resolveQualifiedHeroItems(rawPool);
    if (!mounted) return;
    final poolIds = {for (final h in qualified) h.id};
    final cachedValid = _heroItems
        .where((h) => h.id != null && poolIds.contains(h.id))
        .toList(growable: false);
    final currentIds =
        _heroItems.map((e) => e.id).whereType<String>().toSet();
    final List<HomeHeroItem> heroItems;
    if (rotateHero) {
      // 手动刷新 → 立即换一组（排除当前展示的）。
      heroItems = _pickFromQualified(qualified, exclude: currentIds);
    } else if (_heroRestored && cachedValid.length >= 3) {
      // 启动读盘那组仍合格 → 保持展示（不闪不换）。
      heroItems = cachedValid;
    } else {
      heroItems = _pickFromQualified(qualified);
    }
    LogService().log('Hero',
        '候选池 ${rawPool.length} → 合格 ${qualified.length}，展示 ${heroItems.length}（换组=$rotateHero）');
    setState(() {
      _heroItems = heroItems;
      if (_heroIndex >= heroItems.length) _heroIndex = 0;
    });
    _enrichHeroBackdrops();
    // 为下一次启动抽新集合（排除本次展示的）→ 先写盘再后台预热。
    final nextHero = _pickFromQualified(
      qualified,
      exclude: {
        for (final h in heroItems)
          if (h.id != null) h.id!,
      },
    );
    _persistNextHeroSet(nextHero, showHeroItems: heroItems);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _heroController.hasClients &&
          (_heroController.page ?? 0) != 0) {
        _heroController.jumpToPage(0);
      }
    });
  }

  /// 791：解析候选池——年份过滤 → 宽图分档（4K/FHD/未知）或手机封面校验
  /// → 封面兜底（保证轮播不消失）。
  ///
  /// 预算：最多探 [probeBudget] 条、收 [maxPick] 条（避免大库逐项请求）；
  /// 探测**分批并发**（每批 [concurrency] 条）——串行 24×6s 会把首页轮播
  /// 拖到几分钟，公网上尤其致命。结果按 id 会话内缓存。
  Future<List<HomeHeroItem>> _resolveQualifiedHeroItems(
    List<MediaItem> rawPool,
  ) async {
    if (rawPool.isEmpty) return const [];
    final wide = _heroWantsWide;
    // 791：年份硬门槛（<1970 或缺失不进轮播）；兜底阶段才放行。
    final yearOk = [
      for (final m in rawPool)
        if (_passesHeroYear(m)) m,
    ];
    final base = yearOk.isEmpty ? rawPool : yearOk;
    final shuffled = [...base]..shuffle();
    final candidates = shuffled.take(probeBudget).toList(growable: false);
    final out = <HomeHeroItem>[];
    final testing = Platform.environment['FLUTTER_TEST'] == 'true';
    if (testing) {
      // 测试环境无真实网络：按既有字段放行（守卫测试不依赖探测）。
      for (final m in candidates) {
        out.add(HomeHeroItem.fromMediaItem(m));
        if (out.length >= maxPick) break;
      }
      return out;
    }
    if (wide) {
      for (var i = 0;
          i < candidates.length && out.length < maxPick;
          i += concurrency) {
        final batch =
            candidates.skip(i).take(concurrency).toList(growable: false);
        final picks = await Future.wait(batch.map(_probeWideUrl));
        for (var k = 0; k < batch.length; k++) {
          final pick = picks[k];
          if (pick == null) continue; // 真无 Backdrop（或确定不合格）→ 跳过
          out.add(HomeHeroItem.fromMediaItem(
            batch[k],
            heroWideUrl: pick.url,
            heroTier: pick.tier,
          ));
          if (out.length >= maxPick) break;
        }
      }
    } else {
      for (var i = 0;
          i < candidates.length && out.length < maxPick;
          i += concurrency) {
        final batch =
            candidates.skip(i).take(concurrency).toList(growable: false);
        final oks = await Future.wait(batch.map(_probeMobilePosterOk));
        for (var k = 0; k < batch.length; k++) {
          if (!oks[k]) continue; // 封面不合格（低清/横图）→ 不进轮播
          out.add(HomeHeroItem.fromMediaItem(batch[k]));
          if (out.length >= maxPick) break;
        }
      }
    }
    // 791：封面兜底——合格宽图不足 [heroMinWidePool] 条（或全无）时，用
    // 有封面的条目补齐（stripBackdrop：绝不回退不合格低清 Backdrop）。
    // 这是「轮播不消失」的最后一道闸（用户拍板：宁可竖版裁切，也不要空）。
    if (out.length < heroMinWidePool) {
      final have = {for (final h in out) h.id};
      final posters = [
        for (final m in [...rawPool]..shuffle())
          if (m.posterUrl != null &&
              m.posterUrl!.isNotEmpty &&
              !have.contains(m.id))
            m,
      ];
      for (final m in posters) {
        if (out.length >= heroMinWidePool) break;
        // heroTier=9：封面兜底永远排在 4K/FHD/未知 宽图之后。
        out.add(HomeHeroItem.fromMediaItem(m,
            stripBackdrop: true, heroTier: 9));
      }
      if (posters.isNotEmpty) {
        LogService().log('Hero', '封面兜底：补入 ${out.length} 条（宽图不足）');
      }
    }
    return out;
  }

  /// 探测预算：最多探 24 条、收 12 条、每批 6 条并发。
  static const int probeBudget = 24;
  static const int maxPick = 12;
  static const int concurrency = 6;

  /// 791：合格宽图少于该条数时用封面兜底（保证轮播不空）。
  static const int heroMinWidePool = 3;

  /// 791：轮播年份硬门槛——<1970 或年份缺失不进轮播。
  static const int heroMinYear = 1970;

  /// 791：软偏好窗口——优先近 20 年（不足才下探更老）。
  static int get heroRecentFloor => DateTime.now().year - 20;

  static bool _passesHeroYear(MediaItem m) {
    final y = int.tryParse(m.year ?? '');
    return y != null && y >= heroMinYear;
  }

  /// 791：宽图探测——`GET /Items/{id}/Images` → 只认 Backdrop 的
  /// 4K(3840×2160)/FHD(1920×1080) 两档（尺寸未知降权保留）；探测不可用
  /// （飞牛/空数组/异常）回退 `ImageTags` 的 Backdrop（按未知档保留）。
  Future<_HeroWidePick?> _probeWideUrl(MediaItem item) async {
    if (_heroProbeCache.containsKey(item.id)) return _heroProbeCache[item.id];
    if (_heroProbeMiss.contains(item.id)) return null;

    _HeroWidePick? fallbackBackdrop() {
      final fb = item.backdropUrl;
      if (fb != null && fb.isNotEmpty) {
        final pick = _HeroWidePick(fb, HeroWideTier.unknown.rank);
        _heroProbeCache[item.id] = pick;
        return pick;
      }
      _heroProbeMiss.add(item.id);
      return null;
    }

    try {
      final service = ref.read(mediaServerProvider);
      final infos = await service
          .getImageInfos(item.id)
          .timeout(const Duration(seconds: 6));
      // 791：空数组/失败同样回退——不能把「探测没结果」当「没图」。
      if (infos == null || infos.isEmpty) return fallbackBackdrop();
      final pick = pickHeroImage(infos, target: HeroImageTarget.wide);
      if (pick == null) {
        _heroProbeMiss.add(item.id);
        LogService().log('Hero',
            '探测淘汰 ${item.id}：无 1920/3840 Backdrop（${infos.length} 张图）');
        return null;
      }
      final url = _heroIndexedUrl(item, pick);
      if (url == null) return fallbackBackdrop();
      final result = _HeroWidePick(url, pick.tier!.rank);
      _heroProbeCache[item.id] = result;
      LogService().log('Hero',
          '探测 ${item.id}：${pick.imageType}#${pick.imageIndex} '
          '${pick.width}x${pick.height} tier=${pick.tier!.name}');
      return result;
    } catch (e) {
      LogService().log('Hero', '探测异常 ${item.id}：$e（回退 ImageTags）');
      return fallbackBackdrop();
    }
  }

  /// 790：手机封面探测——校验 `Primary` 分辨率（≥500）与竖版比例；
  /// URL 不变（仍用 posterUrl）；探测不可用/失败按既有封面放行。
  Future<bool> _probeMobilePosterOk(MediaItem item) async {
    if (_heroPosterOk.contains(item.id)) return true;
    if (_heroProbeMiss.contains(item.id)) return false;
    try {
      final service = ref.read(mediaServerProvider);
      final infos = await service
          .getImageInfos(item.id)
          .timeout(const Duration(seconds: 6));
      if (infos == null || infos.isEmpty) return true;
      final pick = pickHeroImage(infos, target: HeroImageTarget.portrait);
      if (pick == null) {
        _heroProbeMiss.add(item.id);
        return false;
      }
      _heroPosterOk.add(item.id);
      return true;
    } catch (_) {
      return true;
    }
  }

  /// 791：探测结果拼成带索引的宽图 URL。
  ///
  /// 关键：**清掉列表档的尺寸参数**（`backdropUrl` 是 `maxHeight=400` 的
  /// 小图，残留会把满屏 hero 压到 400 高 → 必糊），并对齐该索引的
  /// `backdropTags[N]`——服务端换图换 tag，客户端旧缓存即失效。
  /// 尺寸由渲染/预热层按当前物理宽统一补（`embyImageUrlForSlot` 见 tag
  /// 自动补 `maxWidth`），窗口缩放也能自适应。
  String? _heroIndexedUrl(MediaItem item, HeroImagePick pick) {
    final base = item.backdropUrl ?? item.posterUrl;
    if (base == null || base.isEmpty) return null;
    final uri = Uri.tryParse(base);
    if (uri == null) return null;
    final newPath = uri.path.replaceFirst(
      RegExp(r'/Images/[^/]+$'),
      '/Images/${pick.imageType}/${pick.imageIndex}',
    );
    if (newPath == uri.path) return null; // 非 Emby 图像路径形态
    final q = Map<String, String>.from(uri.queryParameters);
    for (final k in [
      'maxWidth',
      'maxHeight',
      'width',
      'height',
      'quality',
      'tag',
    ]) {
      q.remove(k);
    }
    final tags = item.backdropTags;
    final tag = pick.imageIndex >= 0 && pick.imageIndex < tags.length
        ? tags[pick.imageIndex]
        : null;
    if (tag != null && tag.isNotEmpty) {
      q['tag'] = tag;
    } else {
      // 无对齐 tag：直接按槽位上限请求（服务端缩放），避免拉原图。
      q['maxWidth'] = '${embyImageSlotWidth(EmbyImageSlot.hero, 1280, 3)}';
      q['quality'] = '100';
    }
    return uri.replace(path: newPath, queryParameters: q).toString();
  }

  /// 791：从合格集合抽 [take] 条，规则：
  /// 1. 按档位升序（4K → FHD → 尺寸未知 → 封面兜底）；
  /// 2. 档内「近 20 年优先」，同年随机；
  /// 3. [exclude] 保证轮换（排除刚展示过的，不足才补齐）。
  static List<HomeHeroItem> _pickFromQualified(
    List<HomeHeroItem> qualified, {
    Set<String>? exclude,
    int take = 6,
  }) {
    if (qualified.isEmpty) return const [];
    final fresh = [
      for (final h in qualified)
        if (exclude == null || h.id == null || !exclude.contains(h.id)) h,
    ];
    final picked = <HomeHeroItem>[];
    void pump(List<HomeHeroItem> pool) {
      if (picked.length >= take) return;
      final byTier = <int, List<HomeHeroItem>>{};
      for (final h in pool) {
        byTier.putIfAbsent(h.heroTier, () => []).add(h);
      }
      final tiers = byTier.keys.toList()..sort();
      for (final tier in tiers) {
        if (picked.length >= take) return;
        final group = byTier[tier]!;
        final recent = [
          for (final h in group)
            if (_isRecentHeroYear(h.year)) h,
        ]..shuffle();
        final older = [
          for (final h in group)
            if (!_isRecentHeroYear(h.year)) h,
        ]..shuffle();
        for (final h in [...recent, ...older]) {
          if (picked.length >= take) return;
          picked.add(h);
        }
      }
    }

    pump(fresh);
    if (picked.length < take) {
      // 候选不足：允许重复（从全集补齐，仍按档位/年份偏好）。
      final rest = [
        for (final h in qualified)
          if (!picked.any((p) => p.id == h.id)) h,
      ];
      pump(rest);
    }
    return picked;
  }

  /// 791：是否落在「近 20 年」软偏好窗口内（年份缺失视为不优先）。
  static bool _isRecentHeroYear(String? year) {
    final y = int.tryParse(year ?? '');
    return y != null && y >= heroRecentFloor;
  }

  /// 790：为下一次启动准备并**立即持久化**新集合（先存后热）。
  void _persistNextHeroSet(
    List<HomeHeroItem> next, {
    required List<HomeHeroItem> showHeroItems,
  }) {
    if (next.isEmpty) return;
    final payload = next.map((e) => e.toCacheJson()).toList();
    unawaited(HomeHeroCache.save(payload).then((_) {
      LogService().log('Hero', '缓存已写盘（下次启动展示 ${next.length} 条）');
    }));
    _heroWarmTimer?.cancel();
    _heroWarmTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) unawaited(_warmHeroImages(showHeroItems, next));
    });
  }

  /// 790：串行预热（当前展示 + 下次集合），单张 8s 超时、去重、静默。
  Future<void> _warmHeroImages(
    List<HomeHeroItem> current,
    List<HomeHeroItem> next,
  ) async {
    if (!mounted) return;
    if (Platform.environment['FLUTTER_TEST'] == 'true') return;
    final token = ref.read(embyConfigProvider)?.accessToken ?? '';
    final width = MediaQuery.sizeOf(context).width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final wide = _heroWantsWide;
    final urls = <String>{};
    void collect(HomeHeroItem item) {
      final raw = HomeHeroCarousel.heroImageUrl(item, wide: wide);
      if (raw == null || raw.isEmpty) return;
      final sized =
          embyImageUrlForSlot(raw, EmbyImageSlot.hero, width, dpr) ?? raw;
      urls.add(sized);
    }

    for (final item in current) {
      collect(item);
    }
    for (final item in next) {
      collect(item);
    }
    for (final url in urls) {
      if (!mounted) return;
      try {
        await precacheImage(
          CachedNetworkImageProvider(url, headers: mediaAuthHeaders(url, token)),
          context,
        ).timeout(const Duration(seconds: 8));
      } catch (_) {}
    }
  }

  Future<void> _restoreHeroFromCache() async {
    try {
      final items = await HomeHeroCache.load();
      if (!mounted || items.isEmpty) return;
      final restored = <HomeHeroItem>[];
      for (final m in items) {
        final it = HomeHeroItem.fromCacheJson(m);
        if (it != null) restored.add(it);
      }
      if (!mounted || restored.isEmpty) return;
      if (!ref.read(settingsProvider).homeCarousel) return;
      setState(() {
        _heroItems = restored;
        _heroIndex = 0;
        _heroRestored = true;
      });
    } catch (_) {}
  }

  /// 轮播横图补齐（700）：飞牛列表行无 `backdrops` 键 → hero 回退竖海报
  /// （?w=400 放大满屏发糊）。对缺横图的 hero 项异步拉**轻详情**（飞牛只取
  /// 详情 JSON，不走 play_info/stream/list）补 backdrop，就绪后原位替换
  /// 刷新；失败静默保留竖图（不阻塞首屏、不弹错）。
  ///
  /// 仅飞牛（该数据缺口是 fnOS 专属；Emby 列表行自带横图，零行为变化）。
  void _enrichHeroBackdrops() {
    if (ref.read(embyConfigProvider)?.serverType != ServerTypes.fnos) return;
    final service = ref.read(mediaServerProvider);
    for (final h in _heroItems) {
      if (h.backdropUrl != null && h.backdropUrl!.isNotEmpty) continue;
      final payload = h.payload;
      if (payload is! MediaItem) continue;
      final targetId = payload.id;
      unawaited(service.getItemDetails(targetId, light: true).then((d) {
        if (!mounted || d == null) return;
        final bd = d.backdropUrl;
        if (bd == null || bd.isEmpty) return;
        final idx = _heroItems.indexWhere((x) {
          final p = x.payload;
          return p is MediaItem && p.id == targetId;
        });
        if (idx < 0) return;
        setState(() {
          _heroItems = [..._heroItems]..[idx] = HomeHeroItem.fromMediaItem(d,
              payload: payload);
        });
      }).catchError((_) {}));
    }
  }

  /// 791：轮播候选池——宽图模式（桌面/TV）把**有 Backdrop** 的条目排前，
  /// 手机模式把**有封面**的条目排前；其余条目仍保留（探测/封面兜底要用，
  /// 否则「库最新条目都没 Backdrop」时轮播会直接消失）。
  List<MediaItem> _heroPool(List<_CategoryData> categories) {
    final wide = _heroWantsWide;
    final pool = <MediaItem>[];
    final seen = <String>{};
    for (final category in categories) {
      for (final item in category.items) {
        if (!seen.add(item.id)) continue;
        final hasWide =
            item.backdropUrl != null && item.backdropUrl!.isNotEmpty;
        final hasPoster = item.posterUrl != null && item.posterUrl!.isNotEmpty;
        if (wide ? (hasWide || hasPoster) : hasPoster) pool.add(item);
      }
    }
    if (wide) {
      pool.sort((a, b) {
        final aWide = a.backdropUrl != null && a.backdropUrl!.isNotEmpty;
        final bWide = b.backdropUrl != null && b.backdropUrl!.isNotEmpty;
        if (aWide == bWide) return 0;
        return aWide ? -1 : 1;
      });
    }
    return pool;
  }

  @override
  Widget build(BuildContext context) {
    // 服务器在「Emby服务器」标签页切换 / 增删后，重新加载首页媒体
    ref.listen<EmbyServerConfig?>(embyConfigProvider, (prev, next) {
      if (!_initialized || next == null || identical(prev, next)) return;
      if (ref.read(settingsProvider).isTmdbHome) return;
      // 显式用新配置构建服务：listen 回调先于 embyServiceProvider 失效执行，
      // 此刻 ref.read(embyServiceProvider) 拿到的仍是旧实例（切换竞态根因）
      _loadMedia(ref.read(mediaServerFactoryProvider)(next));
    });
    // 从 TMDB 首页切回服务器首页时才加载 Emby 媒体（启动时已按模式跳过）。
    ref.listen<bool>(
      settingsProvider.select((s) => s.isTmdbHome),
      (prev, next) {
        if (prev == true && !next && _initialized) {
          unawaited(_loadMedia());
        }
      },
    );
    // 续播相关操作（播放停止/标记已观看）后即时刷新「继续观看」栏
    ref.listen<int>(resumeRevisionProvider, (_, __) => _refreshResume());

    // TV 模式：标题/房间/搜索全部上移到壳层顶部导航，首页自身不渲染顶栏
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));

    // 802：骨架屏（hero 同高 + 横栏/网格）替代整屏转圈——形状预告布局。
    if (!_initialized && _heroItems.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: _HomeSkeleton(tvMode: tvMode),
      );
    }

    final hasServer = ref.watch(embyConfigProvider)?.isAuthenticated == true;
    final tmdbMode = ref.watch(settingsProvider.select((s) => s.isTmdbHome));

    // 「重播」乐观隐藏：点重播即从继续观看栏移除，服务器真相回来后交回
    final hiddenResume = ref.watch(resumeOptimisticHiddenProvider);
    final resumeVisible =
        _resumeItems.where((e) => !hiddenResume.contains(e.id)).toList();

    // 主题色三段渐变背景（null 时保持应用底色）
    final base = Theme.of(context).scaffoldBackgroundColor;

    // 首页轮播：开关开启且有候选时，顶部英雄区 + 虚化海报背景
    // 729：TV 也启用（与 Windows 一致）。
    final homeCarouselEnabled = ref.watch(
          settingsProvider.select((s) => s.homeCarousel),
        ) &&
        !tmdbMode;
    final showHero = homeCarouselEnabled && _heroItems.isNotEmpty;
    final heroIndex =
        _heroItems.isEmpty ? 0 : _heroIndex.clamp(0, _heroItems.length - 1);
    // 700（背景方案换代）：全局氛围色源 = 轮播当前项（背景图优先、竖图
    // 兜底；返回首页自动重写——详情页写过色源也无缝接回）。
    if (_heroItems.isNotEmpty) {
      final hero = _heroItems[heroIndex];
      final payload = hero.payload;
      final id = payload is MediaItem ? payload.id : hero.title;
      final url = HomeHeroCarousel.heroImageUrl(hero, wide: tvMode);
      final current = ref.read(ambientArtworkProvider);
      if (current?.id != id) {
        // build 中不可同步写 provider——挂到帧末执行。
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ref.read(ambientArtworkProvider.notifier).state = (id: id, url: url);
          }
        });
      }
    }
    // 698：轮播/详情页海报高度单源（屏高 × 0.55，钳位 300~640）。
    final heroHeight = tvMode
        ? HomeHeroCarousel.carouselHeightOfLean(context)
        : HomeHeroCarousel.carouselHeightOf(context);

    // 是否有可展示媒体内容：库/分类/续播/轮播任一非空。仅计数到位不算内容。
    final hasContent = _categories.isNotEmpty ||
        _libraries.isNotEmpty ||
        resumeVisible.isNotEmpty ||
        showHero;

    final errorView = EmptyStateWidget(
      icon: Icons.cloud_off,
      title: '加载失败',
      subtitle: _error,
      // TV 模式不放置可聚焦按钮：居中按钮在方向键遍历中其正上方无
      // 焦点候选，按上键会让焦点丢失（焦点环消失）。TV 端改用顶栏
      // 服务器下拉切换/重载恢复。
      actionLabel: tvMode ? null : '重试',
      actionKey: const Key('homeRetryButton'),
      onAction: _loadMedia,
    );

    // 真空态（服务器正常但无媒体库/内容）：与「加载失败」区分文案，
    // 提供可点/可聚焦的「刷新」按钮恢复。不用 ListView 包裹，避免在 TV 上
    // 竖向滚动容器吞掉方向键、卡住焦点环。
    final emptyView = EmptyStateWidget(
      icon: Icons.inbox_outlined,
      title: '暂无内容',
      subtitle: '媒体库为空，或内容尚未同步',
      actionLabel: tvMode ? null : '刷新',
      actionKey: const Key('homeEmptyRefreshButton'),
      onAction: _loadMedia,
    );

    final content = tmdbMode
        ? TvRefreshHotkey(
            onRefresh: () => refreshTmdbHome(ref),
            child: const TmdbHomeView(),
          )
        : _error != null
            ? errorView
            : !hasServer
                ? const _EmptyState()
                : _isLoading
                    ? _HomeSkeleton(tvMode: tvMode)
                    : !hasContent
                        ? emptyView
                        : TvRefreshHotkey(
                            onRefresh: () => _loadMedia(null, true),
                            child: GlassRefreshIndicator(
                              onRefresh: () => _loadMedia(null, true),
                              // 697：列表外层挂滚动状态广播——滚动中把列表内
                              // 玻璃项降级为纯色，停止 120ms 后恢复真折射。
                              //
                              // 【为什么之前是空转】687 建好了
                              // `ScrollGlassScope` / `degradeWhileScrolling`
                              // 两个零件，但**从未接线**：scope 没实例化、
                              // 开关没传 true → `ScrollGlassIndicator.of` 恒为
                              // false，滚动时玻璃仍每帧真折射（当初定位的
                              // 卡顿主因其实没修上）。
                              child: ScrollGlassScope(
                                child: ListView.builder(
                                  // 688：用页面级 controller 代替 PageStorageKey
                                  // ——后者会把滚动位置**跨启动持久化**，导致
                                  // 打开软件时首页不在开头（用户反馈）。
                                  controller: _homeScrollController,
                                  // 688：从 600 降到 250——过大的预渲染反而
                                  // 增加单帧布局开销，滚动发涩。
                                  // ignore: deprecated_member_use
                                  cacheExtent: 250,
                                  padding: EdgeInsets.only(
                                    // 轮播英雄区自带顶部出血；否则预留 AppBar/壳层顶栏
                                    top: showHero
                                        ? 0
                                        : (tvMode
                                            ? 12
                                            : GlassConfig.topInsetOf(context)),
                                    bottom: GlassConfig.bottomReserveOf(context),
                                  ),
                                  itemCount: _categories.length +
                                      (_libraries.isNotEmpty ? 1 : 0) +
                                      (resumeVisible.isNotEmpty ? 1 : 0) +
                                      (_counts != null ? 1 : 0) +
                                      (showHero ? 1 : 0),
                                  itemBuilder: (context, index) {
                                    // 687：每项独立图层——滚动时只移动合成层，
                                    // 不重绘内容（玻璃/阴影项尤其明显）。
                                    final item = _buildHomeItem(
                                      context,
                                      index,
                                      showHero: showHero,
                                      heroHeight: heroHeight,
                                      resumeVisible: resumeVisible,
                                    );
                                    // 786：轮播全宽出血；其余行恢复到左右安全
                                    // 轨道内（胶囊常驻也不遮挡内容）。
                                    final isHero = showHero && index == 0;
                                    final rail = (!isHero &&
                                            _desktopShellChromeActive(context))
                                        ? DesktopShellLayout.railWidth
                                        : 0.0;
                                    return RepaintBoundary(
                                      child: rail > 0
                                          ? Padding(
                                              padding: EdgeInsets.symmetric(
                                                  horizontal: rail),
                                              child: item,
                                            )
                                          : item,
                                    );
                                  },
                                ),
                              ),
                            ),
                          );

    return NotificationListener<ScrollNotification>(
      onNotification: _handleCapsuleScroll,
      child: _buildHomeScaffold(
      tvMode: tvMode,
      // 688：横向栏互斥回正作用域——首页内的所有 HoverScrollRow
      // 共享一个协调器：滚 B 栏时 A 栏自动滑回开头。
      content: HorizontalRowCoordinatorScope(
        coordinator: _rowCoordinator,
        child: content,
      ),
      showHero: showHero,
      heroHeight: heroHeight,
      base: base,
      heroIndex: heroIndex,
      ),
    );
  }

  /// 687：首页列表单项（原 itemBuilder 内联体抽出，便于统一包
  /// [RepaintBoundary]）。
  Widget _buildHomeItem(
    BuildContext context,
    int index, {
    required bool showHero,
    required double heroHeight,
    required List<MediaItem> resumeVisible,
  }) {
    if (showHero && index == 0) {
      final tv = ref.read(settingsProvider).tvMode;
      void openCurrentHero() {
        if (_heroItems.isEmpty) return;
        final item =
            _heroItems[_heroIndex.clamp(0, _heroItems.length - 1)];
        final media = item.payload;
        if (media is MediaItem) {
          context.push('/detail/${media.id}');
        }
      }

      final carousel = HomeHeroCarousel(
        items: _heroItems,
        controller: _heroController,
        height: heroHeight,
        ratingsService: ref.watch(heroRatingsServiceProvider),
        // 729：TV 宽屏 + 稳妥轻量（16:9 横图、无逐帧视差、8s 切换）。
        wide: tv,
        lean: tv,
        // 792：5s 被嫌「切太快」→ 全平台统一 8s（用户拍板），与 TV 同节奏。
        interval: const Duration(seconds: 8),
        onPageChanged: (i) => setState(() => _heroIndex = i),
        onTap: (item) {
          final media = item.payload;
          if (media is MediaItem) {
            context.push('/detail/${media.id}');
          }
        },
      );
      if (!tv) return carousel;
      // 755 P2/P3：TV 遥控轮播可聚焦——左右键换页（拦截防 PageView 吞键
      // 卡焦点环）、OK 进当前 hero 详情、聚焦即页面回正（完整轮播可见）。
      return TvFocusable(
        key: const ValueKey('heroCarouselFocus'),
        radius: 8,
        scale: 1.0,
        onTap: openCurrentHero,
        onFocusChange: (gained) {
          if (!gained) return;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_homeScrollController.hasClients) return;
            _homeScrollController.animateTo(
              0,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
            );
          });
        },
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            _heroController.previousPage(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
            );
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            _heroController.nextPage(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
            );
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: carousel,
      );
    }
    var i = index - (showHero ? 1 : 0);
    // 698：「继续观看」提到「媒体库」上方（用户拍板调序）。
    if (resumeVisible.isNotEmpty) {
      if (i == 0) {
        return _ContinueWatchingBar(
          items: resumeVisible,
          onOpen: (item) {
            // 集条目 → 剧详情页 + 定位到该集
            if (item.isEpisode &&
                item.seriesId != null) {
              context.push(
                  '/detail/${item.seriesId}?episode=${item.id}');
            } else {
              context.push('/detail/${item.id}');
            }
          },
          onItemLongPress: (item, rect) =>
              showResumeCardMenu(
                  context, ref, item, rect),
        );
      }
      i--;
    }
    if (_libraries.isNotEmpty) {
      if (i == 0) {
        return _LibraryBar(
          libraries: _libraries,
          onOpen: (lib) => context.push(
            '/category/${lib.id}?name=${Uri.encodeComponent(lib.name)}&type=${lib.collectionType}',
          ),
          // 752：长按 → 「自定义封面」工作室（各库独立）。
          onCustomCover: (lib, rect) => showLibraryCoverMenu(
            context,
            rect,
            () => _openCoverStudio(lib),
          ),
        );
      }
      i--;
    }
    if (i < _categories.length) {
      final cat = _categories[i];
      return _CategorySection(
        category: cat,
        onViewAll: () => context.push(
          '/category/${cat.folder.id}?name=${Uri.encodeComponent(cat.folder.name)}&type=${cat.folder.collectionType}',
        ),
        onItemTap: (item) =>
            context.push('/detail/${item.id}'),
        onItemLongPress: (item, rect) =>
            showPosterCardMenu(
                context, ref, item, rect),
      );
    }
    // 列表收尾：媒体统计面板（计数加载成功才渲染）
    return StatsPanel(
      key: const ValueKey('statsPanel'),
      counts: _counts!,
    );
  }

  /// 784：桌面沉浸式壳是否接管顶栏/导航（非房间 + Windows + 桌面宽度）。
  bool _desktopShellChromeActive(BuildContext context) =>
      WindowControls.isSupported &&
      WindowControls.frameless.value &&
      MediaQuery.sizeOf(context).width >= kShellDesktopBreakpoint;

  /// 687：首页 Scaffold（原 build 尾部内联体抽出）。
  Widget _buildHomeScaffold({
    required bool tvMode,
    required Widget content,
    required bool showHero,
    required double heroHeight,
    required Color base,
    required int heroIndex,
  }) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      // 784：桌面沉浸式壳（frameless + 桌面宽度）已提供顶栏两行（服务器胶囊
      // + 搜索胶囊 + 窗口三钮），首页 AppBar 的两颗胶囊是重复来源——隐藏。
      appBar: (tvMode || _desktopShellChromeActive(context))
          ? null
          : AppBar(
              // 698 N42：顶栏左胶囊与条体左缘对齐（18，与导航条边距同源）。
              titleSpacing: 0,
              // 703e A2：左上标题胶囊随滚动隐藏（与右上搜索钮同行为）。
              title: _CapsuleScrollVisibility(
                visible: _capsulesVisible,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 18),
                    child: const ServerTitleDropdown(),
                  ),
                ),
              ),
              backgroundColor: Colors.transparent,
              elevation: 0,
              actions: [
                Padding(
                  // 698 N42：顶栏右胶囊与条体右缘对齐（18）。
                  padding: const EdgeInsets.only(right: 18),
                  child: _CapsuleScrollVisibility(
                    visible: _capsulesVisible,
                    // 704+：右上胶囊（房间+搜索）——高度与标题胶囊统一 44。
                    child: TopCapsuleActions(
                      qrScan: widget.qrScan,
                      imageScan: widget.imageScan,
                    ),
                  ),
                ),
              ],
            ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 主题色渐变基底（轮播关闭/无候选/加载失败时可见）
          AnimatedContainer(
            key: const Key('homeBackground'),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              // 698 N44：非首页同款全屏海报氛围洗（main_shell PosterBackdrop 透出）。
                  color: Colors.transparent,
            ),
          ),
          //（698 N70：blur 氛围层删——黑块根治；超大光域云雾光场
          // 接管氛围，hero 大图直接溶解进云雾。）
          content,
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    // 70X #1：统一空状态（图标 + 标题 + 副文案，图标轻微漂浮循环）。
    return const EmptyStateWidget(
      icon: Icons.dns,
      title: '暂无服务器',
      subtitle: '请到「资源」标签添加服务器',
    );
  }
}

/// 首页「媒体库」横向栏：库封面卡片按服务端排序排列，
/// 点击进入对应分类海报墙。
/// 首页「继续观看」横向栏：有播放进度的电影/集，横版卡带进度条。
class _ContinueWatchingBar extends StatelessWidget {
  const _ContinueWatchingBar({
    required this.items,
    required this.onOpen,
    this.onItemLongPress,
  });

  final List<MediaItem> items;
  final void Function(MediaItem item) onOpen;
  final void Function(MediaItem item, Rect anchor)? onItemLongPress;

  static const double _cardWidth = 170; // 703e B1：紧凑化 -15%（对标 SenPlayer）

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _RowHeader(
          title: '继续观看',
          padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
        ),
        SizedBox(
          height: ContinueWatchingCard.heightFor(_cardWidth),
          child: HoverScrollRow(
            height: ContinueWatchingCard.heightFor(_cardWidth),
            arrowAnchorHeight: ContinueWatchingCard.mediaHeightFor(_cardWidth),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              return Padding(
                padding: const EdgeInsets.only(right: 10),
                child: SizedBox(
                  width: _cardWidth,
                  // 703e T5：item 独立图层（横滑重绘隔离）。
                  child: RepaintBoundary(
                    child: ContinueWatchingCard(
                    key: ValueKey('continueCard_${item.id}'),
                    item: item,
                    width: _cardWidth,
                    onTap: () => onOpen(item),
                    onLongPress: onItemLongPress == null
                        ? null
                        : (rect) => onItemLongPress!(item, rect),
                  ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _LibraryBar extends StatelessWidget {
  const _LibraryBar({
    required this.libraries,
    required this.onOpen,
    this.onCustomCover,
  });

  final List<LibraryFolder> libraries;
  final void Function(LibraryFolder library) onOpen;

  /// 752：长按（触屏/桌面右键/TV 长按 OK）→「自定义封面」工作室入口。
  final void Function(LibraryFolder library, Rect anchor)? onCustomCover;

  /// 媒体库卡图区（海报）高度：行高 108 = 图区 82 + 间距 6 + 标题。
  /// 703e B2：紧凑化 -15%（对标 SenPlayer；原 96/126）。
  static const double _posterHeight = 82;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _RowHeader(
          title: '媒体库',
          padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
        ),
        SizedBox(
          height: 108,
          child: HoverScrollRow(
            height: 108,
            arrowAnchorHeight: _posterHeight,
            itemCount: libraries.length,
            itemBuilder: (context, index) {
              final lib = libraries[index];
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                // 752：Builder 限定卡片作用域——长按锚点 rect 必须取卡片
                // 自身 RenderBox（直接用 itemBuilder 的 context 会取到
                // 外层 SliverList）。
                child: Builder(builder: (cardCtx) {
                  return TvFocusable(
                    key: ValueKey('libraryCard_${lib.id}'),
                    onTap: () => onOpen(lib),
                    onLongPress: onCustomCover == null
                        ? null
                        : () {
                            final box =
                                cardCtx.findRenderObject() as RenderBox?;
                            if (box == null || !box.hasSize) return;
                            final rect =
                                box.localToGlobal(Offset.zero) & box.size;
                            onCustomCover!(lib, rect);
                          },
child: SweepHighlight(
                    id: lib.id,
                    child: SizedBox(
                      width: 160,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ClipRRect(
                          borderRadius: BorderRadius.circular(UiTokens.radiusMd),
                          child: SizedBox(
                            height: _posterHeight,
                            child: Builder(builder: (context) {
                              // 698 N9-F：库封面按显示大小要图（card 槽位
                              // w540/q90）+ 同宽解码——旧 maxHeight=300 小图
                              // 档被拉大 1.6~2.4× 显示（库封面糊的根因）。
                              final dpr =
                                  MediaQuery.devicePixelRatioOf(context);
                              final targetW = embyImageSlotWidth(
                                  EmbyImageSlot.card, 160, dpr);
                              // 751 P7′：飞牛库封面对齐官方（fntv-electron
                              // 同源）——`posters[]` 去重取前 3 横条拼贴
                              // （每条 cover 裁切）；Single 模式服务端已
                              // 收敛为单图。只取 posters[0] 会显示成某部
                              // 片子的海报（「错图」）；多张即拼贴呈现。
                              if (lib.posterUrls.length >= 2) {
                                return _LibraryCoverStrips(
                                  urls: lib.posterUrls,
                                  dpr: dpr,
                                );
                              }
                              return EmbyImage(
                                url: embyImageUrlForSlot(
                                        lib.posterUrl,
                                        EmbyImageSlot.card,
                                        160,
                                        dpr) ??
                                    lib.posterUrl,
                                fit: BoxFit.cover,
                                cacheWidth: targetW,
                              );
                            }),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          lib.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: HimiText.primary(context),
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  )),
                );
              }),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 媒体库封面横条拼贴（飞牛 `posters[]` 条目海报；官方 fntv-electron 语义：
/// N 条竖图并排、每条 cover 裁切、1px 缝；2 条各 1/2、3 条各 1/3。
/// 服务端（getLibraries）已去重并收敛 ≤3 张。
class _LibraryCoverStrips extends StatelessWidget {
  const _LibraryCoverStrips({required this.urls, required this.dpr});

  final List<String> urls;
  final double dpr;

  @override
  Widget build(BuildContext context) {
    final cells = urls.take(3).toList();
    final cellW = 160.0 / cells.length;
    return Row(
      children: [
        for (var i = 0; i < cells.length; i++) ...[
          if (i > 0) const SizedBox(width: 1),
          Expanded(
            child: EmbyImage(
              url: embyImageUrlForSlot(cells[i], EmbyImageSlot.card, cellW, dpr) ??
                  cells[i],
              fit: BoxFit.cover,
              cacheWidth: embyImageSlotWidth(EmbyImageSlot.card, cellW, dpr),
            ),
          ),
        ],
      ],
    );
  }
}

class _CategorySection extends StatelessWidget {
  final _CategoryData category;
  final VoidCallback onViewAll;
  final void Function(MediaItem item) onItemTap;
  final void Function(MediaItem item, Rect anchor)? onItemLongPress;

  const _CategorySection({
    required this.category,
    required this.onViewAll,
    required this.onItemTap,
    this.onItemLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _RowHeader(
          title: category.folder.name,
          onMore: onViewAll,
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        ),
        SizedBox(
          height: PosterCard.heightFor(102),
          child: HoverScrollRow(
            height: PosterCard.heightFor(102),
            arrowAnchorHeight: PosterCard.mediaHeightFor(102),
            itemCount: category.items.length,
            itemBuilder: (context, index) {
              final item = category.items[index];
              return SizedBox(
                width: 110,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: PosterCard(
                    key: ValueKey('posterCard_${item.id}'),
                    // 687：Hero 共享元素（主列表 → 详情页）
                    heroTag: posterHeroTag(item.id),
                    item: item,
                    width: 102,
                    onTap: () => onItemTap(item),
                    onLongPress: onItemLongPress == null
                        ? null
                        : (rect) => onItemLongPress!(item, rect),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 70X #6：首页行标题层次——标题加重、辅助入口「更多 →」渐显。
///
/// - 标题：18 / w800（与「更多」辅助文字拉开字重层次）；
/// - 「更多 →」：桌面鼠标端悬停（或 TV 焦点落上）渐显，手机端常显轻量版
///   （半透明常驻），保持可发现但不抢戏；
/// - 无 [onMore] 的纯标题行（继续观看/媒体库）不渲染入口，也不做交互壳。
class _RowHeader extends StatefulWidget {
  const _RowHeader({
    required this.title,
    this.onMore,
    this.padding = EdgeInsets.zero,
  });

  final String title;
  final VoidCallback? onMore;
  final EdgeInsets padding;

  @override
  State<_RowHeader> createState() => _RowHeaderState();
}

class _RowHeaderState extends State<_RowHeader> {
  bool _hovered = false;
  bool _focused = false;

  /// 悬停可用平台（桌面鼠标端）：「更多」隐藏到悬停才渐显。
  static bool get _hoverCapable =>
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  Widget build(BuildContext context) {
    final more = widget.onMore;
    final bright = _hovered || _focused;
    // 手机/TV 端常显轻量版（0.55），悬停/焦点时提到全亮。
    final base = _hoverCapable ? 0.0 : 0.55;
    return Padding(
      padding: widget.padding,
      child: more == null
          ? Text(
              widget.title,
              style: TextStyle(
                color: HimiText.primary(context),
                fontSize: UiTokens.fontTitle,
                fontWeight: UiTokens.weightTitle,
                letterSpacing: -0.2,
              ),
            )
          : TvFocusable(
              onTap: more,
              onFocusChange: (f) => setState(() => _focused = f),
              child: MouseRegion(
                onEnter: (_) => setState(() => _hovered = true),
                onExit: (_) => setState(() => _hovered = false),
                child: Row(
                  // 收缩到内容宽：否则 Row 撑满整行，焦点环横贯全屏很难看
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.title,
                      style: TextStyle(
                        color: HimiText.primary(context),
                        fontSize: UiTokens.fontTitle,
                        fontWeight: UiTokens.weightTitle,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(width: UiTokens.gapXs),
                    AnimatedOpacity(
                      duration: Motion.of(
                          context, const Duration(milliseconds: 180)),
                      opacity: bright ? 1.0 : base,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '更多',
                            style: TextStyle(
                              color: HimiText.t62(context),
                              fontSize: UiTokens.fontCaption,
                              fontWeight: UiTokens.weightBody,
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            color: HimiText.t62(context),
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// 703e A3：顶栏胶囊滑入滑出显隐（隐藏 180ms 上滑 / 出现 220ms Q 弹滑入，
/// 纯 transform 零淡化）。只作用于装饰性胶囊（标题/搜索钮），不挡手势。
class _CapsuleScrollVisibility extends StatelessWidget {
  const _CapsuleScrollVisibility({required this.visible, required this.child});

  final ValueNotifier<bool> visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: visible,
      builder: (context, show, _) => SlideHide(
        visible: show,
        hideOffset: const Offset(0, -1.2),
        child: child,
      ),
    );
  }
}

/// 791：宽图探测结果（URL + 档位）。
class _HeroWidePick {
  const _HeroWidePick(this.url, this.tier);

  final String url;

  /// [HeroWideTier.rank]（1=4K / 2=FHD / 3=尺寸未知）。
  final int tier;
}


/// 802：首页加载骨架——hero 同高占位 + 横栏/网格（桌面带胶囊安全轨道），
/// 形状预告真实布局（替代整屏转圈）。
class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton({required this.tvMode});

  final bool tvMode;

  @override
  Widget build(BuildContext context) {
    // 698：hero 高度与真实轮播单源同公式。
    final heroHeight = tvMode
        ? HomeHeroCarousel.carouselHeightOfLean(context)
        : HomeHeroCarousel.carouselHeightOf(context);
    // 786：桌面胶囊常驻时内容行落在左右安全轨道内（与真实行同规则）。
    final rail = (WindowControls.isSupported &&
            WindowControls.frameless.value &&
            MediaQuery.sizeOf(context).width >= kShellDesktopBreakpoint)
        ? DesktopShellLayout.railWidth
        : 0.0;
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      children: [
        SkeletonHero(height: heroHeight),
        const SizedBox(height: 18),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: rail),
          child: const SkeletonPosterRow(),
        ),
        const SizedBox(height: 22),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: rail),
          child: const SkeletonPosterRow(itemWidth: 150, count: 3),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
