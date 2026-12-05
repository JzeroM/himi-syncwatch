import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/utils/motion.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/glass/glass_controls.dart';
import 'package:himi_syncwatch/widgets/glass/scroll_glass_scope.dart';
import 'package:himi_syncwatch/widgets/pressable_scale.dart';
import 'package:himi_syncwatch/widgets/tv/tv_app_bar_icon_button.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/widgets/tv/tv_option_dialog.dart';

/// 设置页公共件：说明文案、选项下拉行、TV 描边包装、分类子页脚手架。
/// 各分类子页（外观/播放器/通用/实验性）共用，避免重复实现。

/// 设置子页统一背景：与壳层同源的主题色三段渐变（不透明）。
/// 过渡期间背景恒定，避免「两页堆叠 / 先默认色再主题色」。
class SettingsPageBackground extends ConsumerWidget {
  const SettingsPageBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DecoratedBox(
      decoration: BoxDecoration(
        // 698 N44：非首页同款全屏海报氛围洗（main_shell PosterBackdrop 透出）。
                  color: Colors.transparent,
      ),
      child: child,
    );
  }
}

/// 设置子页统一推入过渡：淡入淡出（两端一致，替代 iOS 滑动/Android 缩放）。
Route<T> settingsFadeRoute<T>(WidgetBuilder builder) => PageRouteBuilder<T>(
      // 700（补充 #2）：转场时长走 [MotionTransition] 全站统一。
      transitionDuration: MotionTransition.modalIn,
      reverseTransitionDuration: MotionTransition.modalOut,
      pageBuilder: (context, _, __) => builder(context),
      transitionsBuilder: (context, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );

String audioRendererDescription(String renderer) {
  switch (renderer) {
    case 'auto':
      return '使用系统默认音频后端';
    case 'AAudio':
      return 'AAudio：现代低延迟后端';
    case 'OpenSL':
      return 'OpenSL：时钟精度更高，改善 TrueHD 等音频流畅性';
    case 'AudioTrack':
      return 'AudioTrack：兼容性最好的传统后端（TV 默认）';
    default:
      return '建议默认使用自动';
  }
}

String videoOutputDescription(String output) {
  switch (output) {
    case 'tunnel':
      return '解码器直写纹理，绕过 mdk GL 渲染（画面异常时尝试）';
    case 'surfaceViewDirect':
      return '独立显示层 + 解码器直写，最省性能（4K HDR 卡顿时首选）；'
          'HDR 颜色交系统处理，不支持 mdk 截图';
    case 'surfaceView':
      return '独立显示层，绕过 Flutter 合成，TV 全分辨率输出（TV 默认）';
    case 'texture':
      return 'Flutter 纹理通道';
    default:
      return '建议默认使用纹理通道';
  }
}

// ═══════════════════════════════════════════════════════════════
// 统一行规格（A）：四段式「图标 + 标题 + 副标题 + 右控件」
// ═══════════════════════════════════════════════════════════════

/// 设置行统一规格 token（治本：行高/字号/留白/图标尺寸一处定义）。
///
/// `ListTile` 的默认规格（16px 标题 / 14px 副标题 / 56 行高 / 24 图标）
/// 与液态玻璃风格打架，设置页所有行统一走 [SettingsRow] 的这套值；
/// `lib/core/app.dart` 的 `listTileTheme` 与之协调（弹层内残留的
/// `ListTile` 观感一致）。
abstract final class SettingsRowSpec {
  /// 行图标尺寸（outlined 图标语言）。
  static const double iconSize = 20;

  /// 图标槽宽（图标左对齐，保证各行标题起始 x 对齐）。
  static const double iconSlotWidth = 30;

  /// 图标槽与文字列的间距。
  static const double iconGap = 12;

  /// 标题字号 / 字重。
  static const double titleSize = 15;
  static const FontWeight titleWeight = FontWeight.w600;

  /// 副标题字号。
  static const double subtitleSize = 12;

  /// 行内边距（组内由玻璃卡片包裹，行本身不再留大边距）。
  static const EdgeInsets rowPadding =
      EdgeInsets.symmetric(horizontal: 16, vertical: 11);

  /// 文字列与右控件的间距。
  static const double trailingGap = 12;

  /// 副标题超过该字数即「文字墙」——收进行尾「ⓘ」（单行省略 +
  /// Tooltip 全文 / 点击展开全文）。
  static const int infoThreshold = 14;
}

/// 设置页统一行：图标 + 标题 + 副标题 + 右控件（四段式）。
///
/// ## 统一规格（A）
///
/// - 图标 [SettingsRowSpec.iconSize] 20px，图标槽定宽（标题对齐）
/// - 标题 15/w600 单行；副标题 12px 单行（行高统一，不再随文案高度跳动）
/// - 行内边距 / 段间距统一（[SettingsRowSpec]）
///
/// ## 减文字墙（B）
///
/// 长副标题收进行尾「ⓘ」：
/// - 副标题恒**单行省略**（不撑高行）；
/// - 行尾「ⓘ」用内置 [Tooltip] 承载全文（悬停/长按看全文）；
/// - 点击「ⓘ」**展开**全文（行内换行显示，再点收回）。
///
/// 全文始终作为 `Text` 数据存在于树上（展开只是改单/多行），
/// 测试 `find.text` 语义不变。
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    this.icon,
    this.iconColor,
    required this.title,
    this.subtitle,
    this.detail,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.contentPadding,
    this.dense = false,
  });

  /// 行图标（outlined 图标语言；无图标行不占槽位）。
  final IconData? icon;

  /// 图标着色（默认主题色）。
  final Color? iconColor;

  /// 标题（单行）。
  final String title;

  /// 副标题（单行省略；长文案自动收进「ⓘ」）。
  final String? subtitle;

  /// 长说明（可选）。有值时「ⓘ」tooltip/展开显示本字段；
  /// 为空时显示 [subtitle] 全文。
  final String? detail;

  /// 右控件（[GlassSwitch] / [GlassSelect] / [GlassSlider] / 箭头等）。
  final Widget? trailing;

  /// 整行点击（导航/弹层入口）；为空则行不可点。
  final VoidCallback? onTap;

  /// 置灰不可点。
  final bool enabled;

  /// 行内边距覆盖（子行缩进等场景）。
  final EdgeInsetsGeometry? contentPadding;

  /// 紧凑模式（弹层内的列表行）。
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final fullText = detail ?? subtitle;
    final showInfo = fullText != null &&
        (detail != null || fullText.length > SettingsRowSpec.infoThreshold);
    final body = Padding(
      padding: contentPadding ??
          (dense
              ? const EdgeInsets.symmetric(horizontal: 16, vertical: 7)
              : SettingsRowSpec.rowPadding),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (icon != null) ...[
            SizedBox(
              width: SettingsRowSpec.iconSlotWidth,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Icon(
                  icon,
                  size: SettingsRowSpec.iconSize,
                  color: iconColor ??
                      (enabled
                          ? accent.withValues(alpha: 0.85)
                          : HimiText.t24(context)),
                ),
              ),
            ),
            const SizedBox(width: SettingsRowSpec.iconGap),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: SettingsRowSpec.titleSize,
                    fontWeight: SettingsRowSpec.titleWeight,
                    height: 1.3,
                    color: enabled
                        ? HimiText.primary(context)
                        : HimiText.t38(context),
                  ),
                ),
                if (subtitle != null || showInfo) ...[
                  const SizedBox(height: 3),
                  _SettingsSubtitle(
                    subtitle: subtitle,
                    detail: detail,
                    showInfo: showInfo,
                    enabled: enabled,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: SettingsRowSpec.trailingGap),
            trailing!,
          ],
        ],
      ),
    );
    if (onTap == null) return body;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: enabled ? onTap : null,
        child: body,
      ),
    );
  }
}

