import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/core/page_transitions.dart';
import 'package:himi_syncwatch/widgets/artwork_ambient_background.dart';
import 'package:himi_syncwatch/core/router.dart';
import 'package:himi_syncwatch/core/scroll_behavior.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/tv_sync_provider.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/widgets/boot_skeleton_gate.dart';
import 'package:himi_syncwatch/widgets/skeleton.dart';
import 'package:himi_syncwatch/widgets/glass/glass_pipeline_warmup.dart';
import 'package:himi_syncwatch/widgets/glass/motion_light_driver.dart';
import 'package:himi_syncwatch/widgets/trakt_deep_link_listener.dart';
import 'package:himi_syncwatch/widgets/tv/tv_remote_shell.dart';
import 'package:himi_syncwatch/widgets/window_title_bar.dart';
import 'package:himi_syncwatch/widgets/windows_global_hotkeys.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

class HimiSyncApp extends ConsumerWidget {
  const HimiSyncApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    // 708：主题色接入 ColorScheme（未设 = 靛蓝，视觉零变化）。
    final themeColor =
        ref.watch(settingsProvider.select((s) => s.themeColor));
    // 795：外观模式三档——暗色系（默认）/ 亮色系 / 跟随系统。
    final appearanceMode =
        ref.watch(settingsProvider.select((s) => s.appearanceMode));
    final themeMode = switch (appearanceMode) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
    //（698 N48：删亮版只留暗版——恒深色主题，现有暗版观感不变。）

    // 703e B2：玻璃主题固定默认（拍板「固定现默认参数」）——调参滑杆已移除，
    // 恒定 iOS 27 原厂校准。
    // TV 端局域网同步常驻服务（tvMode 时启动 HTTP 配对/同步 + UDP 广播）
    ref.watch(tvSyncProvider);

