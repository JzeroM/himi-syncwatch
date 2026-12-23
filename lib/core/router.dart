import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/core/no_barrier_page.dart';
import 'package:himi_syncwatch/services/debug/page_open_trace.dart';
import 'package:himi_syncwatch/services/player/mpv_session_platform.dart';
import 'package:himi_syncwatch/screens/home/home_screen.dart';
import 'package:himi_syncwatch/core/transitions/card_expand_transition.dart';
import 'package:himi_syncwatch/core/transitions/cover_slide_transition.dart';
import 'package:himi_syncwatch/screens/detail/detail_screen.dart';
import 'package:himi_syncwatch/screens/player/player_screen.dart';
import 'package:himi_syncwatch/screens/room/room_screen.dart';
import 'package:himi_syncwatch/screens/room/qr_scanner_screen.dart';
import 'package:himi_syncwatch/screens/category/category_screen.dart';
import 'package:himi_syncwatch/screens/favorites/favorites_screen.dart';
import 'package:himi_syncwatch/screens/favorites/favorites_all_screen.dart';
import 'package:himi_syncwatch/screens/settings/settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/appearance_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/player_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/intro_outro_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/engine_config_screen.dart';
import 'package:himi_syncwatch/screens/settings/engine_detail_screen.dart';
import 'package:himi_syncwatch/services/player/player_adapter.dart';
import 'package:himi_syncwatch/screens/settings/general_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/cache_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/experimental_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/about_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/danmaku_config_screen.dart';
import 'package:himi_syncwatch/screens/settings/tmdb_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/trakt_settings_screen.dart';
import 'package:himi_syncwatch/screens/settings/trakt_qr_login_screen.dart';
import 'package:himi_syncwatch/screens/tmdb/tmdb_grid_screen.dart';
import 'package:himi_syncwatch/screens/settings/qr_config_screen.dart';
import 'package:himi_syncwatch/screens/servers/server_manager_screen.dart';
import 'package:himi_syncwatch/screens/agora/agora_config_screen.dart';
import 'package:himi_syncwatch/screens/shell/main_shell.dart';
import 'package:himi_syncwatch/screens/shell/shell_nav_visibility.dart';
import 'package:himi_syncwatch/services/shell/shell_push_observer.dart';
import 'package:himi_syncwatch/widgets/window_chrome_inset.dart';

final routerKey = GlobalKey<NavigatorState>();

/// 设置子页统一转场入口（773 转场统一 Option A：并入全站「液态揭开」
/// 主题帘幕，原 200ms 淡入淡出的 `_fadePage` 退役）。
MaterialPage<void> _themePage(Widget child) => MaterialPage<void>(child: child);

/// 786：push 覆盖观察者（shell 胶囊据此收起，防透明 push 页串出胶囊）。
final shellPushObserver = ShellPushObserver();