/// [SettingsRow] 副标题行：单行省略 + 行尾「ⓘ」（tooltip / 点击展开）。
class _SettingsSubtitle extends StatefulWidget {
  const _SettingsSubtitle({
    required this.subtitle,
    required this.detail,
    required this.showInfo,
    required this.enabled,
  });

  final String? subtitle;
  final String? detail;
  final bool showInfo;
  final bool enabled;

  @override
  State<_SettingsSubtitle> createState() => _SettingsSubtitleState();
}

class _SettingsSubtitleState extends State<_SettingsSubtitle> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final text = widget.subtitle ?? widget.detail!;
    final extra = widget.detail;
    final infoText = extra ?? text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                text,
                maxLines: _expanded ? null : 1,
                overflow: _expanded ? null : TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: SettingsRowSpec.subtitleSize,
                  height: 1.4,
                  color: widget.enabled
                      ? HimiText.t62(context)
                      : HimiText.t24(context),
                ),
              ),
            ),
            if (widget.showInfo) ...[
              const SizedBox(width: 4),
              Tooltip(
                message: infoText,
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up_outlined
                          : Icons.info_outline,
                      size: 13,
                      color: HimiText.t38(context),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        // 展开态：detail 与副标题不同步才补一行全文。
        if (_expanded && extra != null && extra != text) ...[
          const SizedBox(height: 2),
          Text(
            extra,
            style: TextStyle(
              fontSize: SettingsRowSpec.subtitleSize,
              height: 1.5,
              color: HimiText.t54(context),
            ),
          ),
        ],
      ],
    );
  }
}

