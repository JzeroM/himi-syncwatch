import 'dart:async';
import 'package:himi_syncwatch/screens/shell/desktop_shell.dart';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/services/fntv/fntv_client.dart';
import 'package:himi_syncwatch/services/lan_config/fntv_setup_service.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/server_avatar_provider.dart';
import 'package:himi_syncwatch/providers/server_stats_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/tv_sync_provider.dart';
import 'package:himi_syncwatch/screens/settings/qr_config_screen.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/screens/servers/route_manager_sheet.dart';
import 'package:himi_syncwatch/screens/shell/shell_back_intercept_provider.dart';
import 'package:himi_syncwatch/screens/shell/shell_nav_visibility.dart';
import 'package:himi_syncwatch/models/server_route.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/services/emby_error.dart';
import 'package:himi_syncwatch/services/lan_config/emby_setup_service.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/app_toast.dart';
import 'package:himi_syncwatch/widgets/server_card.dart';
import 'package:himi_syncwatch/widgets/resource_stats_sheet.dart';
import 'package:himi_syncwatch/widgets/round_icon_button.dart';
import 'package:himi_syncwatch/widgets/server_service_settings_sheet.dart';
import 'package:himi_syncwatch/widgets/tv/tv_app_bar_icon_button.dart';
import 'package:himi_syncwatch/widgets/tv_device_sheet.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';

/// 按 serverId 去重（同服务器多 session 只展示第一个）。
List<EmbyServerConfig> _dedupServers(List<EmbyServerConfig> servers) {
  final seen = <String>{};
  final result = <EmbyServerConfig>[];
  for (final s in servers) {
    if (seen.add(s.serverId)) result.add(s);
  }
  return result;
}

/// 资源（媒体服务器）管理页（网格/列表双视图 + 拖拽排序 + 真延迟/计数）。
class ServerManagerScreen extends ConsumerStatefulWidget {
  const ServerManagerScreen({super.key});

  /// 722：非 TV 顶栏总高（圆钮行 56；分类行已移到顶栏下方内容区）。
  /// AppBar 与 body 避让共用，根治重叠。
  static const double topBarHeight = 56;

  /// 卡片「同步到 TV」图标可见性：仅手机/桌面端、开关开启、已配对、且该
  /// TV 当前在局域网被发现（在线）时显示；已配对但离线时隐藏。
  @visibleForTesting
  static bool shouldShowSyncToTvIcon({
    required bool tvMode,
    required bool tvSyncEnabled,
    required String? pairedDeviceId,
    required Set<String> onlineDeviceIds,
  }) {
    if (tvMode || !tvSyncEnabled) return false;
    final id = pairedDeviceId;
    if (id == null || id.isEmpty) return false;
    return onlineDeviceIds.contains(id);
  }

  @override
  ConsumerState<ServerManagerScreen> createState() =>
      _ServerManagerScreenState();
}

class _ServerManagerScreenState extends ConsumerState<ServerManagerScreen> {
  bool _showAddServerForm = false;

  /// 【700】待添加服务器类型（选择类型抽屉 → 表单；默认 emby）。
  String _pendingServerType = ServerTypes.emby;

  /// 721：顶栏类型 Tab 筛选（'all' = 全部；否则 [ServerTypes] 值）。
  /// 只影响下方分组列表显示，不改数据。
  String _typeFilter = 'all';

  /// 编辑目标（非空 = 内联展开编辑表单，复用添加表单）。
  EmbyServerConfig? _editingServer;

  /// TV 布局模式：正在移动的服务器 id（null = 非布局模式）。
  String? _layoutServerId;

  /// 布局模式进入时的顺序快照（返回键取消时还原）。
  List<EmbyServerConfig>? _layoutBackup;

  /// TV 整卡焦点节点：按 server.id 持有，跨列表重排/元素重建存活。
  /// 布局编辑期间焦点锁定在选中卡的这个节点上。
  final Map<String, FocusNode> _cardNodes = {};

  /// 布局模式焦点拉回是否已排队（避免 FocusManager 通知风暴重复排队）。
  bool _layoutRefocusScheduled = false;

  /// 挂载时捕获的容器（dispose 中 ref.read 非法，用它清壳层拦截器）。
  late final ProviderContainer _container;

  /// 挂载时捕获的壳层返回拦截 notifier（dispose 时容器可能已释放，
  /// 再经容器 read 会抛 "Tried to read a provider from a ProviderContainer
  /// that was already disposed"——直接持有实例清理最稳）。
  ///
  /// 【U5】**initState 显式捕获**（不能懒初始化）：测试 teardown 顺序是
  /// `container.dispose()` 先于组件 unmount——懒字段首次触碰发生在
  /// dispose 里就会在已销毁容器上 read（失败用例连锁污染的真凶）。
  ShellBackInterceptNotifier? _shellBackIntercept;

