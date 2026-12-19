import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/shell/shell_side_drawer.dart';
import 'package:himi_syncwatch/widgets/media_search_button.dart';
import 'package:himi_syncwatch/widgets/server_title_dropdown.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/core/himi_text.dart';

/// TV 模式专属顶部横排导航栏（固定常驻，不随滚动隐藏）。
///
/// 形态：通栏玻璃条，左侧服务器标题胶囊（单焦点：OK 打开服务器下拉；
/// 回首页由遥控器返回键承担，顶栏不设首页图标），右侧依次
/// 搜索 / 三个纯图标导航项（首页不占图标位，故从 index 1 起；
/// 声网配置（index 3）TV 模式整体隐藏，不参与遍历；
/// 图标经 Semantics 保留无障碍标签；TV 模式不提供房间入口）；
/// 每项 [TvFocusable] 获得 D-pad 焦点，左右键切换、OK 进入。
/// 复用壳层导航数据（kShellNavLabels/Icons/SelectedIcons）与薄荷青选中色。
class TvTopNavBar extends StatelessWidget {
  const TvTopNavBar({
    super.key,
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  /// TV 模式隐藏的导航分支（声网配置，index 3）：顶栏不渲染；
  /// [MainShell] 据此在 currentIndex 命中时兜底回首页。
  static const int hiddenAgoraIndex = 3;

  @override
  Widget build(BuildContext context) {
    final safeTop = MediaQuery.viewPaddingOf(context).top;
    final hc = HimiColors.of(context);
    return Container(
      padding: EdgeInsets.only(top: safeTop),
      decoration: BoxDecoration(
        color: hc.isDark ? const Color(0x0AFFFFFF) : hc.glassTintSoft,
        border: Border(
          bottom: BorderSide(
              color: hc.isDark ? const Color(0x26FFFFFF) : hc.border),
        ),
      ),
      child: SizedBox(
        height: 60,
        child: Row(
          children: [
            // 标题占满剩余空间的左对齐区：空间不足时内部省略号收缩，
            // 右侧按钮与导航项始终贴右
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: const Padding(
                  padding: EdgeInsets.only(left: 24),
                  child: ServerTitleDropdown(),
                ),
              ),
            ),
            const MediaSearchButton(),
            for (var i = 1; i < kShellNavLabels.length; i++)
              if (i != hiddenAgoraIndex)
                _TvTopNavItem(
                  index: i,
                  selected: i == currentIndex,
                  onTap: () => onSelect(i),
                ),
            const SizedBox(width: 20),
          ],
        ),
      ),
    );
  }
}

class _TvTopNavItem extends StatelessWidget {
  const _TvTopNavItem({
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // 705：图标换自绘 PNG，选中态颜色跟随主题。
    final icon = Consumer(builder: (context, ref, _) {
      final accent = selected
          ? UiTokens.navAccent(
              ref.watch(settingsProvider.select((s) => s.themeColor)))
          : HimiText.t62(context);
      // 718：按素材**墨迹**反算盒尺寸（各图占比不同）——搜索不再突兀、
      // 导航不再偏小、outline/selected 切换时墨迹尺寸不变（无跳变）。
      final asset =
          selected ? NavIcons.selected[index] : NavIcons.outlines[index];
      return TintableIcon(
        asset,
        size: UiTokens.tvIconSizeFor(asset),
        fallback:
            selected ? kShellNavSelectedIcons[index] : kShellNavIcons[index],
        color: accent,
      );
    });
    // 纯图标（文字仅经 Semantics 供屏幕阅读器读出）：
    // 固定 44×44 方块便于 D-pad 焦点对齐
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: TvFocusable(
        radius: 12,
        onTap: onTap,
        child: Semantics(
          label: kShellNavLabels[index],
          button: true,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: selected
                  ? HimiColors.of(context).navIndicator
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(UiTokens.radiusMd),
            ),
            alignment: Alignment.center,
            child: icon,
          ),
        ),
      ),
    );
  }
}