/// 设置项下拉选择（解码方式/音频后端/视频输出等共用）。
///
/// - 非 TV 模式：[GlassSelect] 玻璃胶囊（点击弹玻璃菜单）
/// - TV 模式：整行 [TvFocusable]（D-pad 聚焦 + OK 打开），选择层为
///   居中弹层 [showTvOptionDialog]（TV 方向键上下切换 + OK 选择）；
///   行尾同为 [GlassSelect] 胶囊（点击区足够，鼠标亦可直达弹层）。
Widget settingOptionTile({
  required BuildContext context,
  required bool tvMode,
  required String title,
  required String subtitle,
  required Map<String, String> labels,
  required String value,
  required ValueChanged<String> onSelected,
  IconData? icon,
  Color? iconColor,
  String? detail,
}) {
  final options = [
    for (final e in labels.entries)
      GlassSelectOption<String>(
        value: e.key,
        label: e.value,
        key: Key('settingOption_${e.key}'),
      ),
  ];
  void open() => showTvOptionDialog<String>(
        context: context,
        title: title,
        currentValue: value,
        onSelected: onSelected,
        options: [
          for (final e in labels.entries)
            TvOptionEntry(
              value: e.key,
              label: e.value,
              key: Key('settingOption_${e.key}'),
            ),
        ],
      );

  if (!tvMode) {
    return SettingsRow(
      icon: icon,
      iconColor: iconColor,
      title: title,
      subtitle: subtitle,
      detail: detail,
      trailing: GlassSelect<String>(
        title: title,
        value: value,
        options: options,
        onSelected: onSelected,
      ),
    );
  }
  return TvFocusable(
    scale: 1.0,
    onTap: open,
    child: ExcludeFocus(
      child: SettingsRow(
        icon: icon,
        iconColor: iconColor,
        title: title,
        subtitle: subtitle,
        detail: detail,
        onTap: open,
        trailing: GlassSelect<String>(
          title: title,
          value: value,
          options: options,
          tvMode: true,
          onSelected: onSelected,
        ),
      ),
    ),
  );
}

/// 设置项开关行（统一行规格 + [GlassSwitch]）。
///
/// 整行可点（切换，与原 `SwitchListTile` 行为一致）；TV 模式外包
/// [TvFocusable] 描边焦点（遥控 OK 切换）。
Widget settingsSwitchRow({
  Key? key,
  required bool tvMode,
  required String title,
  String? subtitle,
  String? detail,
  IconData? icon,
  Color? iconColor,
  required bool value,
  required ValueChanged<bool> onChanged,
  VoidCallback? onTap,
  bool enabled = true,
  EdgeInsetsGeometry? contentPadding,
}) {
  void toggle() {
    if (enabled) onChanged(!value);
  }

  final handle = onTap ?? toggle;
  return settingsTvWrapRow(
    tvMode: tvMode,
    onTap: handle,
    child: SettingsRow(
      key: key,
      icon: icon,
      iconColor: iconColor,
      title: title,
      subtitle: subtitle,
      detail: detail,
      contentPadding: contentPadding,
      // 非 TV：整行 InkWell 可点（原 SwitchListTile 语义）。
      onTap: handle,
      trailing: GlassSwitch(
        value: value,
        onChanged: enabled ? onChanged : null,
      ),
    ),
  );
}

/// 设置项导航行（进子页/弹层入口；行尾箭头或自定义 [trailing]）。
Widget settingsNavRow({
  Key? key,
  required BuildContext context,
  required bool tvMode,
  required String title,
  String? subtitle,
  String? detail,
  IconData? icon,
  Color? iconColor,
  required VoidCallback onTap,
  Widget? trailing,
  bool enabled = true,
  FocusNode? focusNode,
  bool autofocus = false,
}) {
  return settingsTvWrapRow(
    tvMode: tvMode,
    onTap: onTap,
    focusNode: focusNode,
    autofocus: autofocus,
    child: SettingsRow(
      key: key,
      icon: icon,
      iconColor: iconColor,
      title: title,
      subtitle: subtitle,
      detail: detail,
      onTap: onTap,
      enabled: enabled,
      trailing: trailing ??
          Icon(
            Icons.chevron_right,
            size: 18,
            color: enabled ? HimiText.t54(context) : HimiText.t24(context),
          ),
    ),
  );
}