  FocusNode _cardNodeFor(String id) => _cardNodes.putIfAbsent(
        id,
        () => FocusNode(debugLabel: 'serverCard_$id'),
      );

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    // 预热拦截 notifier（见字段注释：懒初始化会在 teardown 顺序下炸）。
    _shellBackIntercept = _container.read(shellBackInterceptProvider.notifier);
    // ⋮ 操作面板开合 → 同步壳层返回拦截（面板优先于表单/布局消费返回）
    serverActionPanelOpen.addListener(_syncBackIntercept);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadStats();
      _syncTvDiscovery();
    });
  }

  /// 按当前设置启停局域网 TV 发现：仅手机/桌面端且「同步到 TV」开启时运行，
  /// 用于判定已配对 TV 是否在线（在线才显示卡片电视图标）。
  void _syncTvDiscovery() {
    if (!mounted) return;
    final tvMode = ref.read(settingsProvider.select((s) => s.tvMode));
    final enabled = ref.read(settingsProvider.select((s) => s.tvSyncEnabled));
    final notifier = ref.read(tvDiscoveryProvider.notifier);
    final shouldRun = !tvMode && enabled;
    if (shouldRun) {
      if (!notifier.isRunning) unawaited(notifier.start());
    } else {
      if (notifier.isRunning) unawaited(notifier.stop());
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_guardLayoutFocus);
    for (final node in _cardNodes.values) {
      node.dispose();
    }
    _cardNodes.clear();
    serverActionPanelOpen.removeListener(_syncBackIntercept);
    // 通知器可能已随 ProviderContainer 释放（测试 teardown：容器先于组件
    // 销毁）——已释放即无拦截可清，吞掉即可。
    try {
      _shellBackIntercept?.clear();
    } catch (_) {}
    super.dispose();
  }

  /// 布局模式焦点守卫：primary 一旦不是选中卡节点（元素重建、外部失焦、
  /// 全局 TvScopeEnter 抢焦），下一帧拉回。
  void _guardLayoutFocus() {
    if (!mounted || _layoutServerId == null || _layoutRefocusScheduled) {
      return;
    }
    final target = _cardNodes[_layoutServerId];
    if (target == null) return;
    if (FocusManager.instance.primaryFocus == target) return;
    _layoutRefocusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _layoutRefocusScheduled = false;
      _lockLayoutFocus();
    });
  }

  /// 把焦点收口到当前布局模式的选中卡（已聚焦/未挂载时安全 no-op）。
  void _lockLayoutFocus() {
    if (!mounted) return;
    final id = _layoutServerId;
    if (id == null) return;
    final target = _cardNodes[id];
    if (target == null || !target.canRequestFocus) return;
    if (FocusManager.instance.primaryFocus == target) return;
    target.requestFocus();
  }

  /// 表单/布局/⋮ 面板变化后同步壳层返回拦截：任一激活则注册，否则清空。
  ///
  /// 用 initState 捕获的 [_container]（而非 `ref`）读写 provider：本方法可能
  /// 被全局 [serverActionPanelOpen] 通知在卡片 dispose 期间同步回调，此时
  /// 本 State 的 Element 已 deactivate，`ref.read` 会抛「deactivated widget's
  /// ancestor」。
  void _syncBackIntercept() {
    if (!mounted) return;
    final notifier = _container.read(shellBackInterceptProvider.notifier);
    final active = _layoutServerId != null ||
        _showAddServerForm ||
        _editingServer != null ||
        serverActionPanelOpen.value;
    if (active) {
      notifier.register(_onBackIntercept);
    } else {
      notifier.clear();
    }
  }

  /// 壳层返回拦截：优先关 ⋮ 操作面板，其次关布局模式，再次关表单；均不活跃时放行。
  bool _onBackIntercept() {
    if (serverActionPanelOpen.value) {
      closeServerActionPanel();
      return true;
    }
    if (_layoutServerId != null) {
      _exitLayoutMode(save: false);
      return true;
    }
    if (_showAddServerForm || _editingServer != null) {
      setState(() {
        _showAddServerForm = false;
        _editingServer = null;
      });
      _setFormVisible(false);
      return true;
    }
    return false;
  }

  /// 展开/收起表单时同步底部导航显隐（表单展开算"非首页"状态）。
  void _setFormVisible(bool visible) {
    final nav = ref.read(shellNavVisibilityProvider.notifier);
    if (visible) {
      nav.hideFor(kShellNavHideForm);
    } else {
      nav.showFor(kShellNavHideForm);
    }
  }

  /// 编辑入口（v1.1.243）：非 TV 内联编辑表单；TV 走手机扫码配置。
  void _onEditServer(EmbyServerConfig server) {
    final tvMode = ref.read(settingsProvider.select((s) => s.tvMode));
    if (tvMode) {
      // 805：按服务器类型进对应独立页（飞牛 → /fntv，Emby → /emby）。
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => QrConfigScreen(
            mode: server.serverType == ServerTypes.fnos ? 'fntv' : 'emby',
          ),
        ),
      );
      return;
    }
    setState(() {
      _editingServer = server;
      _showAddServerForm = false;
    });
    _setFormVisible(true);
    _syncBackIntercept();
  }

  /// 关闭添加/编辑表单（Windows 表头关闭按钮）：丢弃未保存内容回列表。
  void _closeServerForm() {
    if (_editingServer == null && !_showAddServerForm) return;
    setState(() {
      _showAddServerForm = false;
      _editingServer = null;
    });
    _setFormVisible(false);
    _syncBackIntercept();
  }

  /// 切 tab 离开本页（epoch bump）：丢弃未保存的添加/编辑表单与布局模式。
  void _resetUnsavedOperations() {
    final hadForm = _showAddServerForm || _editingServer != null;
    final hadLayout = _layoutServerId != null;
    if (hadForm || hadLayout) {
      setState(() {
        _showAddServerForm = false;
        _editingServer = null;
        _layoutServerId = null;
        _layoutBackup = null;
      });
      if (hadForm) _setFormVisible(false);
    }
    _syncBackIntercept();
  }

  Future<void> _loadStats() async {
    final servers = _dedupServers(ref.read(embyServerListProvider));
    if (servers.isEmpty) return;
    await ref.read(serverStatsProvider.notifier).loadAll(servers);
  }

  @override
  Widget build(BuildContext context) {
    final servers = ref.watch(embyServerListProvider);
    final currentConfig = ref.watch(embyConfigProvider);
    final statsMap = ref.watch(serverStatsProvider);
    final viewMode =
        ref.watch(settingsProvider.select((s) => s.serverViewMode));
    // 扫码配置入口仅 TV 模式（遥控器无输入法）：手机/桌面走手动输入
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    // 同步到 TV 开关（设置-通用）：关闭时隐藏电视机控件
    final tvSyncEnabled =
        ref.watch(settingsProvider.select((s) => s.tvSyncEnabled));
    // 在线 TV 判定：发现服务实时维护（仅手机/桌面且开关开启时运行）
    final onlineTvIds = ref.watch(tvDiscoveryProvider).keys.toSet();

    // 设置变化 → 启停发现服务（在线判定依赖它）
    ref.listen(
      settingsProvider.select((s) => !s.tvMode && s.tvSyncEnabled),
      (previous, next) => _syncTvDiscovery(),
    );

    // 切 tab 离开本页 → 丢弃未保存的添加/编辑表单（v1.1.243）
    ref.listen(
      shellBranchEpochProvider.select((m) => m[2] ?? 0),
      (previous, next) {
        if (previous != next) _resetUnsavedOperations();
      },
    );

    final dedupedServers = _dedupServers(servers);
    // 721：顶栏类型 Tab 筛选（只影响下方分组展示，不动数据）。
    final visibleServers = _typeFilter == 'all'
        ? dedupedServers
        : dedupedServers
            .where((s) => s.serverType == _typeFilter)
            .toList();
    final layoutId = _layoutServerId;
    final editing = _editingServer;

    // 布局模式：拦截返回键取消还原（正常态放行路由返回）
    return PopScope(
      canPop: layoutId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _layoutServerId != null) {
          _exitLayoutMode(save: false);
        }
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: true,
        appBar: tvMode
            // 721 拍板「TV 版不改」：TV 保持原顶栏（遥控焦点/扫码入口不动）。
            ? AppBar(
          title: const Text('资源'),
          backgroundColor: Colors.transparent,
          elevation: 0,
          flexibleSpace: const GlassBackdrop(),
          // 布局模式下第二行按钮不参与焦点：避免方向键移动卡片时焦点逃逸到顶栏
          actions: <Widget>[
            TvAppBarIconButton(
              key: const ValueKey('serverViewToggle'),
              icon: viewMode == 'list' ? Icons.view_module : Icons.view_list,
              tooltip: viewMode == 'list' ? '网格视图' : '列表视图',
              onPressed: () => ref.read(settingsProvider.notifier).update(
                    serverViewMode: viewMode == 'list' ? 'grid' : 'list',
                  ),
            ),
            TvAppBarIconButton(
              key: const ValueKey('serverStatsRefresh'),
              icon: Icons.refresh,
              tooltip: '刷新延迟与计数',
              onPressed: _loadStats,
            ),
            // TV 设备（局域网发现/配对/推送服务器配置；仅手机/桌面端，
            // 且设置-通用「同步到 TV」开启时显示）
            if (!tvMode && tvSyncEnabled)
              TvAppBarIconButton(
                key: const ValueKey('tvDeviceButton'),
                icon: Icons.tv,
                tooltip: 'TV 设备',
                onPressed: () => showTvDeviceSheet(context),
              ),
            if (tvMode)
              TvAppBarIconButton(
                icon: Icons.qr_code_scanner,
                tooltip: '手机扫码配置',
                // 805：先选类型（Emby / 飞牛影视）再出码——两种资源服务器
                // 都有独立扫码页（遥控器无输入法，扫码是 TV 唯一入口）。
                onPressed: () => _showServerTypeSheet(forQr: true),
              ),
            // TV 不提供手动添加表单（遥控器无输入法）：走上方扫码入口
            if (!tvMode)
              TvAppBarIconButton(
                icon: _showAddServerForm ? Icons.close : Icons.add,
                tooltip: _showAddServerForm ? '取消添加' : '添加服务器',
                onPressed: () {
                  final next = !_showAddServerForm;
                  if (next) {
                    // 【700】先选服务器类型（Emby / 飞牛影视），再开表单。
                    _showServerTypeSheet();
                    return;
                  }
                  setState(() {
                    _showAddServerForm = false;
                  });
                  _setFormVisible(false);
                  _syncBackIntercept();
                },
              ),
          ]
              .map((w) => _layoutServerId != null ? ExcludeFocus(child: w) : w)
              .toList(),
              )
            // 721 顶栏重设计（非 TV）：圆钮行 + 居中标题 + 类型 Tab 行。
            // 图标沿用现有的（视图切换/刷新/TV 设备/添加），仅换按钮形态；
            // 「添加」为主题色实心圆（主操作）。
            : AppBar(
                automaticallyImplyLeading: false,
                titleSpacing: 0,
                leadingWidth: 116,
                leading: Row(
                  children: [
                    const SizedBox(width: 14),
                    RoundIconButton(
                      key: const ValueKey('serverViewToggle'),
                      icon: viewMode == 'list'
                          ? Icons.view_module
                          : Icons.view_list,
                      tooltip: viewMode == 'list' ? '网格视图' : '列表视图',
                      onPressed: () => ref
                          .read(settingsProvider.notifier)
                          .update(
                            serverViewMode:
                                viewMode == 'list' ? 'grid' : 'list',
                          ),
                    ),
                    const SizedBox(width: 10),
                    RoundIconButton(
                      key: const ValueKey('serverStatsRefresh'),
                      icon: Icons.refresh,
                      tooltip: '刷新延迟与计数',
                      onPressed: _loadStats,
                    ),
                  ],
                ),
                title: Text(
                  '资源',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 3,
                    color: HimiText.primary(context),
                  ),
                ),
                centerTitle: true,
                toolbarHeight: ServerManagerScreen.topBarHeight,
                actions: <Widget>[
                  if (tvSyncEnabled) ...[
                    RoundIconButton(
                      key: const ValueKey('tvDeviceButton'),
                      icon: Icons.tv,
                      tooltip: 'TV 设备',
                      onPressed: () => showTvDeviceSheet(context),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Padding(
                    padding: const EdgeInsets.only(right: 14),
                    child: RoundIconButton(
                      key: const ValueKey('serverAddButton'),
                      icon: _showAddServerForm ? Icons.close : Icons.add,
                      tooltip:
                          _showAddServerForm ? '取消添加' : '添加服务器',
                      solid: !_showAddServerForm,
                      accent: UiTokens.navAccent(ref
                          .watch(settingsProvider.select((s) => s.themeColor))),
                      onPressed: () {
                        final next = !_showAddServerForm;
                        if (next) {
                          // 【700】先选服务器类型（Emby / 飞牛影视），再开表单。
                          _showServerTypeSheet();
                          return;
                        }
                        setState(() {
                          _showAddServerForm = false;
                        });
                        _setFormVisible(false);
                        _syncBackIntercept();
                      },
                    ),
                  ),
                ],
                backgroundColor: Colors.transparent,
                elevation: 0,
                flexibleSpace: const GlassBackdrop(),
              ),
        body: DesktopSafeBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 722：避让 = 状态栏 + 顶栏高（与 AppBar 共用常量）。
            SizedBox(
                height: GlassConfig.topInsetFor(
                    context, ServerManagerScreen.topBarHeight)),
            // 722：分类行移到**顶栏下方内容区**（不再占顶栏高度），且随内容滚动。
            if (!tvMode)
              _ServerTypeTabs(
                items: [
                  (tabLabel: '全部', type: 'all'),
                  for (final def in typeSections)
                    if (dedupedServers.any((s) => s.serverType == def.type))
                      (tabLabel: def.tabLabel, type: def.type),
                ],
                selected: _typeFilter,
                accent: UiTokens.navAccent(ref
                    .watch(settingsProvider.select((s) => s.themeColor))),
                onSelect: (t) => setState(() => _typeFilter = t),
              ),
            if ((editing != null || _showAddServerForm) && !tvMode)
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.only(
                      bottom: GlassConfig.bottomReserveOf(context)),
                  child: _AddServerForm(
                    // add 模式 key 带类型后缀：换类型必须重建表单 state
                    //（端口默认值等随类型走）；编辑模式 key 按服务器 id。
                    key: editing != null
                        ? ValueKey('serverForm_${editing.id}')
                        : ValueKey('serverForm_add_$_pendingServerType'),
                    editServer: editing,
                    serverType: _pendingServerType,
                    onCancel: _closeServerForm,
                    onSuccess: () {
                      if (!mounted) return;
                      final isEdit = editing != null;
                      setState(() {
                        _showAddServerForm = false;
                        _editingServer = null;
                      });
                      _setFormVisible(false);
                      _syncBackIntercept();
                      showAppToast(context, isEdit ? '服务器已更新' : '服务器已添加');
                      // 新服务器自动排末尾（home _init 把不在序里的排尾部），
                      // 进页统计补上它
                      _loadStats();
                    },
                  ),
                ),
              )
            else
              Expanded(
                child: dedupedServers.isEmpty
                    ? const _EmptyServerHint()
                    // 【U5·700 再版】主区**纵向滚动** + 数据驱动分区（上 Emby/
                    // 下飞牛，未来加类型只扩 typeSections 表）；每区列优先
                    // ≤3 行自适应；内容底部留导航安全距（不被胶囊遮挡）。
                    : SingleChildScrollView(
                        padding: EdgeInsets.only(
                            bottom: GlassConfig.bottomReserveOf(context)),
                        child: Column(
                          children: [
                            for (final def in typeSections)
                              _buildTypeSection(
                                title: def.title,
                                asset: def.asset,
                                servers: visibleServers
                                    .where((s) => s.serverType == def.type)
                                    .toList(),
                                currentConfig: currentConfig,
                                statsMap: statsMap,
                                onlineTvIds: onlineTvIds,
                                gridMode: viewMode == 'grid',
                              ),
                            // 未登记的服务器类型自动归「其他」（数据驱动兜底）。
                            Builder(builder: (context) {
                              final known = {
                                for (final def
                                    in typeSections)
                                  def.type
                              };
                              final others = visibleServers
                                  .where(
                                      (s) => !known.contains(s.serverType))
                                  .toList();
                              return others.isEmpty
                                  ? const SizedBox.shrink()
                                  : _buildTypeSection(
                                      title: '其他',
                                      asset: null,
                                      servers: others,
                                      currentConfig: currentConfig,
                                      statsMap: statsMap,
                                      onlineTvIds: onlineTvIds,
                                      gridMode: viewMode == 'grid',
                                    );
                            }),
                          ],
                        ),
                      ),
              ),
          ],
        )),
      ),
    );
  }

  /// 【700】选择服务器类型底部抽屉（Emby / 飞牛影视 FnNas）。
  ///
  /// 【U1】背景不透明直赋（同 media_filter_panel 的 691 修法）：旧实现
  /// `backgroundColor: transparent` + 手绘 Container，SafeArea 下沿与
  /// 圆角外透出页面（「背景色没填满」）。
  /// [forQr]：扫码入口（TV）——选中类型后进对应二维码页，不开表单。
  void _showServerTypeSheet({bool forQr = false}) {
    final tvMode = ref.read(settingsProvider.select((s) => s.tvMode));
    void open(String mode) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => QrConfigScreen(mode: mode),
        ),
      );
    }

    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('选择服务器类型',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                  IconButton(
                    key: const ValueKey('serverTypeSheetClose'),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _serverTypeCard(
                key: const ValueKey('serverTypeEmby'),
                icon: Image.asset('assets/brand/emby.png'),
                color: Colors.greenAccent,
                title: 'Emby',
                subtitle: '功能丰富，可自部署的媒体服务器',
                tvMode: tvMode,
                // 807：TV 弹层始终把焦点落在第一项（旧实现只有扫码入口开，
                // 普通入口打开后焦点仍留在弹层后面的按钮上，像「没接管」）。
                autofocus: tvMode,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  if (forQr) {
                    open('emby');
                  } else {
                    _openAddForm(ServerTypes.emby);
                  }
                },
              ),
              _serverTypeCard(
                key: const ValueKey('serverTypeFnos'),
                icon: Image.asset('assets/brand/fnos.png'),
                color: Colors.lightBlue,
                title: '飞牛影视 FnNas',
                subtitle: '飞牛 NAS 自带影视管理',
                tvMode: tvMode,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  if (forQr) {
                    open('fntv');
                  } else {
                    _openAddForm(ServerTypes.fnos);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 选定类型后开添加表单。
  void _openAddForm(String type) {
    setState(() {
      _pendingServerType = type;
      _showAddServerForm = true;
      _editingServer = null;
    });
    _setFormVisible(true);
    _syncBackIntercept();
  }

  Widget _serverTypeCard({
    required Key key,
    required Widget icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool tvMode = false,
    bool autofocus = false,
  }) {
    final card = Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: HimiColors.of(context).inputFill,
        borderRadius: BorderRadius.circular(UiTokens.radiusMd),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(UiTokens.radiusMd),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: color.withValues(alpha: 0.18),
                  child: SizedBox(width: 26, height: 26, child: icon),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(subtitle,
                          style: TextStyle(
                              fontSize: 12,
                              color: HimiText.secondary(context))),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: HimiText.t54(context)),
              ],
            ),
          ),
        ),
      ),
    );
    // TV：遥控器无触屏——包一层可聚焦项（OK 键触发同一 onTap）。
    //
    // 807：**必须 ExcludeFocus 内层 InkWell**——InkWell 自带焦点节点，
    // 与外层 TvFocusable 并存时方向键会在两个节点间乱跳，且 TvFocusable
    // 的焦点环用 `node.hasFocus`（子孙聚焦也算）→ 同一屏出现两个高亮
    //（真机截图：Emby 与飞牛两张卡同时「锁定」）。排除后每卡只剩一个节点。
    if (!tvMode) return card;
    return TvFocusable(
      onTap: onTap,
      autofocus: autofocus,
      radius: 16,
      child: ExcludeFocus(child: card),
    );
  }

  /// 服务器类型分区定义（**数据驱动**：未来加服务器类型只扩这张表，
  /// 布局零改动）；未登记的 serverType 自动归「其他」分区（防新类型静默消失）。
  /// [tabLabel]：顶栏类型 Tab 的短标签（721）。
  static const List<
          ({String title, String tabLabel, String asset, String type})>
      typeSections = [
    (
      title: 'Emby',
      tabLabel: 'Emby',
      asset: 'assets/brand/emby.png',
      type: ServerTypes.emby
    ),
    (
      title: '飞牛影视 FnNas',
      tabLabel: '飞牛影视',
      asset: 'assets/brand/fnos.png',
      type: ServerTypes.fnos
    ),
  ];

  /// 列表行卡固定尺寸（U5：列表/卡片固定大小；140 = 卡内容最高形态
  /// 「头像+两行文字+统计行+同步图标行」实测 ~136 + 余量）。
  static const double _listColWidth = 340;
  static const double _listRowHeight = 140;

  /// 卡片固定尺寸（沿用 220×176 = 1.25 宽高比，同旧 GridView cell 语义）。
  static const double _gridColWidth = 220;
  static const double _gridRowHeight = 220 / 1.25;

  /// 分区间隙。
  static const double _cellGap = 10;

  /// 【U5·700】类型分区：列优先 ≤3 行网格（2 个服务器 = 2 行、3 个 = 3 行、
  /// 更多加列区内横滑），分区高度随行数自适应；条目固定尺寸；组内拖拽重排。
  /// 页面主区**纵向滚动**（未来加分区继续可滚）。
  Widget _buildTypeSection({
    required String title,
    required String? asset,
    required List<EmbyServerConfig> servers,
    required EmbyServerConfig? currentConfig,
    required Map<String, ServerStats> statsMap,
    required Set<String> onlineTvIds,
    required bool gridMode,
  }) {
    // 722 分类隔离：过滤后为空的分区**整段不渲染**（旧版仍渲染标题 +
    //「暂无XX」，导致「Emby 分类里出现飞牛相关」）。
    if (servers.isEmpty) return const SizedBox.shrink();
    final rowHeight = gridMode ? _gridRowHeight : _listRowHeight;
    final colWidth = gridMode ? _gridColWidth : _listColWidth;
    // 行数自适应：min(条目数, 3)。
    final rows = servers.length < 3 ? servers.length : 3;
    final gridHeight = rows * rowHeight + (rows - 1) * _cellGap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(title, asset, servers.length),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: SizedBox(
            height: gridHeight,
            child: GridView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.zero,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      // 列优先填充（min(n,3) 行）：index 按列落格 →
                      // 2 个 = 2 行、3 个 = 3 行、4 个 = 2 列 3 行…
                      crossAxisCount: rows,
                      mainAxisExtent: colWidth,
                      mainAxisSpacing: _cellGap,
                      crossAxisSpacing: _cellGap,
                    ),
                    itemCount: servers.length,
                    itemBuilder: (context, index) {
                      final server = servers[index];
                      final isActive = currentConfig?.id == server.id;
                      // itemBuilder 返回值的 key 必须在最外层（重排/测试定位
                      // 按 key 找卡；沿用旧键名）。
                      return KeyedSubtree(
                        key: ValueKey(gridMode
                            ? 'serverGridTile_${server.id}'
                            : 'serverTile_${server.id}'),
                        child: gridMode
                            ? _buildGridTile(
                                server: server,
                                index: index,
                                isActive: isActive,
                                statsMap: statsMap,
                                onlineTvIds: onlineTvIds,
                                tileWidth: _gridColWidth,
                                tileHeight: _gridRowHeight,
                              )
                            : _buildListTile(
                                server: server,
                                index: index,
                                isActive: isActive,
                                statsMap: statsMap,
                                onlineTvIds: onlineTvIds,
                              ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _sectionHeader(String title, String? asset, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: asset == null
                ? Icon(Icons.dns, size: 20, color: HimiText.t54(context))
                : Image.asset(asset),
          ),
          const SizedBox(width: 8),
          Text(title,
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(width: 6),
          Text('$count',
              style: TextStyle(
                  fontSize: 12, color: HimiText.t54(context))),
        ],
      ),
    );
  }

  /// 组内重排 → 全局顺序持久化（组间顺序保持按类型分段）。
  Future<void> _reorderInSection(
      List<EmbyServerConfig> section, int from, int to) async {
    if (from == to || from < 0 || from >= section.length || to < 0) return;
    final current = ref.read(embyServerListProvider);
    final deduped = _dedupServers(current);
    final globalFrom = deduped.indexWhere((s) => s.id == section[from].id);
    final globalTo = deduped.indexWhere((s) => s.id == section[to].id);
    if (globalFrom < 0 || globalTo < 0) return;
    await _reorderVisible(globalFrom, globalTo);
  }

  /// 列表模式行卡（[ServerListCard] + TV 焦点包装 + 把手拖拽 + 落点重排）。
  Widget _buildListTile({
    required EmbyServerConfig server,
    required int index,
    required bool isActive,
    required Map<String, ServerStats> statsMap,
    required Set<String> onlineTvIds,
  }) {
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    final tvSyncEnabled =
        ref.watch(settingsProvider.select((s) => s.tvSyncEnabled));
    final pairedTv = ref.watch(pairedTvProvider);
    final avatarVersions = ref.watch(serverAvatarVersionProvider);
    final tile = SizedBox(
      width: _listColWidth,
      height: _listRowHeight,
      child: _wrapCard(
        server: server,
        isGrid: false,
        crossAxisCount: 1,
        isFirst: index == 0,
        cardBuilder: (moreButtonNode, onMoreButtonBack, onMoreButtonForward) =>
            ServerListCard(
          server: server,
          isActive: isActive,
          stats: statsMap[server.id],
          onTap: () => _openServer(server),
          onEdit: () => _onEditServer(server),
          onSwitchLine: () => showRouteManagerSheet(context, ref, server),
          onStats: () => showResourceStatsSheet(context, server),
          onServiceSettings: () => showServiceSettingsSheet(context, server),
          onDelete: () => _deleteServer(server, isActive),
          onSyncToTv: ServerManagerScreen.shouldShowSyncToTvIcon(
            tvMode: tvMode,
            tvSyncEnabled: tvSyncEnabled,
            pairedDeviceId: pairedTv?.deviceId,
            onlineDeviceIds: onlineTvIds,
          )
              ? () => pushServerToTv(context, ref, server)
              : null,
          // 把手拖拽（U5：脱离 ReorderableListView 后改 Draggable，
          // 保留「按把手拖动」语义；TV 隐藏把手用布局模式移动）。
          dragHandle: tvMode
              ? null
              : Draggable<int>(
                  data: index,
                  maxSimultaneousDrags: 1,
                  feedback: const Material(
                    color: Colors.transparent,
                    child: Opacity(
                        opacity: 0.85,
                        child: Icon(Icons.drag_handle, size: 20)),
                  ),
                  childWhenDragging: const Opacity(
                      opacity: 0.35, child: Icon(Icons.drag_handle, size: 20)),
                  child: const Icon(Icons.drag_handle, size: 20),
                ),
          tvMode: tvMode,
          moreButtonNode: moreButtonNode,
          onMoreButtonBack: onMoreButtonBack,
          onMoreButtonForward: onMoreButtonForward,
          avatarVersion: avatarVersions[server.id],
        ),
      ),
    );
    return DragTarget<int>(
      onAcceptWithDetails: (details) =>
          _reorderInSection(_sectionOf(server), details.data, index),
      builder: (context, candidateData, rejectedData) => tile,
    );
  }

  /// 卡片模式网格卡（[ServerGridCard] + 长按拖拽 + TV 焦点包装）。
  Widget _buildGridTile({
    required EmbyServerConfig server,
    required int index,
    required bool isActive,
    required Map<String, ServerStats> statsMap,
    required Set<String> onlineTvIds,
    required double tileWidth,
    required double tileHeight,
  }) {
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    final tvSyncEnabled =
        ref.watch(settingsProvider.select((s) => s.tvSyncEnabled));
    final pairedTv = ref.watch(pairedTvProvider);
    final avatarVersions = ref.watch(serverAvatarVersionProvider);
    final card = SizedBox(
      width: tileWidth,
      height: tileHeight,
      child: _wrapCard(
        server: server,
        isGrid: true,
        crossAxisCount: 1,
        isFirst: index == 0,
        cardBuilder: (moreButtonNode, onMoreButtonBack, onMoreButtonForward) =>
            ServerGridCard(
          server: server,
          isActive: isActive,
          stats: statsMap[server.id],
          onTap: () => _openServer(server),
          onEdit: () => _onEditServer(server),
          onSwitchLine: () => showRouteManagerSheet(context, ref, server),
          onStats: () => showResourceStatsSheet(context, server),
          onServiceSettings: () => showServiceSettingsSheet(context, server),
          onDelete: () => _deleteServer(server, isActive),
          onSyncToTv: ServerManagerScreen.shouldShowSyncToTvIcon(
            tvMode: tvMode,
            tvSyncEnabled: tvSyncEnabled,
            pairedDeviceId: pairedTv?.deviceId,
            onlineDeviceIds: onlineTvIds,
          )
              ? () => pushServerToTv(context, ref, server)
              : null,
          tvMode: tvMode,
          moreButtonNode: moreButtonNode,
          onMoreButtonBack: onMoreButtonBack,
          onMoreButtonForward: onMoreButtonForward,
          avatarVersion: avatarVersions[server.id],
        ),
      ),
    );
    // TV 模式：禁用长按拖拽（用布局模式方向键移动）
    if (tvMode) return card;
    return LongPressDraggable<int>(
      data: index,
      maxSimultaneousDrags: 1,
      feedback: Material(
        color: Colors.transparent,
        child: Opacity(
          opacity: 0.85,
          child: SizedBox(width: tileWidth, height: tileHeight, child: card),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: card),
      child: DragTarget<int>(
        onAcceptWithDetails: (details) =>
            _reorderInSection(_sectionOf(server), details.data, index),
        builder: (context, candidateData, rejectedData) => card,
      ),
    );
  }

  /// 该服务器所在分区列表（拖拽重排的组上下文）。
  List<EmbyServerConfig> _sectionOf(EmbyServerConfig server) {
    final deduped = _dedupServers(ref.read(embyServerListProvider));
    final isFnos = server.serverType == ServerTypes.fnos;
    return deduped
        .where((s) => (s.serverType == ServerTypes.fnos) == isFnos)
        .toList();
  }

  /// TV 模式卡片包装：
  /// - 常规态：_TvCardFocus 焦点节点覆盖整卡（OK 打开、长按进布局、整卡
  ///   焦点环）；右侧 ⋮ 为卡内独立焦点节点，页面显式连线「主体 → ⋮」
  ///   （→ 方向键）/「⋮ → 主体」（← 方向键），其余方向键走框架遍历。
  /// - 布局模式选中卡：Focus 拦截方向键移动 + OK 保存退出，外加高亮描边
  /// - 布局模式其他卡：忽略指针 + 降透明 + 排除焦点
  /// 非 TV 模式原样返回（[cardBuilder] 收到两个 null）。
  Widget _wrapCard({
    required EmbyServerConfig server,
    required bool isGrid,
    required int crossAxisCount,
    required Widget Function(FocusNode? moreButtonNode,
            VoidCallback? onMoreButtonBack, VoidCallback? onMoreButtonForward)
        cardBuilder,
    bool isFirst = false,
  }) {
    if (!ref.watch(settingsProvider.select((s) => s.tvMode))) {
      return cardBuilder(null, null, null);
    }

    final cardNode = _cardNodeFor(server.id);
    // 卡内容局部回退 traditional 导航模式：directional 模式下 InkWell 会
    // 无视 canRequestFocus 强制可聚焦（被框架用于「方向键进入子树」），卡内
    // 主体 InkWell 因此成为隐藏焦点节点；进入布局模式后它被 ExcludeFocus
    // 排除，焦点回落 scope，仍按住的 OK KeyRepeat 被全局 TvScopeEnter
    // 抢到顶栏。回退后卡内只剩整卡节点与 ⋮ 两个可聚焦节点。
    Widget wrappedCard(
      FocusNode? moreButtonNode,
      VoidCallback? onBack,
      VoidCallback? onForward,
    ) =>
        MediaQuery(
          data: MediaQuery.of(context).copyWith(
            navigationMode: NavigationMode.traditional,
          ),
          child: cardBuilder(moreButtonNode, onBack, onForward),
        );

    final layoutId = _layoutServerId;
    if (layoutId == server.id) {
      // 复用 _TvCardFocus（同类型 widget → 焦点节点跨模式切换保留），
      // 避免裸 Focus 替换时旧节点被销毁、焦点瞬时回落到外层 scope，
      // 进而被全局 TvScopeEnterIntent 抢到顶栏（v1.1.251 修复）。
      // 布局键处理走 onLayoutKey；描边由 _layoutDecorate 画，关焦点环。
      return _TvCardFocus(
        focusNode: cardNode,
        showFocusRing: false,
        onTap: () {},
        onLayoutKey: (event) => _handleLayoutKey(
          event,
          isGrid: isGrid,
          crossAxisCount: crossAxisCount,
        ),
        childBuilder: (moreButtonNode, onBack, onForward) => _layoutDecorate(
          ExcludeFocus(child: wrappedCard(moreButtonNode, onBack, onForward)),
        ),
      );
    }
    if (layoutId != null) {
      return ExcludeFocus(
        child: IgnorePointer(
          child: Opacity(opacity: 0.4, child: wrappedCard(null, null, null)),
        ),
      );
    }
    return _TvCardFocus(
      focusNode: cardNode,
      autofocus: isFirst,
      onTap: () => _openServer(server),
      onLongPress: () => _enterLayoutMode(server),
      childBuilder: wrappedCard,
    );
  }

  /// 布局模式选中卡：琥珀色描边 + 「移动中」角标。
  Widget _layoutDecorate(Widget child) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(UiTokens.radiusLg),
                border: Border.all(color: Colors.amber, width: 3),
              ),
            ),
          ),
        ),
        Positioned(
          top: 6,
          left: 6,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.amber,
                borderRadius: BorderRadius.circular(UiTokens.radiusSm),
              ),
              child: const Text(
                '移动中',
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.black,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 布局模式按键：上下左右移动 + 短按 OK 保存退出。
  KeyEventResult _handleLayoutKey(
    KeyEvent event, {
    required bool isGrid,
    required int crossAxisCount,
  }) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.select) {
      // 仅 KeyDown 短按退出；长按进布局模式时用户仍按住 OK，后续
      // KeyRepeat 若也退出会立刻又退出，且焦点回落期间顶栏视图切换
      // 按钮被反复激活导致网格/列表闪切（v1.1.247 修复）。
      if (event is KeyDownEvent) {
        _exitLayoutMode(save: true);
      }
      return KeyEventResult.handled;
    }
    int? delta;
    if (key == LogicalKeyboardKey.arrowUp) {
      delta = isGrid ? -crossAxisCount : -1;
    } else if (key == LogicalKeyboardKey.arrowDown) {
      delta = isGrid ? crossAxisCount : 1;
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      delta = isGrid ? -1 : null; // 列表无左右移动
    } else if (key == LogicalKeyboardKey.arrowRight) {
      delta = isGrid ? 1 : null;
    }
    if (delta != null) {
      _layoutMoveBy(delta);
      return KeyEventResult.handled;
    }
    // 列表左右键无移动语义：仍吞掉，避免冒泡给全局方向键遍历把焦点
    // 带出选中卡片（真机上曾跳到顶栏服务器胶囊）。
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _enterLayoutMode(EmbyServerConfig server) {
    closeServerActionPanel();
    // 先把焦点同步收口到整卡节点：真机 directional 导航模式下卡内 InkWell
    // 可能持有焦点，进入布局模式后它被 ExcludeFocus 排除 → 焦点回落
    // scope → 仍按住的 OK KeyRepeat 被全局 TvScopeEnter 抢到顶栏。
    _cardNodeFor(server.id).requestFocus();
    setState(() {
      _layoutServerId = server.id;
      _layoutBackup = List.of(ref.read(embyServerListProvider));
    });
    _syncBackIntercept();
    FocusManager.instance.removeListener(_guardLayoutFocus);
    FocusManager.instance.addListener(_guardLayoutFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) => _lockLayoutFocus());
  }

  void _layoutMoveBy(int delta) {
    final id = _layoutServerId;
    if (id == null) return;
    final deduped = _dedupServers(ref.read(embyServerListProvider));
    final from = deduped.indexWhere((s) => s.id == id);
    if (from < 0) return;
    final to = from + delta;
    if (to < 0 || to >= deduped.length) return;
    _reorderVisible(from, to);
    // 列表/网格重排会重建卡片元素；外部节点在重建后重新挂载时可能先
    // 经历一次焦点回落，重建完成后再拉回选中卡。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _layoutServerId != id) return;
      _lockLayoutFocus();
    });
  }

  /// 退出布局模式：save=true 仅清状态（顺序已随移动持久化）；
  /// save=false（返回键取消）还原进入前的内存与存储顺序。
  void _exitLayoutMode({required bool save}) {
    FocusManager.instance.removeListener(_guardLayoutFocus);
    final backup = _layoutBackup;
    setState(() {
      _layoutServerId = null;
      _layoutBackup = null;
    });
    _syncBackIntercept();
    if (save) {
      if (mounted) showAppToast(context, '位置已保存');
      return;
    }
    if (backup == null) return;
    ref.read(embyServerListProvider.notifier).setList(backup);
    unawaited(
      ref
          .read(embyAuthServiceProvider)
          .saveServerOrder(backup.map((s) => s.id).toList()),
    );
    if (mounted) showAppToast(context, '已取消移动');
  }

  /// 重排可见列表（from → to，to 为目标下标）：更新内存 + 持久化顺序。
  Future<void> _reorderVisible(int from, int to) async {
    closeServerActionPanel();
    final current = ref.read(embyServerListProvider);
    final deduped = _dedupServers(current);
    if (from == to ||
        from < 0 ||
        from >= deduped.length ||
        to < 0 ||
        to >= deduped.length) {
      return;
    }
    final reordered = [...deduped];
    final item = reordered.removeAt(from);
    reordered.insert(to, item);
    // 去重副本（不可见）挪到尾部，不丢内存数据
    final movedIds = reordered.map((s) => s.id).toSet();
    final rest = current.where((s) => !movedIds.contains(s.id)).toList();
    ref.read(embyServerListProvider.notifier).setList([...reordered, ...rest]);
    await ref
        .read(embyAuthServiceProvider)
        .saveServerOrder(reordered.map((s) => s.id).toList());
  }

  /// 点击任意卡片（含激活）：未激活先切换服务器。
  /// TV 模式切换后留在本页（遥控器管理服务器，跳首页用返回键）；
  /// 手机/桌面切换后跳回首页 tab。
  Future<void> _openServer(EmbyServerConfig server) async {
    final current = ref.read(embyConfigProvider);
    if (current?.id != server.id) {
      ref.read(embyConfigProvider.notifier).setConfig(server);
      await ref.read(embyAuthServiceProvider).saveSelectedServerId(server.id);
      if (mounted) showAppToast(context, '已切换到「${server.label}」');
    }
    if (!mounted) return;
    final tvMode = ref.read(settingsProvider.select((s) => s.tvMode));
    if (tvMode) return;
    context.go('/');
  }

  Future<void> _deleteServer(EmbyServerConfig server, bool isActive) async {
    closeServerActionPanel();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除服务器'),
        content: Text('确定删除 "${server.label}" 吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            // TV 模式：打开即聚焦确认键，遥控器 OK 一步完成删除
            autofocus: ref.read(settingsProvider.select((s) => s.tvMode)),
            child: const Text('删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final authService = ref.read(embyAuthServiceProvider);
    await authService.deleteSession(server.serverId);
    ref.read(embyServerListProvider.notifier).removeServer(server.id);

    if (isActive) {
      final remaining = ref.read(embyServerListProvider);
      if (remaining.isNotEmpty) {
        ref.read(embyConfigProvider.notifier).setConfig(remaining.first);
        await authService.saveSelectedServerId(remaining.first.id);
      } else {
        ref.read(embyConfigProvider.notifier).clear();
        await authService.saveSelectedServerId('');
      }
    }

    if (!mounted) return;
    showAppToast(context, '已删除「${server.label}」');
  }
}

class _EmptyServerHint extends StatelessWidget {
  const _EmptyServerHint();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          '暂无服务器\n点击右上角 + 添加',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey),
        ),
      ),
    );
  }
}

