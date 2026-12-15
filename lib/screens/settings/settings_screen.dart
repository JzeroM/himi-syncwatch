import 'package:flutter/material.dart';
import 'package:himi_syncwatch/screens/shell/desktop_shell.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/core/himi_text.dart';

/// 设置主页（690 方案）：**六个分类玻璃卡片**。
///
/// ## 为什么改
///
/// 旧实现是 5 行 `ListTile` + `Divider`——Material 默认列表，与整套液态
/// 玻璃风格完全不搭（整个应用最不「玻璃」的页面）。
///
/// 现在每个分类是一张独立玻璃卡片：
/// - 图标 36×36 圆形主色渐变底
/// - 悬停上浮 + 主色描边（TV 焦点环）
/// - 响应式列数：手机 1 列 / 平板 2 列 / 宽屏 3 列
///
/// ## 690 新增「数据」分类
///
/// 缓存管理从「通用」迁到独立的「数据」页（路由 `/settings/data`）。
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  /// 722：非 TV 顶栏总高（设置 + SETTINGS 两段）单一真相源——
  /// AppBar 与 body 避让共用，根治重叠。HIMI 行已按拍板去掉。
  static const double topBarHeight = 70;

  /// 分类定义（key 保持向后兼容，测试依赖）。
  static const _categories = <_CategorySpec>[
    _CategorySpec(
      keyName: 'settingsCategoryAppearance',
      icon: Icons.palette_outlined,
      title: '外观',
      subtitle: '主题色、分类页每行海报数、液态玻璃',
      route: '/settings/appearance',
    ),
    _CategorySpec(
      keyName: 'settingsCategoryPlayer',
      icon: Icons.play_circle_outlined,
      title: '播放器',
      subtitle: '引擎设置、片头片尾、网速、弹幕',
      route: '/settings/player',
    ),
    _CategorySpec(
      keyName: 'settingsCategoryGeneral',
      icon: Icons.tune_outlined,
      title: '通用',
      subtitle: 'TV 模式、同步到 TV、顶栏时间、导出日志',
      route: '/settings/general',
    ),
    // 690：新增「数据」——缓存管理独立成页
    _CategorySpec(
      keyName: 'settingsCategoryData',
      icon: Icons.storage_outlined,
      title: '数据',
      subtitle: '清理图片、弹幕、临时文件与诊断日志',
      route: '/settings/data',
    ),
    _CategorySpec(
      keyName: 'settingsCategoryExperimental',
      icon: Icons.science_outlined,
      title: '实验性',
      subtitle: '渲染兼容模式、播放调试面板、深度诊断',
      route: '/settings/experimental',
    ),
    _CategorySpec(
      keyName: 'settingsCategoryAbout',
      icon: Icons.info_outlined,
      title: '关于',
      subtitle: '版本信息、检查更新',
      route: '/settings/about',
    ),
  ];

  /// 698 N72：设置子页 push——防重入（静态进行中标记）+ 崩溃兜底
  ///（Bad state 竞态捕获，防 Windows 闪退）。
  static bool _pushingCategory = false;

  static void _pushCategory(BuildContext context, String route) {
    if (_pushingCategory || !context.mounted) return;
    _pushingCategory = true;
    // 698 N73：防连点（微任务清——不卡跨测试）；push 同步执行
    //（中途态已由 _goBranch popUntil 微任务让位根治，无需帧延后）。
    Future.microtask(() => _pushingCategory = false);
    try {
      context.push(route);
    } catch (e) {
      // 698 N72：竞态异常兜底（不传播引擎）。
      debugPrint('N73 设置 push 竞态兜底: $e');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    // 721：HIMI / SETTINGS 副题字色跟随主题色（拍板）。
    final accent = UiTokens.navAccent(
        ref.watch(settingsProvider.select((s) => s.themeColor)));

    return Scaffold(
      key: const ValueKey('settingsPage'),
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: tvMode ? const Text('设置') : _SettingsHeader(accent: accent),
        centerTitle: !tvMode,
        toolbarHeight: tvMode ? kToolbarHeight : SettingsScreen.topBarHeight,
        backgroundColor: Colors.transparent,
        elevation: 0,
        flexibleSpace: const GlassBackdrop(),
      ),
      body: DesktopSafeBody(
        child: LayoutBuilder(
        builder: (context, constraints) {
          // 690：响应式列数——手机 1 / 平板 2 / 宽屏 3。
          final width = constraints.maxWidth;
          final columns = width >= 1100 ? 3 : (width >= 640 ? 2 : 1);
          const gap = 12.0;
          final pad = 16.0;
          final itemWidth =
              (width - pad * 2 - gap * (columns - 1)) / columns;

          // 690：用 `ListView`（而非 SingleChildScrollView + Wrap）——
          // TV 的「两段式 OK」靠 `traversalDescendants` 找首个可聚焦项，
          // `Wrap` 下的焦点遍历顺序不稳定（真机/测试都会落不到焦）。
          // ListView 是 Sliver 列表，遍历顺序与旧实现一致。
          final rows = (_categories.length + columns - 1) ~/ columns;
          return ListView.builder(
            padding: EdgeInsets.fromLTRB(
              pad,
              tvMode
                  ? GlassConfig.topInsetOf(context) + 8
                  : GlassConfig.bodyTopInsetOf(context),
              pad,
              GlassConfig.bottomReserveOf(context),
            ),
            itemCount: rows,
            itemBuilder: (context, row) {
              return Padding(
                padding: EdgeInsets.only(bottom: gap),
                child: Row(
                  children: [
                    for (var c = 0; c < columns; c++) ...[
                      if (row * columns + c < _categories.length)
                        SizedBox(
                          width: itemWidth,
                          child: SettingsCategoryCard(
                            key: ValueKey(
                                _categories[row * columns + c].keyName),
                            icon: _categories[row * columns + c].icon,
                            title: _categories[row * columns + c].title,
                            subtitle: _categories[row * columns + c].subtitle,
                            tvMode: tvMode,
                            onTap: () {
                              // 698 N73：分支切换进行中忽略点击（epoch
                              // 未稳不 push——中途态跳错根治）。
                              if (context.mounted) {
                                _pushCategory(
                                    context, _categories[row * columns + c].route);
                              }
                            },
                          ),
                        )
                      else
                        SizedBox(width: itemWidth),
                      if (c < columns - 1) const SizedBox(width: gap),
                    ],
                  ],
                ),
              );
            },
          );
        },
      )),
    );
  }
}

/// 722 设置页顶栏（非 TV）：两段式居中——「设置」（白）/「— SETTINGS —」
/// （主题色 + 两侧细线）。HIMI 行按拍板去掉；副题字色跟随主题色。
class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader({required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '设置',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            letterSpacing: 3,
            color: HimiText.primary(context),
            height: 1.2,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 56,
              height: 1,
              child: ColoredBox(
                    color: HimiColors.of(context).isDark
                        ? Colors.white30
                        : HimiColors.of(context).border),
            ),
            const SizedBox(width: 10),
            Text(
              'SETTINGS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 3.5,
                color: accent,
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 56,
              height: 1,
              child: ColoredBox(
                    color: HimiColors.of(context).isDark
                        ? Colors.white30
                        : HimiColors.of(context).border),
            ),
          ],
        ),
      ],
    );
  }
}

/// 分类卡片定义（纯数据）。
class _CategorySpec {
  const _CategorySpec({
    required this.keyName,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.route,
  });

  final String keyName;
  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
}