/// 设置项滑杆行（缓冲/缓存等）。
///
/// - 统一行规格：[SettingsRow]（图标 + 标题 + 副标题 + 滑杆/随动值）
/// - 滑杆为 [GlassSlider]（主题色轨道 + 随动值显示）；
/// - TV 模式下整行可聚焦，左右键按 [step] 调值、上下键放行给焦点遍历；
///   非 TV 模式保持普通滑杆触摸拖动。
Widget settingsTvSliderRow({
  required BuildContext context,
  required bool tvMode,
  required String title,
  required String subtitle,
  required String sliderKey,
  required double value,
  required double min,
  required double max,
  required int? divisions,
  required String label,
  required double step,
  required ValueChanged<double> onChanged,
  IconData? icon,
  Color? iconColor,
  String? detail,
}) {
  final tile = SettingsRow(
    icon: icon,
    iconColor: iconColor,
    title: title,
    subtitle: subtitle,
    detail: detail,
    trailing: SizedBox(
      width: 208,
      child: GlassSlider(
        key: ValueKey(sliderKey),
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        // 值显示随动：行尾常驻当前值（拖动/遥控调值即刷新）。
        valueText: label,
        onChanged: onChanged,
      ),
    ),
  );
  if (!tvMode) return tile;
  return TvFocusable(
    scale: 1.0,
    onTap: () {},
    onKeyEvent: (node, event) {
      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      final key = event.logicalKey;
      if (key != LogicalKeyboardKey.arrowLeft &&
          key != LogicalKeyboardKey.arrowRight) {
        return KeyEventResult.ignored;
      }
      final delta = key == LogicalKeyboardKey.arrowLeft ? -step : step;
      final next = (value + delta).clamp(min, max).toDouble();
      if (next != value) onChanged(next);
      return KeyEventResult.handled;
    },
    child: ExcludeFocus(child: tile),
  );
}

/// TV 模式把裸 Material 行统一为 TvFocusable 描边焦点。
Widget settingsTvWrapRow({
  required bool tvMode,
  required VoidCallback onTap,
  required Widget child,
  double scale = 1.0,
  bool autofocus = false,
  FocusNode? focusNode,
}) {
  if (!tvMode) return child;
  return TvFocusable(
    onTap: onTap,
    scale: scale,
    autofocus: autofocus,
    focusNode: focusNode,
    child: ExcludeFocus(child: child),
  );
}

/// 分类子页脚手架：与设置主页同款玻璃风格（透明 AppBar + 玻璃背板 + 列表）。
class SettingsSubPage extends StatelessWidget {
  const SettingsSubPage({
    super.key,
    required this.title,
    required this.children,
    required this.pageKey,
  });

  final String title;
  final List<Widget> children;
  final Key pageKey;

  @override
  Widget build(BuildContext context) {
    return SettingsPageBackground(
      child: Scaffold(
        key: pageKey,
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: Text(title),
          backgroundColor: Colors.transparent,
          elevation: 0,
          flexibleSpace: const GlassBackdrop(),
          leading: const TvBackButton(),
        ),
        body: ScrollGlassScope(
          // 697：设置子页整页都是玻璃卡片，滚动时降级收益最明显。
          child: ListView(
            key: const ValueKey('settingsSubPageList'),
            padding: EdgeInsets.only(
              top: GlassConfig.topInsetOf(context),
              bottom: GlassConfig.bottomReserveOf(context),
            ),
            children: children,
          ),
        ),
      ),
    );
  }
}