/// TV 卡片焦点包装：纯 Focus（OK 键 + 焦点环），无 GestureDetector。
///
/// 触摸交给卡内 InkWell 处理；OK 键（Enter/Select）短按 = onTap、
/// 长按 ≥500ms = onLongPress。不用 TvFocusable 是因为它自带
/// GestureDetector，与卡内 ⋮ 按钮的 GestureDetector 在手势竞技场
/// 竞争时，聚焦态下外层会吞掉手势导致 ⋮ 失效（v1.1.246）。
class _TvCardFocus extends StatefulWidget {
  const _TvCardFocus({
    required this.childBuilder,
    required this.onTap,
    this.onLongPress,
    this.autofocus = false,
    this.onLayoutKey,
    this.showFocusRing = true,
    this.focusNode,
  });

  /// 构建卡片，并把「⋮ 焦点节点」与「⋮ 回焦主体 / 前进相邻卡回调」交给
  /// 卡片，用于显式连线「主体 → ⋮」。焦点节点覆盖整卡，环画在整卡外围。
  final Widget Function(FocusNode moreButtonNode, VoidCallback onMoreButtonBack,
      VoidCallback onMoreButtonForward) childBuilder;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool autofocus;

  /// 布局模式键处理器（非空 = 该卡处于布局模式，按键全权委托它，
  /// 不再触发 tap/长按）。复用同一 State 以保留焦点节点。
  final KeyEventResult Function(KeyEvent event)? onLayoutKey;