final appRouterProvider = Provider<GoRouter>((ref) {
  // 分支导航器：push 子路由隐藏底部导航；pop 回根路由恢复（v1.1.243）
  void onReturnToRoot() =>
      ref.read(shellNavVisibilityProvider.notifier).reset();
  void onPushSubPage() =>
      ref.read(shellNavVisibilityProvider.notifier).hideFor(kShellNavHideRoute);
  // 787：分支内 push（设置子页等）也要收起桌面壳胶囊——每分支一个
  // 实例（计数器类级共享，根/分支任一 Navigator 的 push 都算）。
  // 832：分支内一并挂 PagePerf 首开打点（设置子页等分支内路由）。
  List<NavigatorObserver> branchObservers() => [
        ShellNavRouteObserver(onReturnToRoot, onPushSubPage: onPushSubPage),
        ShellPushObserver(),
        PageOpenTraceObserver(),
      ];

  return GoRouter(
    // 786：根级 push 页（详情/搜索/播放等）覆盖 shell 时收起悬浮胶囊；
    // 分支内 push（设置子页等）由 mobile 底部导航自己处理，不计入。
    // 832：挂 PagePerf 首开打点（根 push 路由 + 初始路由）。
    observers: <NavigatorObserver>[shellPushObserver, PageOpenTraceObserver()],
    navigatorKey: routerKey,
    initialLocation: '/',
    routes: [
      // 五标签壳：首页 / 收藏 / Emby服务器 / 声网配置 / 设置
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            MainShell(shell: navigationShell),
        branches: [
          StatefulShellBranch(observers: branchObservers(), routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => const HomeScreen(),
            ),
          ]),
          StatefulShellBranch(observers: branchObservers(), routes: [
            GoRoute(
              path: '/favorites',
              builder: (context, state) => const FavoritesScreen(),
            ),
          ]),
          StatefulShellBranch(observers: branchObservers(), routes: [
            GoRoute(
              path: '/servers',
              builder: (context, state) => const ServerManagerScreen(),
            ),
          ]),
          StatefulShellBranch(observers: branchObservers(), routes: [
            GoRoute(
              path: '/agora',
              builder: (context, state) => const AgoraConfigScreen(),
            ),
          ]),
          StatefulShellBranch(observers: branchObservers(), routes: [
            GoRoute(
              path: '/settings',
              builder: (context, state) => const SettingsScreen(),
              routes: [
                GoRoute(
                  path: 'appearance',
                  pageBuilder: (context, state) =>
                      _themePage(const AppearanceSettingsScreen()),
                ),
                GoRoute(
                  path: 'player',
                  pageBuilder: (context, state) =>
                      _themePage(const PlayerSettingsScreen()),
                  routes: [
                    GoRoute(
                      path: 'engine-config',
                      pageBuilder: (context, state) =>
                          _themePage(const EngineConfigScreen()),
                      routes: [
                        // 697：TV 引擎板块 → 单个引擎的独立设置子页。
                        GoRoute(
                          path: ':engineId',
                          pageBuilder: (context, state) {
                            final engine = PlayerEngine.fromId(
                              state.pathParameters['engineId'],
                            );
                            return _themePage(
                              EngineDetailScreen(engine: engine),
                            );
                          },
                        ),
                      ],
                    ),
                    GoRoute(
                      path: 'intro-outro',
                      pageBuilder: (context, state) =>
                          _themePage(const IntroOutroSettingsScreen()),
                    ),
                    GoRoute(
                      path: 'danmaku',
                      pageBuilder: (context, state) =>
                          _themePage(const DanmakuConfigScreen()),
                      routes: [
                        GoRoute(
                          path: 'qr',
                          pageBuilder: (context, state) => _themePage(
                              const QrConfigScreen(mode: 'danmaku')),
                        ),
                      ],
                    ),
                  ],
                ),
                // 690：缓存管理提升为独立的「数据」分类
                GoRoute(
                  path: 'data',
                  pageBuilder: (context, state) =>
                      _themePage(const CacheSettingsScreen()),
                ),
                GoRoute(
                  path: 'general',
                  pageBuilder: (context, state) =>
                      _themePage(const GeneralSettingsScreen()),
                  routes: [
                    // 690：旧路径重定向（防旧深链失效）
                    GoRoute(
                      path: 'cache',
                      redirect: (_, __) => '/settings/data',
                    ),
                    GoRoute(
                      path: 'trakt',
                      pageBuilder: (context, state) =>
                          _themePage(const TraktSettingsScreen()),
                      routes: [
                        GoRoute(
                          path: 'qr',
                          pageBuilder: (context, state) =>
                              _themePage(const TraktQrLoginScreen()),
                        ),
                      ],
                    ),
                    GoRoute(
                      path: 'tmdb',
                      pageBuilder: (context, state) =>
                          _themePage(const TmdbSettingsScreen()),
                      routes: [
                        GoRoute(
                          path: 'qr',
                          pageBuilder: (context, state) => _themePage(
                            const QrConfigScreen(mode: 'tmdb'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                GoRoute(
                  path: 'experimental',
                  pageBuilder: (context, state) =>
                      _themePage(const ExperimentalSettingsScreen()),
                ),
                GoRoute(
                  path: 'about',
                  pageBuilder: (context, state) =>
                      _themePage(const AboutSettingsScreen()),
                ),
              ],
            ),
          ]),
        ],
      ),
      GoRoute(
        path: '/favorites/all',
        // 768：顶级 push 路由下沉让出无边框标题条（仅 Windows）。
        builder: (context, state) => WindowChromeInset(
          child: FavoritesAllScreen(
            type: state.uri.queryParameters['type'] ?? 'movie',
            title: state.uri.queryParameters['title'] ?? '收藏',
          ),
        ),
      ),
      GoRoute(
        path: '/category/:id',
        builder: (context, state) => WindowChromeInset(
          child: CategoryScreen(
            libraryId: state.pathParameters['id']!,
            libraryName: state.uri.queryParameters['name'],
            collectionType: state.uri.queryParameters['type'],
          ),
        ),
      ),
      GoRoute(
        path: '/detail/:id',
        // 803：卡片展开（容器变换）——入口卡片在 onTap 时记录了起始矩形
        // （[CardExpandOrigin]），有起点走「缩放铺满 + 渐隐揭示」，无起点
        // （深链/非卡片入口）回退主题的 iOS 滑动推入。
        pageBuilder: (context, state) {
          final origin = CardExpandOrigin.peek();
          final screen = WindowChromeInset(
            // 785：详情页整体上移、不要顶栏（桌面沉浸式壳下顶距 0）。
            bleed: true,
            child: DetailScreen(
              itemId: state.pathParameters['id']!,
              roomMode: state.uri.queryParameters['roomMode'] == 'true',
              roomCode: state.uri.queryParameters['roomCode'],
              serverId: state.uri.queryParameters['server'],
              focusEpisodeId: state.uri.queryParameters['episode'],
              aggregate: state.uri.queryParameters['aggregate'] == 'true',
              // 首帧即渲染详情（背后渐显的不能是骨架屏）。
              initialItem: origin?.$2,
            ),
          );
          final expandDuration = origin != null
              ? CardExpandTransition.duration
              : CoverSlidePageTransitionsBuilder.enterDuration;
          return CustomTransitionPage<void>(
            key: state.pageKey,
            transitionDuration: expandDuration,
            reverseTransitionDuration: expandDuration,
            child: screen,
            transitionsBuilder: (context, animation, secondary, child) {
              final start = origin;
              if (start == null) {
                // 无卡片起点（深链/非卡片入口）→ 主题同款 iOS 滑动推入。
                return CoverSlidePageTransitionsBuilder.build(
                  context,
                  animation,
                  secondary,
                  child,
                );
              }
              return CardExpandTransition(
                animation: animation,
                fromRect: start.$1,
                item: start.$2,
                child: child,
              );
            },
          );
        },
      ),
      GoRoute(
        path: '/tmdb/section/:section',
        builder: (context, state) => WindowChromeInset(
          child: TmdbGridScreen(
            sectionKey: state.pathParameters['section'],
          ),
        ),
      ),
      GoRoute(
        path: '/tmdb/platform/:providerId',
        builder: (context, state) => WindowChromeInset(
          child: TmdbGridScreen(
            providerId:
                int.tryParse(state.pathParameters['providerId'] ?? ''),
          ),
        ),
      ),
      GoRoute(
        path: '/player/:id',
        pageBuilder: (context, state) {
          // PlayerScreen 使用透明 Scaffold + Windows 原生视频子窗口。
          // MaterialPage 会铺一层不透明 Material，遮住下层 HWND；这里改用
          // 不自绘背景的 CustomTransitionPage，让视频区域保持 alpha=0。
          //
          // 698 N85：单人 Qt（Windows、非房间）播放页零尺寸、详情页在
          // 下方透出，本应「可见且可交互」。但 ModalRoute 无条件铺一层
          // 全屏 ModalBarrier（HitTestBehavior.opaque）吞掉所有点击
          //（dismissible=false 时还触发系统 beep）——详情页「可见却点不到」，
          // 返回按钮 onPressed 根本不触发（ESC 是键盘事件不受影响所以能返回）。
          // 单人 Qt 改用 NoBarrierPage（覆写 buildModalBarrier 返回零尺寸），
          // 让详情页可见且可交互；房间/常规模式仍走 CustomTransitionPage
          //（全屏内容自带 hit-test，barrier 照旧挡下层，行为不变）。
          final singleQt = defaultTargetPlatform == TargetPlatform.windows &&
              state.uri.queryParameters['roomCode'] == null &&
              // 与 PlayerScreen.initState 的隐身条件对齐：Qt 不可用（exe 缺失）
              // 时会回退 Flutter 全屏播放器，此时必须保留 barrier 挡下层。
              MpvSessionPlatform.qtPlayerEnabled &&
              (MpvSessionPlatform.qtPlayerExePath ??
                      MpvSessionPlatform.resolveQtPlayerExePath()) !=
                  null;
          // 795：播放器恒暗——亮色系不影响播放器内 UI/玻璃面板。
          final Widget child = HimiBrightnessScope(
            brightness: Brightness.dark,
            child: WindowChromeInset(
            child: PlayerScreen(
              itemId: state.pathParameters['id']!,
              roomCode: state.uri.queryParameters['roomCode'],
              mediaSourceId: state.uri.queryParameters['mediaSourceId'],
              isHost: state.uri.queryParameters['isHost'] == 'true',
              audienceName: state.uri.queryParameters['name'] ?? '',
              serverId: state.uri.queryParameters['server'],
              logoUrl: state.uri.queryParameters['logo'],
              startMs:
                  int.tryParse(state.uri.queryParameters['startMs'] ?? '') ?? 0,
              year: int.tryParse(state.uri.queryParameters['year'] ?? ''),
              kind: state.uri.queryParameters['kind'],
              isAnimation: state.uri.queryParameters['anim'] == '1',
            ),
          ),
          );
          if (singleQt) {
            return NoBarrierPage<void>(
              key: state.pageKey,
              // 649：Windows 原生独立窗口接管时，播放页不渲染可见内容，
              // 详情页需在下方透出 → opaque 必须为 false。
              opaque: false,
              child: child,
            );
          }
          return CustomTransitionPage<void>(
            key: state.pageKey,
            // 773：房间/常规分支 opaque 化（此前误沿用 `opaque: false`）。
            // 房间双窗自带整窗 UI、常规播放器视频层盖满，均无「透出下层」
            // 需求——透明 Scaffold + 玻璃面板会让下层首页从标题带/面板
            // 缝隙透出（真机乱象：LIBITV 胶囊/书签搜索混进标题带、被窗
            // 口按钮压叠）。透出功能只属于上面的单人 Qt 分支。
            opaque: true,
            // 766：CRT 老电视特效**只在退出播放器用**（点返回时本页
            // `_crtClosing` 关机叠层播 380ms「压扁→聚线→收灭」再 pop）。
            //
            // 【为什么进场摘掉 CRT】开机 520ms 期间 `opaque:false` 让下层
            // 首页玻璃树 + 播放页玻璃树**逐帧实绘**（玻璃 BackdropFilter/
            // ShaderFilter 杀掉转场快照合成），叠加窗口摆位与着色器编译，
            // 进房「卡一会儿」（766 真机取证：首帧前 4.4s 空洞）。进场改
            // 纯淡入 150ms；减少动画时直出（瞬时）。
            transitionDuration: const Duration(milliseconds: 150),
            reverseTransitionDuration: const Duration(milliseconds: 150),
            transitionsBuilder: (context, animation, __, ch) {
              final reduce =
                  MediaQuery.maybeDisableAnimationsOf(context) ?? false;
              if (reduce) return ch;
              return FadeTransition(
                opacity: CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeOut,
                ),
                child: ch,
              );
            },
            child: child,
          );
        },
      ),
      GoRoute(
        path: '/room',
        builder: (context, state) => WindowChromeInset(
          child: RoomScreen(
            roomCode: state.uri.queryParameters['code'] ?? '',
            audienceName: state.uri.queryParameters['name'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: '/scan',
        builder: (context, state) =>
            const WindowChromeInset(child: QrScannerScreen()),
      ),
    ],
  );
});