/// 690：设置**分组玻璃卡片**——一组设置项包在一张玻璃卡片里。
///
/// ## 为什么需要
///
/// 旧实现是「`ListTile` + `Divider`」平铺长列表（外观页 669 行、缓存页
/// 546 行），整页零玻璃、滚动到底很长、找不到「我在哪一组」。
///
/// 现在按语义切成 3~5 组，每组一张玻璃卡片：
/// - 组标题：图标 + 12px 大写字母间距，半透明白（微层次）
/// - 卡片：`GlassContainer` 圆角 16
/// - 组内行之间：极淡细线（比 `Divider` 淡）
/// - 组间间距 22（呼吸感）
///
/// ## TV 焦点
///
/// 组标题 [ExcludeFocus]（不可聚焦），卡片本体也不聚焦——只有组内的行
/// 参与焦点遍历。[FocusTraversalGroup] 保证上下键在组内移动、到边界时
/// 跳到相邻组。
class SettingsGroupCard extends StatelessWidget {
  const SettingsGroupCard({
    super.key,
    this.icon,
    this.title,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
  });

  /// 组标题图标（与标题同排；无图标语言的老调用点可不传）。
  final IconData? icon;

  /// 组标题（为空则不显示）。
  final String? title;

  /// 组内行（`SettingsRow` / 自定义行）。
  final List<Widget> children;

  /// 组标题的左右内边距。
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      // D：组间呼吸间距（20 → 22），配合标题微层次让「组」更清晰。
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            ExcludeFocus(
              child: Padding(
                padding: padding.copyWith(bottom: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(
                        icon,
                        size: 14,
                        color: HimiText.t54(context),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      title!,
                      style: TextStyle(
                        fontSize: 12,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w700,
                        // 微层次：标题比正文副色亮一档（t62 → t75）。
                        color: HimiText.t75(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          FocusTraversalGroup(
            child: GlassContainer(
              borderRadius: BorderRadius.circular(16),
              showShadow: false,
              padding: const EdgeInsets.symmetric(vertical: 2),
              // 697：设置子页长列表内的玻璃卡片——滚动中降级为纯色。
              degradeWhileScrolling: true,
              // 690：`ListTile` 的墨水效果画在最近的 `Material` 祖先上，
              // 而 `GlassContainer` 用 `DecoratedBox` 提供背景——不套一层
              // 透明 `Material` 时 Flutter 会断言「墨水效果不可见」。
              child: Material(
                color: Colors.transparent,
                child: Column(
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    children[i],
                    // 组内细线（最后一项之后不加）
                    if (i < children.length - 1)
                      const Padding(
                        padding: EdgeInsets.only(left: 16, right: 16),
                        child: Divider(
                          height: 1,
                          thickness: 0.5,
                          color: Color(0x0FFFFFFF),
                        ),
                      ),
                  ],
                ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 690：设置主页的**分类卡片**（玻璃 + 图标 + 标题 + 副标题）。
///
/// 用于「外观 / 播放器 / 通用 / 数据 / 实验性 / 关于」六个入口。
class SettingsCategoryCard extends StatelessWidget {
  const SettingsCategoryCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.tvMode,
    this.preview,
    this.autofocus = false,
    this.focusNode,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool tvMode;

  /// E：当前值预览（主题色小色块 / 默认引擎名 / 缓存上限等）。
  /// 取不到值的分类传 null（不显示该项）。
  final Widget? preview;

  /// 690：TV 模式下是否自动落焦（首张卡片用）。
  final bool autofocus;

  /// 697：焦点节点（TV 下由调用方持有，用于从子页返回后恢复焦点）。
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final card = GlassContainer(
      borderRadius: BorderRadius.circular(18),
      showShadow: false,
      padding: const EdgeInsets.all(16),
      // 697：设置主页网格内的玻璃卡片——滚动中降级为纯色。
      degradeWhileScrolling: true,
      child: Row(
        children: [
          // 图标：圆形主色渐变底（与侧边栏品牌区同款语言）
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  accent.withValues(alpha: 0.35),
                  accent.withValues(alpha: 0.12),
                ],
              ),
              border: Border.all(
                color: accent.withValues(alpha: 0.40),
                width: 1,
              ),
            ),
            child: Icon(icon, size: 18, color: HimiText.primary(context)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: HimiText.primary(context),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: HimiText.t62(context)),
                ),
                if (preview != null) ...[
                  const SizedBox(height: 7),
                  preview!,
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right, size: 18, color: HimiText.t38(context)),
        ],
      ),
    );

    // TV：整卡可聚焦（焦点环 + 轻微放大）；非 TV：按压缩放反馈。
    if (tvMode) {
      return TvFocusable(
        onTap: onTap,
        scale: 1.03,
        autofocus: autofocus,
        focusNode: focusNode,
        child: card,
      );
    }
    return PressableScale(onTap: onTap, child: card);
  }
}