  /// 是否绘制焦点环（布局模式由琥珀描边代替，置 false 避免叠加）。
  final bool showFocusRing;

  /// 外部焦点节点（按 server.id 由页面持有，跨列表重排/元素重建存活）。
  /// 为空时自建并自行释放。
  final FocusNode? focusNode;

  @override
  State<_TvCardFocus> createState() => _TvCardFocusState();
}

class _TvCardFocusState extends State<_TvCardFocus> {
  static const Duration _longPressThreshold = Duration(milliseconds: 500);

  late final FocusNode _node =
      widget.focusNode ?? FocusNode(debugLabel: 'TvCardFocus');

  /// 外部节点由页面统一释放；仅释放自建节点。
  late final bool _ownsNode = widget.focusNode == null;

  /// ⋮ 的焦点节点：由本 State 持有并注入卡内，实现「主体 → ⋮」方向键连线。
  /// 元素重建（列表重排）后新 State 会重新注入给卡内按钮。
  final FocusNode _moreNode = FocusNode(debugLabel: 'serverMoreBtn');
  Timer? _longPressTimer;
  bool _longPressFired = false;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    if (_ownsNode) _node.dispose();
    _moreNode.dispose();
    super.dispose();
  }

  bool _isConfirm(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.select;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // 布局模式：按键全权交给布局处理器，绝不触发 tap/长按。焦点节点
    // 跨进入/退出布局模式保留，故长按 OK 的 KeyRepeat 始终落在此节点，
    // 不会冒泡到全局 TvScopeEnterIntent 被抢到顶栏。
    final layoutHandler = widget.onLayoutKey;
    if (layoutHandler != null) return layoutHandler(event);

    // 主体 → ⋮：⋮ 与主体为独立焦点节点（无几何包含关系），框架遍历不会
    // 从主体进入 ⋮，故显式连线。仅拦截右方向键 KeyDown，其余方向键仍走
    // 框架遍历（如网格中左右切换卡片、上下移动）。
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.arrowRight &&
        _moreNode.canRequestFocus) {
      _moreNode.requestFocus();
      return KeyEventResult.handled;
    }

    final key = event.logicalKey;
    if (!_isConfirm(key)) return KeyEventResult.ignored;

    if (widget.onLongPress == null) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      widget.onTap();
      return KeyEventResult.handled;
    }

    if (event is KeyDownEvent) {
      _longPressFired = false;
      _longPressTimer?.cancel();
      _longPressTimer = Timer(_longPressThreshold, () {
        if (!mounted) return;
        _longPressFired = true;
        widget.onLongPress?.call();
      });
      return KeyEventResult.handled;
    }
    // 长按中（或松开前）的 KeyRepeat 必须吞掉：冒泡会触发全局
    // TvScopeEnterIntent 把焦点抢到壳层顶栏，顶栏视图切换按钮被
    // 反复激活导致网格/列表视图不停闪切（v1.1.247 修复）。
    if (event is KeyRepeatEvent) {
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) {
      _longPressTimer?.cancel();
      // 仅在本节点见过对应 KeyDown 时才算完整一次点击；焦点中途
      // 转移后落进来的孤立 KeyUp 直接吞掉，避免误触发 onTap 打开
      // 服务器（v1.1.247）。
      final hadDown = _longPressTimer != null;
      _longPressTimer = null;
      if (_longPressFired) {
        _longPressFired = false;
        return KeyEventResult.handled;
      }
      if (hadDown) widget.onTap();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// ⋮ 回焦主体：⋮ 与主体为独立节点，框架遍历无法从 ⋮ 回到主体，故显式。
  void _focusBody() => _node.requestFocus();

  /// ⋮ 前进相邻卡：以整卡几何为基准做方向遍历，落到右侧相邻卡主体。
  void _focusNext() => _node.focusInDirection(TraversalDirection.right);

  @override
  Widget build(BuildContext context) {
    final highlightColor = Theme.of(context).colorScheme.primary;
    return Focus(
      focusNode: _node,
      autofocus: widget.autofocus,
      onKeyEvent: _onKey,
      child: AnimatedBuilder(
        animation: _node,
        builder: (context, _) {
          // hasPrimaryFocus：焦点落入卡内 ⋮ 时卡环必须熄灭，否则与 ⋮ 的
          // 焦点环同屏出现两个环。
          final focused = _node.hasPrimaryFocus;
          final duration =
              focused ? const Duration(milliseconds: 120) : Duration.zero;
          return AnimatedScale(
            scale: focused ? 1.03 : 1.0,
            duration: duration,
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: duration,
              curve: Curves.easeOut,
              foregroundDecoration: (focused && widget.showFocusRing)
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(UiTokens.radiusLg),
                      border: Border.all(color: highlightColor, width: 3),
                      boxShadow: [
                        BoxShadow(
                          color: highlightColor.withValues(alpha: 0.55),
                          blurRadius: 14,
                          spreadRadius: 1.5,
                        ),
                      ],
                    )
                  : null,
              child: widget.childBuilder(_moreNode, _focusBody, _focusNext),
            ),
          );
        },
      ),
    );
  }
}

