import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/utils/asset_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/screens/shell/main_shell.dart';
import 'package:himi_syncwatch/screens/shell/nav_bar_registry.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';
import 'package:himi_syncwatch/screens/settings/version_preference_sheet.dart';
import 'package:himi_syncwatch/services/app_icon_service.dart';
import 'package:himi_syncwatch/widgets/app_toast.dart';
import 'package:himi_syncwatch/widgets/glass/glass_controls.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';

/// 外观设置子页：主题色 / 首页轮播与 TMDB 入口 / 分类页每行海报数 /
/// 液态玻璃（开关 + 参数）/ 视频版本偏好（v1.1.233 自「播放器」迁入）。
class AppearanceSettingsScreen extends ConsumerWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return SettingsSubPage(
      pageKey: const ValueKey('appearanceSettingsPage'),
      title: '外观',
      children: [
        // 690：分组玻璃卡片——图标 / 主题 / 布局 / 视频
        SettingsGroupCard(
          icon: Icons.palette_outlined,
          title: '图标与主题',
          children: [
            _AppearanceModeRow(settings: settings),
            const _AppIconSection(),
            const _ThemeColorSection(),
          ],
        ),
        SettingsGroupCard(
          icon: Icons.blur_on_outlined,
          title: '玻璃效果',
          children: [
            settingsSwitchRow(
              tvMode: settings.tvMode,
              icon: Icons.blur_on_outlined,
              title: '液态玻璃',
              subtitle: '液态折射与动态高光；关闭后顶栏保留轻量磨砂，其余面板降级为纯色以提升流畅度',
              value: settings.glassUi,
              onChanged: (v) =>
                  ref.read(settingsProvider.notifier).update(glassUi: v),
            ),
          ],
        ),
        SettingsGroupCard(
          icon: Icons.dashboard_outlined,
          title: '布局',
          children: [
            // 729：TV 端也显示「首页轮播」开关（遥控可聚焦切换）。
            settingsSwitchRow(
              key: const ValueKey('homeCarouselToggle'),
              tvMode: settings.tvMode,
              icon: Icons.view_carousel_outlined,
              title: '首页轮播',
              subtitle: '首页顶部随机海报轮播，每 8 秒切换',
              value: settings.homeCarousel,
              onChanged: (v) =>
                  ref.read(settingsProvider.notifier).update(homeCarousel: v),
            ),
            //（698 N48：删亮版只留暗版——外观模式三档行移除。）
            // 698 N36：导航栏样式仅手机布局显示（底部导航生效处）——
            // TV 走 TV 顶栏、桌面走侧边栏，均无底部导航，隐藏该行；
            // 紧跟「首页轮播」下方（用户拍板排序）。
            if (!settings.tvMode && !isDesktopLayout(context))
              settingsNavRow(
                key: const ValueKey('navBarStyleEntry'),
                context: context,
                tvMode: settings.tvMode,
                icon: Icons.space_dashboard_outlined,
                title: '导航栏样式',
                subtitle:
                    '底部导航栏形态与动效（液态玻璃质感）· 当前：${NavBarStyle.parse(settings.navBarStyle).label}',
                onTap: () => _showNavBarStyleSheet(context, ref),
              ),
            settingsNavRow(
              key: const ValueKey('tmdbSettingsEntry'),
              context: context,
              tvMode: settings.tvMode,
              icon: Icons.local_movies_outlined,
              title: 'TMDB 聚合',
              subtitle: '跨服务器发现电影/剧集，配置 API Key 与观看区域',
              onTap: () => context.push('/settings/general/tmdb'),
            ),
            const _CategoryColumnsSection(),
          ],
        ),
        SettingsGroupCard(
          icon: Icons.movie_outlined,
          title: '视频',
          children: [
            settingsNavRow(
              key: const ValueKey('versionPreferenceEntry'),
              context: context,
              tvMode: settings.tvMode,
              icon: Icons.sort_outlined,
              title: '视频版本偏好',
              subtitle: '多版本资源的排序与默认选用优先级',
              onTap: () => showVersionPreferenceSheet(context, ref),
            ),
          ],
        ),
      ],
    );
  }
}