    // 832：Windows 按 liquid_glass_widgets 官方定位钉档——根层把全 Windows
    // 钉在 minimal（BackdropFilter 磨砂、零 shader），页面首开排除 shader
    // 现场编译嫌疑；首页胶囊子树（desktop_shell 的 GlassShaderZone）再钉回
    // standard 轻量 shader 真折射。
    //
    // min=max=initial + allowStepUp=false = **静态钉档**：floor=ceiling，
    // Phase 2 基准被 initialQuality 跳过、Phase 3 hysteresis 无处可去——
    // 703e R1 拍板「移除热降档、观感恒定」的语义不受影响。
    // warmUpMode 保持 auto（官方：Windows 只预载 standard，767 已对齐）。
    // Skia/Web 兜底：给包内 GlassEffect 提供背景采样键（Impeller 不需要）。
    final glassCeiling =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    return LiquidGlassWidgets.wrap(
      // MaterialApp 必须桥接 ThemeMode 亮度，否则 OS 深浅色与
      // 应用主题不一致时玻璃描边/投影会消失（包文档要求）。
      brightnessResolver: Theme.maybeBrightnessOf,
      theme: const GlassThemeData.ios27(),
      adaptiveQuality: glassCeiling,
      adaptiveConfig: const GlassAdaptiveScopeConfig(
        minQuality: GlassQuality.minimal,
        maxQuality: GlassQuality.minimal,
        initialQuality: GlassQuality.minimal,
        allowStepUp: false,
      ),
      child: LiquidGlassScope(
        child: MaterialApp.router(
          title: 'HIMI',
          debugShowCheckedModeBanner: false,
          // 687：统一滚动手感——手机 iOS 式回弹、桌面 Clamping +
          // 鼠标可拖动 + 细滚动条（详见 HimiScrollBehavior）。
          scrollBehavior: const HimiScrollBehavior(),
          // TV 模式：焦点事件链上挂遥控器按键层（方向键滚动贯通 + OK 作用域落焦）
          // + directional 导航模式（Slider 只消费左右键，上下放行给焦点导航）
          builder: (context, child) {
            final subtree = child ?? const SizedBox.shrink();
            // 全平台统一 standard 玻璃路径（自带 RepaintBoundary 捕获）；
            // iOS 不再挂 premium 专用根层 AdaptiveLiquidGlassLayer。
            final modeSubtree =
                tvMode ? TvRemoteShell(child: subtree) : subtree;
            // 695：Windows 全局键（Space=暂停/播放、ESC=退全屏/返回/房间
            // 解散确认）——挂根部让任意 Flutter 页面都生效。
            // 698 N47：背景四合一（海报底部色场 + 明暗保色 + 暗角聚光）
            // 全局层——覆盖所有路由（shell 分支 / push 独立页 / 弹层下方），
            // 首页与非首页同款；shellBackground key 保留（测试/回退定位）。
            return MotionLightDriver(
              // 703e S2：滚动速度驱动玻璃光角（酷安沉浸光感）。
              child: TraktDeepLinkListener(
              child: WindowsGlobalHotkeys(
                // 698 N74d：玻璃采样源——背景层纳入 scope（Windows Skia
                // standard 只采样背景[不卡]；Impeller premium 真透底不截帧，
                // 透视全内容零开销）。
                // 802：骨架屏共享微光 ticker（全站单控制器，引用计数起停）。
                child: SkeletonScope(
                child: BootSkeletonGate(
                  // 713（R2）：Windows 首帧只画纯色骨架（零玻璃），着色器
                  // 编译挪到窗口已可见之后——窗口 Show 不再被编译风暴拖 13s。
                  child: Stack(
                    fit: StackFit.passthrough,
                    children: [
                      // 703d I4：启动期管线预热（先绘制、被下方不透明色场
                      // 盖住 → 用户不可见；Impeller 首用管线编译提前到启动期，
                      // 消第一次滑动的编译抖动）。713 起随真树一起挂载（骨架门
                      // 之后），不再落进首帧。
                      const Positioned.fill(child: GlassPipelineWarmup()),
                      Positioned.fill(
                        child: GlassBackgroundSource(
                          child: KeyedSubtree(
                            key: posterBackdropKey,
                            // 700（背景方案换代）：沉浸式氛围背景——全站唯一
                            // 背景层（轮播/详情色源驱动，所有页面透出）。
                            child: const ArtworkAmbientBackground(),
                          ),
                        ),
                      ),
                      // 768：**不再全局下沉**（767 的 Padding(top: 44) 包整
                      // 棵 shell，把 ⌐ 形玻璃与手势层也拖低 44px——玻璃柱不
                      // 贴顶、手势层压住页面顶部控件吞点击）。下沉改为只
                      // 作用于页面内容：shell 在自己内容区下沉，顶级 push
                      // 路由由 WindowChromeInset 下沉。背景层全高不受影响。
                      modeSubtree,
                      // 767：全局窗口控制覆盖层（三钮 + 右上拖拽带）。
                      // 779：房间模式（frameless=false）不画——交给系统标题栏。
                      const _FramelessWindowChrome(),
                    ],
                  ),
                ),
                ),
              ),
              ),
            );
          },
          // 795：重新接入亮色系——暗色系（默认）/ 亮色系 / 跟随系统。
          themeMode: themeMode,
          theme: _buildHimiTheme(Brightness.light, themeColor),
          darkTheme: _buildHimiTheme(Brightness.dark, themeColor),
          routerConfig: router,
        ),
      ),
    );
  }

  /// 698 N43：明暗双套主题——明主题前景语义色反转（onSurface 近黑、
  /// 灰阶平移、AppBar/导航文字随明度），海报叠字恒白由各图片层自管。
  ///
  /// 708：seed 接**主题色**（`themeColor ?? #6366F1`）——未设置主题色时
  /// 视觉与旧版零变化；设置后 `primary` 用主题原色（不被 fromSeed 色调
  /// 映射洗掉），`onPrimary` 按亮度选深/浅字保证对比度（浅色主题配深字）。
  /// 708：主题色 → ColorScheme。primary 保主题原色（绕过 fromSeed 的色调
  /// 映射——浅色主题如薄荷会被映成近白），onPrimary 按亮度选深/浅字。
  static ColorScheme _accentColorScheme(Brightness brightness, int? themeColor) {
    final accent =
        themeColor != null ? Color(themeColor) : UiTokens.defaultThemeColor;
    return ColorScheme.fromSeed(seedColor: accent, brightness: brightness)
        .copyWith(
      primary: accent,
      onPrimary: accent.computeLuminance() > 0.55
          ? const Color(0xFF1A1C1E)
          : Colors.white,
    );
  }

  /// 测试注入点：按亮度构建应用主题（暗色/亮色色板）。
  @visibleForTesting
  static ThemeData buildHimiTheme(Brightness brightness, int? themeColor) =>
      _buildHimiTheme(brightness, themeColor);

  static ThemeData _buildHimiTheme(Brightness brightness, int? themeColor) {
    final hc = HimiColors.forBrightness(brightness);
    return ThemeData(
            // 698 N10-A：全应用默认字体 MiSans（子集四字重，四端观感一致；
            // 生僻字回落系统字）。评分行/元数据行开 tnum 等宽数字见
            // [RatingsBadgeRow]/[_MetaRow]。
            fontFamily: 'MiSans',
            fontFamilyFallback: const [
              'PingFang SC',
              'HarmonyOS Sans SC',
              'Microsoft YaHei',
              'Noto Sans SC',
              'sans-serif',
            ],
            colorScheme: _accentColorScheme(brightness, themeColor),
            scaffoldBackgroundColor: hc.pageBg,
            useMaterial3: true,
            // 687：页面转场——手机（含鸿蒙）iOS 横滑（比 Android 默认 Zoom
            // 自然），桌面淡入上移（不抢眼）。
            //
            // 697：改为运行时构建（见 [buildHimiPageTransitions]）——常量 map
            // 里写不了 `TargetPlatform.ohos`（stock SDK 无该枚举值），鸿蒙
            // 曾因此落到框架兜底的 Zoom 缩放。
            pageTransitionsTheme: buildHimiPageTransitions(),
            // 聚焦可见反馈（TV 遥控器导航：ListTile/Switch/IconButton 等）
            focusColor: const Color(0x888B5CF6),
            hoverColor: const Color(0x338B5CF6),
            // 顶栏玻璃条需透明，由各页 GlassBackdrop 提供模糊背景
            appBarTheme: AppBarTheme(
              backgroundColor: Colors.transparent,
              foregroundColor: hc.textPrimary,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
            ),
            navigationBarTheme: NavigationBarThemeData(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              indicatorColor: hc.navIndicator,
              labelTextStyle: WidgetStatePropertyAll(
                TextStyle(
                  fontSize: 11,
                  color: hc.textPrimary,
                ),
              ),
            ),
            // 设置行统一规格（SettingsRowSpec）的协调面：设置页/弹层里残留的
            // `ListTile`（版本偏好弹层等）与玻璃行同字号/留白/图标语言，
            // 不再用 Material 默认 16/14/56 规格打架。
            listTileTheme: ListTileThemeData(
              iconColor: hc.iconMuted,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              horizontalTitleGap: 12,
              minLeadingWidth: 30,
              minVerticalPadding: 8,
              titleTextStyle: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1.3,
                color: hc.textPrimary,
              ),
              subtitleTextStyle: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: hc.textSecondary,
              ),
            ),
            // 弹层半透明近似（主题级，不加模糊以控制开销）
            dialogTheme: DialogThemeData(
              backgroundColor: hc.popupBg,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(24)),
                side: BorderSide(color: hc.border),
              ),
            ),
            bottomSheetTheme: BottomSheetThemeData(
              backgroundColor: hc.popupBg,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                side: BorderSide(color: hc.border),
              ),
            ),
          );
  }
}

/// 779：自绘窗口 chrome 门控——仅「Windows + 无边框模式」渲染。
///
/// 房间模式回退到系统标题栏（`frameless=false`）时不画自绘三钮/拖拽带。
class _FramelessWindowChrome extends StatelessWidget {
  const _FramelessWindowChrome();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: WindowControls.frameless,
      builder: (context, on, _) {
        if (!on || !WindowControls.isSupported) return const SizedBox.shrink();
        return const WindowControlsOverlay();
      },
    );
  }
}