class _AddServerForm extends ConsumerStatefulWidget {
  final VoidCallback onSuccess;

  /// 关闭/取消表单（Windows 端表头关闭按钮）。为空则不显示关闭按钮。
  final VoidCallback? onCancel;

  /// 非空 = 编辑模式：预填该服务器字段，保存走编辑逻辑（保留线路）。
  final EmbyServerConfig? editServer;

  /// 【700】新建时的服务器类型（[ServerTypes]）；编辑模式以
  /// [editServer].serverType 为准。
  final String serverType;

  const _AddServerForm({
    super.key,
    required this.onSuccess,
    this.onCancel,
    this.editServer,
    this.serverType = ServerTypes.emby,
  });

  /// 实际生效类型（编辑 = 服务器自身类型）。
  String get effectiveType =>
      editServer?.serverType ?? serverType;

  @override
  ConsumerState<_AddServerForm> createState() => _AddServerFormState();
}

class _AddServerFormState extends ConsumerState<_AddServerForm> {
  late final TextEditingController _nameController;
  late final TextEditingController _hostController;
  late final TextEditingController _pathController;
  late final TextEditingController _portController;
  late final TextEditingController _usernameController;
  final _passwordController = TextEditingController();
  final _remarkController = TextEditingController();
  // 699：自定义 User-Agent（可选；空 = 默认 kEmbyUserAgent）。
  late final TextEditingController _uaController;
  // 695：密码可见性（小眼睛切换），默认打码。
  bool _obscurePassword = true;
  late bool _useHttps;
  bool _isLoading = false;
  bool _isApplyingPastedUrl = false;
  String _lastHostText = '';
  String? _error;
  String? _serverName;