/// 795：外观模式三档——暗色系（默认）/ 亮色系 / 跟随系统。
class _AppearanceModeRow extends ConsumerWidget {
  const _AppearanceModeRow({required this.settings});

  final AppSettings settings;

  static String labelOf(String mode) => switch (mode) {
        'light' => '亮色系',
        'system' => '跟随系统',
        _ => '暗色系',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return settingsNavRow(
      key: const ValueKey('appearanceModeEntry'),
      context: context,
      tvMode: settings.tvMode,
      icon: Icons.brightness_6_outlined,
      title: '外观模式',
      subtitle: '当前：${labelOf(settings.appearanceMode)}',
      onTap: () => _show(context, ref, settings.appearanceMode),
    );
  }

  Future<void> _show(
      BuildContext context, WidgetRef ref, String current) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).bottomSheetTheme.backgroundColor,
      shape: Theme.of(context).bottomSheetTheme.shape,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text('外观模式',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            for (final mode in const ['dark', 'light', 'system'])
              ListTile(
                key: ValueKey('appearanceMode_$mode'),
                title: Text(labelOf(mode)),
                trailing: mode == current
                    ? Icon(Icons.check_rounded,
                        color: Theme.of(ctx).colorScheme.primary)
                    : null,
                onTap: () => Navigator.of(ctx).pop(mode),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked != null) {
      await ref.read(settingsProvider.notifier).update(appearanceMode: picked);
    }
  }
}