  bool get _isEdit => widget.editServer != null;

  @override
  void initState() {
    super.initState();
    final server = widget.editServer;
    _nameController = TextEditingController(text: server?.serverName ?? '');
    _usernameController = TextEditingController(text: server?.username ?? '');
    _uaController = TextEditingController(text: server?.userAgent ?? '');
    if (server != null) {
      final parsed = parseServerUrl(server.serverUrl);
      _hostController =
          TextEditingController(text: parsed?.host ?? server.serverUrl);
      _pathController = TextEditingController(text: parsed?.path ?? '');
      _portController = TextEditingController(
          text: (parsed?.port.isNotEmpty ?? false) ? parsed!.port : '8096');
      _useHttps =
          parsed?.useHttps ?? server.serverUrl.trim().startsWith('https://');
    } else {
      _hostController = TextEditingController();
      _pathController = TextEditingController();
      // 【700】端口默认随类型：飞牛影视 8005 / Emby 8096。
      _portController = TextEditingController(
          text: widget.effectiveType == ServerTypes.fnos ? '8005' : '8096');
      _useHttps = false;
    }
    _lastHostText = _hostController.text;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _hostController.dispose();
    _pathController.dispose();
    _portController.dispose();
    _uaController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _remarkController.dispose();
    super.dispose();
  }