/// 分类页每行海报数分节：滑块 0 = 自动，1~14 = 指定列数。
class _CategoryColumnsSection extends ConsumerWidget {
  const _CategoryColumnsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final columns =
        ref.watch(settingsProvider.select((s) => s.categoryColumns));
    final sliderValue = (columns ?? 0).toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 2),
          child: Text(
            '分类页每行海报数',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text(
            '0 = 自动跟随屏幕（TV 默认每行 8 个）；指定后屏幕放不下时'
            '自动压缩为可显示的最大列数',
            style: TextStyle(fontSize: 12, color: HimiText.t62(context), height: 1.5),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              SizedBox(
                width: 72,
                child: Text(
                  columns == null ? '自动' : '每行 $columns 个',
                  key: const ValueKey('categoryColumnsValue'),
                  style: TextStyle(fontSize: 13, color: HimiText.secondary(context)),
                ),
              ),
              Expanded(
                child: GlassSlider(
                  key: const ValueKey('categoryColumnsSlider'),
                  label: columns == null ? '自动' : '$columns',
                  min: 0,
                  max: 14,
                  divisions: 14,
                  value: sliderValue,
                  onChanged: (v) {
                    final n = v.round();
                    ref
                        .read(settingsProvider.notifier)
                        .update(categoryColumns: n == 0 ? null : n);
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// 主题色分节：预设色板 +「默认」+ 色相/饱和/明度滑块 + 三段渐变预览。
class _ThemeColorSection extends ConsumerStatefulWidget {
  const _ThemeColorSection();

  @override
  ConsumerState<_ThemeColorSection> createState() => _ThemeColorSectionState();
}

class _ThemeColorSectionState extends ConsumerState<_ThemeColorSection> {
  static const List<int> _presets = [
    0xFF6366F1,
    0xFF8B5CF6,
    0xFFEC4899,
    0xFFF87171,
    0xFFFB923C,
    0xFFFACC15,
    0xFF4ADE80,
    0xFF2DD4BF,
    0xFF22D3EE,
    0xFF38BDF8,
    0xFF60A5FA,
    0xFF94A3B8,
  ];

  late HSVColor _hsv;

  @override
  void initState() {
    super.initState();
    final stored = ref.read(settingsProvider).themeColor;
    _hsv = HSVColor.fromColor(
      stored == null ? UiTokens.defaultThemeColor : Color(stored),
    );
  }

  void _commit(Color color) {
    final a = (color.a * 255).round() & 0xff;
    final r = (color.r * 255).round() & 0xff;
    final g = (color.g * 255).round() & 0xff;
    final b = (color.b * 255).round() & 0xff;
    ref
        .read(settingsProvider.notifier)
        .update(themeColor: (a << 24) | (r << 16) | (g << 8) | b);
  }

  void _setHSV({double? hue, double? saturation, double? value}) {
    setState(() {
      _hsv = HSVColor.fromAHSV(
        1,
        hue ?? _hsv.hue,
        saturation ?? _hsv.saturation,
        value ?? _hsv.value,
      );
    });
    _commit(_hsv.toColor());
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(settingsProvider.select((s) => s.themeColor));
    final base = Theme.of(context).scaffoldBackgroundColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 2),
          child: Text(
            '主题色',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(
            '自定义首页与底部导航的背景渐变，默认紫色，可自选颜色',
            style: TextStyle(fontSize: 12, color: HimiText.t62(context), height: 1.5),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _block(
                key: const ValueKey('themeColorDefault'),
                // 755：默认 = 紫色（视觉如实；点击仍存 null 走默认）。
                color: UiTokens.defaultThemeColor,
                selected: current == null,
                onTap: () => ref
                    .read(settingsProvider.notifier)
                    .update(themeColor: null),
                child: Text(
                  '默认',
                  style: TextStyle(fontSize: 11, color: HimiText.secondary(context)),
                ),
              ),
              for (var i = 0; i < _presets.length; i++)
                _block(
                  key: ValueKey('themeColorBlock_$i'),
                  color: Color(_presets[i]),
                  selected: current == _presets[i],
                  onTap: () {
                    setState(
                        () => _hsv = HSVColor.fromColor(Color(_presets[i])));
                    _commit(Color(_presets[i]));
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(UiTokens.radiusMd),
            child: SizedBox(
              height: 44,
              width: double.infinity,
              child: DecoratedBox(
                key: const ValueKey('themeColorPreview'),
                decoration: BoxDecoration(
                  // 698 N46：预览 = 平色底 + 主题色轻混（背景已走海报
                  // 底部色场，此处仅示意主题色点缀观感）。
                  color: current == null
                      ? base
                      : Color.lerp(base, Color(current), 0.22),
                ),
                child: Center(
                  child: Text(
                    current == null ? '默认紫色' : '预览',
                    style: TextStyle(
                      fontSize: 12,
                      color: HimiText.secondary(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        _hsvSlider(
          label: '色相',
          sliderKey: const ValueKey('themeHueSlider'),
          min: 0,
          max: 360,
          value: _hsv.hue,
          onChanged: (v) => _setHSV(hue: v),
        ),
        _hsvSlider(
          label: '饱和',
          sliderKey: const ValueKey('themeSatSlider'),
          min: 0,
          max: 100,
          value: _hsv.saturation * 100,
          onChanged: (v) => _setHSV(saturation: v / 100),
        ),
        _hsvSlider(
          label: '明度',
          sliderKey: const ValueKey('themeValSlider'),
          min: 0,
          max: 100,
          value: _hsv.value * 100,
          onChanged: (v) => _setHSV(value: v / 100),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _block({
    required Key key,
    required Color? color,
    required bool selected,
    required VoidCallback onTap,
    Widget? child,
  }) {
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(UiTokens.radiusMd),
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color ?? HimiColors.of(context).inputFill,
          borderRadius: BorderRadius.circular(UiTokens.radiusMd),
          border: Border.all(
            color: selected ? HimiText.primary(context) : HimiText.t24(context),
            width: selected ? 2.5 : 1,
          ),
        ),
        child: child ??
            (selected
                ? Icon(Icons.check, size: 18, color: HimiText.primary(context))
                : null),
      ),
    );
  }

  Widget _hsvSlider({
    required String label,
    required Key sliderKey,
    required double min,
    required double max,
    required double value,
    required ValueChanged<double> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: HimiText.secondary(context)),
            ),
          ),
          Expanded(
            child: GlassSlider(
              key: sliderKey,
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// 应用图标切换分组：默认 + 备用图标（仅 Android 手机 / iOS 显示）。
class _AppIconSection extends ConsumerWidget {
  const _AppIconSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    // 仅手机端（Android/iOS）非 TV 显示；Windows/桌面/TV 无此功能。
    if (tvMode || !AppIconService.isSupported) {
      return const SizedBox.shrink();
    }
    final current = ref.watch(settingsProvider.select((s) => s.appIcon));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 2),
          child: Text(
            '应用图标',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            '选择桌面图标外观（Android 首次切换会重启应用，之后切换会刷新界面；若桌面仍未刷新，可重启手机或清除桌面启动器缓存。iOS 会弹系统提示）',
            style: TextStyle(fontSize: 12, color: HimiText.t62(context), height: 1.5),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 18,
            runSpacing: 12,
            children: [
              for (final option in AppIconService.options)
                _AppIconTile(
                  option: option,
                  selected: current == option.id,
                  onTap: () => _apply(context, ref, option.id),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Future<void> _apply(
    BuildContext context,
    WidgetRef ref,
    String? id,
  ) async {
    final previous = ref.read(settingsProvider).appIcon;
    if (previous == id) return;
    try {
      // 先落盘再切原生：Android 切换可能触发进程重启，若等原生返回再保存，
      // 重启后的启动自愈会按旧值把图标改回去。
      await ref.read(settingsProvider.notifier).update(appIcon: id);
      await AppIconService.apply(id);
    } catch (e) {
      await ref.read(settingsProvider.notifier).update(appIcon: previous);
      // 带底层错误详情：iOS 公开 API 会回传系统 error，便于远程定位
      if (context.mounted) showAppToast(context, '切换图标失败：$e');
    }
  }
}

class _AppIconTile extends StatelessWidget {
  const _AppIconTile({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final AppIconOption option;
  final bool selected;
  final VoidCallback onTap;

  static const double _size = 64;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return GestureDetector(
      key: ValueKey('appIcon_${option.id ?? 'default'}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                Container(
                  width: _size,
                  height: _size,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(UiTokens.radiusMd),
                    border: Border.all(
                      color: selected ? accent : HimiText.t24(context),
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(UiTokens.radiusMd),
                    // 681：按显示尺寸（_size=64）解码
                    child: assetImage(
                      context,
                      option.asset,
                      displayWidth: _size,
                      fit: BoxFit.cover,
                      quality: FilterQuality.medium,
                    ),
                  ),
                ),
                if (selected)
                  Positioned(
                    right: 2,
                    bottom: 2,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.check,
                          size: 12, color: HimiText.primary(context)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              option.label,
              style: TextStyle(
                fontSize: 12,
                color: selected ? accent : HimiText.secondary(context),
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// 「导航栏样式」选择弹层（698 N15-E）：注册表枚举单选，选中即生效。

_showNavBarStyleSheet(BuildContext context, WidgetRef ref) {
  showModalBottomSheet<void>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Consumer(
        builder: (context, ref, _) {
          final current = NavBarStyle.parse(
            ref.watch(settingsProvider.select((s) => s.navBarStyle)),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final style in NavBarStyle.values)
                RadioListTile<NavBarStyle>(
                  value: style,
                  groupValue: current,
                  title: Text(style.label),
                  subtitle: Text(switch (style) {
                    NavBarStyle.glassCapsule => '液滴安静跟随，可拖动切换标签',
                    NavBarStyle.fluidGlass => '弹簧过冲 + 液滴拉伸 + 图标弹跳（液态玻璃开关控制双形态）',
                    NavBarStyle.squircle => '悬浮方块跳槽弹滑 + 图标接力 + 标签胶囊（视频动效）',
                  }),
                  onChanged: (v) {
                    if (v == null) return;
                    ref
                        .read(settingsProvider.notifier)
                        .update(navBarStyle: v.name);
                    Navigator.of(sheetContext).pop();
                  },
                ),
            ],
          );
        },
      ),
    ),
  );
}