  void _onHostChanged(String value) {
    if (_isApplyingPastedUrl) return;
    final previous = _lastHostText;
    _lastHostText = value;

    // 仅对粘贴（一次插入多个字符）自动拆分，避免干扰逐字输入。
    if (value.length - previous.length <= 1) return;
    if (!looksLikeFullServerUrl(value)) return;
    final parsed = parseServerUrl(value);
    if (parsed == null) return;
    _applyParsedUrl(parsed);
  }

  void _applyParsedUrl(
    ({String host, String port, String path, bool useHttps}) parsed,
  ) {
    _isApplyingPastedUrl = true;
    _hostController.value = TextEditingValue(
      text: parsed.host,
      selection: TextSelection.collapsed(offset: parsed.host.length),
    );
    _portController.text = parsed.port;
    _pathController.text = parsed.path;
    _lastHostText = parsed.host;
    setState(() {
      _useHttps = parsed.useHttps;
      _error = null;
    });
    _isApplyingPastedUrl = false;
  }

  Future<void> _submit() async {
    // 保存兜底：粘贴未被识别或多字符检测失效时，仍按完整 URL 拆分。
    final parsed = looksLikeFullServerUrl(_hostController.text)
        ? parseServerUrl(_hostController.text)
        : null;
    final url = buildServerUrl(
      host: parsed?.host ?? _hostController.text,
      port: parsed?.port ?? _portController.text,
      path: parsed?.path ?? _pathController.text,
      useHttps: parsed?.useHttps ?? _useHttps,
    );
    if (url == null) {
      setState(() => _error = '请输入有效的服务器地址（IP、域名或 [IPv6]）');
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      if (_isEdit) {
        await _saveEdit(url);
      } else {
        // 备注名优先，其次备注信息（备注字段）
        final name = _nameController.text.trim().isNotEmpty
            ? _nameController.text.trim()
            : _remarkController.text.trim();
        if (widget.effectiveType == ServerTypes.fnos) {
          // 【700】飞牛影视：FnTv login 换 token（同构 Emby 流程）。
          await ref.read(fnTvSetupServiceProvider).addAndActivate(
                serverUrl: url,
                username: _usernameController.text,
                password: _passwordController.text,
                serverName: name.isEmpty ? null : name,
                userAgent: _uaController.text.trim(),
              );
        } else {
          await ref.read(embySetupServiceProvider).addAndActivate(
                serverUrl: url,
                username: _usernameController.text,
                password: _passwordController.text,
                serverName: name.isEmpty ? null : name,
                userAgent: _uaController.text.trim(),
                onServerInfo: (srvName) {
                  if (mounted) setState(() => _serverName = srvName);
                },
              );
        }
      }

      widget.onSuccess();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyEmbyError(e);
        _isLoading = false;
      });
    }
  }

  /// 编辑保存（复用原 _saveEdit 流程）：仅填新密码时重新 authenticate；
  /// 修复原实现 saveSession 不传 routes 导致备用线路被清空的问题。
  Future<void> _saveEdit(String url) async {
    final server = widget.editServer!;
    final name = _nameController.text.trim();
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    if (username.isEmpty) throw EmbySetupException('用户名不能为空');

    final authService = ref.read(embyAuthServiceProvider);
    final wasActive = ref.read(embyConfigProvider)?.id == server.id;

    EmbyServerConfig newConfig;
    if (password.isNotEmpty) {
      if (server.serverType == ServerTypes.fnos) {
        // 【700】fnOS 编辑换密：FnTv login 重新换 token（同构添加流程）。
        final probe = FnTvClient(
          baseUrl: url,
          username: username,
          password: password,
        );
        String newToken;
        try {
          newToken = await probe.login();
        } finally {
          probe.dispose();
        }
        newConfig = server.copyWith(
          serverUrl: url,
          serverName: name,
          username: username,
          password: password,
          accessToken: newToken,
          userId: username,
          userAgent: _uaController.text.trim(),
          clearUserAgent: _uaController.text.trim().isEmpty,
        );
      } else {
        final authResult = await EmbyService().authenticate(
          serverUrl: url,
          username: username,
          password: password,
          deviceId: server.id,
          userAgent: _uaController.text.trim(),
        );
        final newServerId = authResult['ServerId'] ?? server.serverId;
        newConfig = server.copyWith(
          serverUrl: url,
          serverName: name,
          username: username,
          password: password,
          accessToken: authResult['AccessToken'],
          userId: authResult['User']['Id'],
          serverId: newServerId,
          userAgent: _uaController.text.trim(),
          clearUserAgent: _uaController.text.trim().isEmpty,
        );
      }
      if (server.serverType != ServerTypes.fnos) {
      final newServerId = newConfig.serverId;
      final existingServers = ref.read(embyServerListProvider);
      for (final other in existingServers) {
        if (other.id != server.id && other.serverId == newServerId) {
          await authService.deleteSession(other.serverId);
          ref.read(embyServerListProvider.notifier).removeServer(other.id);
        }
      }
      }
    } else {
      newConfig = server.copyWith(
        serverUrl: url,
        serverName: name,
        username: username,
        userAgent: _uaController.text.trim(),
        clearUserAgent: _uaController.text.trim().isEmpty,
      );
    }

    ref.read(embyServerListProvider.notifier).updateServer(newConfig);
    // 非激活服务器编辑后不误切激活
    if (wasActive) {
      ref.read(embyConfigProvider.notifier).setConfig(newConfig);
      await authService.saveSelectedServerId(newConfig.id);
    }
    await authService.deleteSession(server.serverId);
    await authService.saveSession(
      serverId: newConfig.serverId,
      serverUrl: url,
      serverName: name,
      userId: newConfig.userId ?? '',
      username: username,
      accessToken: newConfig.accessToken ?? '',
      id: newConfig.id,
      // 保留备用线路（v1.1.243：原实现丢线路的 bug 回归）
      routes: newConfig.routes.map((r) => r.toJson()).toList(),
      activeRouteUrl: newConfig.activeRouteUrl,
      autoFailover: newConfig.autoFailover,
      strmDirectPlay: newConfig.strmDirectPlay,
      userAgent: newConfig.userAgent,
      // 【700】编辑保留服务器类型与 fnOS 重登密码（换密码时覆盖）。
      serverType: newConfig.serverType,
      password: password.isNotEmpty
          ? password
          : newConfig.password,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Windows 端：编辑/新增表单是整页内联替换（非路由），无返回按钮，
    // 故在表头补一个关闭按钮；其他平台保持原样（手机走系统返回）。
    final isWindows = defaultTargetPlatform == TargetPlatform.windows;
    final showHeader = _isEdit || (isWindows && widget.onCancel != null);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: GlassContainer(
        borderRadius: BorderRadius.circular(UiTokens.radiusLg),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showHeader)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Text(
                      _isEdit ? '编辑服务器' : '添加服务器',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: HimiText.primary(context),
                      ),
                    ),
                    const Spacer(),
                    if (isWindows && widget.onCancel != null)
                      IconButton(
                        key: const Key('serverFormClose'),
                        icon: const Icon(Icons.close),
                        tooltip: '关闭',
                        onPressed: widget.onCancel,
                      ),
                  ],
                ),
              ),
            if (widget.effectiveType == ServerTypes.fnos)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  key: const ValueKey('fnTvTypeBadge'),
                  children: const [
                    // U2：飞牛影视官方 logo（官方 APK assets 原图）
                    SizedBox(
                        width: 18,
                        height: 18,
                        child: Image(
                            image: AssetImage('assets/brand/fnos.png'))),
                    SizedBox(width: 6),
                    Text('飞牛影视 FnNas',
                        style: TextStyle(
                            color: Colors.lightBlue,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            if (_serverName != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  '已连接: $_serverName',
                  style: const TextStyle(
                    color: Colors.green,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            _formField(
              label: '资源名称',
              controller: _nameController,
              hintText: _isEdit ? '资源名称' : '请输入资源名称（可选）',
            ),
            _formField(
              label: '服务器地址',
              controller: _hostController,
              fieldKey: const Key('serverHostField'),
              hintText: '域名 / IPv4 / [IPv6]，支持粘贴完整 URL',
              onChanged: _onHostChanged,
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: _formField(
                    label: '路径（可选）',
                    controller: _pathController,
                    fieldKey: const Key('serverPathField'),
                    // U3：飞牛表单不出现 Emby 字眼（按类型给提示）。
                    hintText: widget.effectiveType == ServerTypes.fnos
                        ? 'Path（如有反代子路径）'
                        : 'Path（如 emby）',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _formField(
                    label: '端口',
                    controller: _portController,
                    fieldKey: const Key('serverPortField'),
                  ),
                ),
              ],
            ),
            _switchRow(
              label: '使用 HTTPS',
              switchKey: const Key('serverHttpsSwitch'),
              value: _useHttps,
              onChanged: (v) => setState(() => _useHttps = v),
            ),
            _formField(
              label: '用户名',
              controller: _usernameController,
              hintText: '输入用户名',
            ),
            _formField(
              label: _isEdit ? '新密码（留空保持不变）' : '密码（可选）',
              controller: _passwordController,
              hintText: _isEdit ? '输入新密码（可选）' : '输入密码（可选）',
              obscure: true,
              obscureToggle: true,
              fieldKey: const Key('serverPasswordField'),
            ),
            if (!_isEdit)
              _formField(
                label: '备注',
                controller: _remarkController,
                hintText: '输入备注信息（可选）',
              ),
            // 699：自定义 User-Agent——媒体中转/CDN 网关可能按 UA 白名单
            // 拦截热链（各家中转规则不同），被拦时填该网关放行的 UA 自救。
            _formField(
              label: '自定义 User-Agent（可选）',
              controller: _uaController,
              fieldKey: const Key('serverUserAgentField'),
              hintText: '留空默认 HIMI/1.0 (mpv)；网关拦截时填放行的 UA',
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!,
                  style: const TextStyle(color: Colors.red, fontSize: 12)),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 44,
              child: ElevatedButton(
                onPressed: _isLoading ? null : _submit,
                child: _isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(_isEdit ? '保存' : '连接并登录'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _formField({
    required String label,
    required TextEditingController controller,
    String? hintText,
    bool obscure = false,

    /// 695：密码框小眼睛（显示/隐藏切换），样式同 TMDB 设置 API Key 框。
    bool obscureToggle = false,
    Key? fieldKey,
    ValueChanged<String>? onChanged,
  }) {
    final hide = obscureToggle ? _obscurePassword : obscure;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: TextStyle(fontSize: 13, color: HimiText.t54(context))),
          const SizedBox(height: 6),
          TextField(
            key: fieldKey,
            controller: controller,
            obscureText: hide,
            onChanged: onChanged,
            style: const TextStyle(fontSize: 15),
            decoration: InputDecoration(
              hintText: hintText,
              filled: true,
              fillColor: HimiColors.of(context).inputFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(UiTokens.radiusMd),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              suffixIcon: obscureToggle
                  ? IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_off
                            : Icons.visibility,
                      ),
                      onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _switchRow({
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
    Key? switchKey,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
          ),
          Switch(key: switchKey, value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// 721：资源页顶栏类型 Tab 行（全部/各服务器类型）——选中白粗 + 主题色
/// 短下划线，行底细分隔线；点击筛选下方分组列表（只影响展示）。
class _ServerTypeTabs extends StatelessWidget {
  const _ServerTypeTabs({
    required this.items,
    required this.selected,
    required this.accent,
    required this.onSelect,
  });

  /// Tab 项（短标签 + 类型值）；第一项恒为「全部」。
  final List<({String tabLabel, String type})> items;
  final String selected;
  final Color accent;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 45,
          child: Row(
            children: [
              for (final it in items)
                Expanded(
                  child: InkWell(
                    key: ValueKey('serverTypeTab_${it.type}'),
                    onTap: () => onSelect(it.type),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          it.tabLabel,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: it.type == selected
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: it.type == selected
                                ? HimiText.primary(context)
                                : HimiText.t54(context),
                          ),
                        ),
                        const SizedBox(height: 6),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOut,
                          width: 28,
                          height: 3,
                          decoration: BoxDecoration(
                            color: it.type == selected
                                ? accent
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(UiTokens.radiusXs),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: HimiColors.of(context).divider),
      ],
    );
  }
}
