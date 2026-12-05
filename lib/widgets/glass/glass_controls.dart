/// 设置页控件三件套：玻璃下拉 [GlassSelect] / 玻璃开关 [GlassSwitch] /
/// 玻璃滑杆 [GlassSlider]。
///
/// ## 为什么需要
///
/// 设置页原先直接用 `DropdownButton`（Material 默认灰、与玻璃风格打架）、
/// `Switch` / `Slider`（默认轨道灰、宽度与行规格不齐）。本文件把三个控件
/// 统一成液态玻璃语言：
///
/// | 控件 | 视觉 | 交互 |
/// |---|---|---|
/// | [GlassSelect] | 玻璃胶囊（当前值 + 下拉箭头） | 点击弹玻璃菜单（TV 走居中弹层，D-pad 可选） |
/// | [GlassSwitch] | 圆润拨钮，开态主题色轨道 | 内部仍是语义 `Switch`（无障碍 / 焦点零退化） |
/// | [GlassSlider] | 主题色轨道 + 白色圆钮 + 随动值显示 | 内部仍是语义 `Slider`（TV ←→ 调值不变） |
///
/// 三个控件内部都保留 Flutter **语义控件本体**（`Switch` / `Slider` /
/// `Semantics`），因此遥控器焦点遍历、读屏、`find.byType(Switch)` 类
/// 测试定位全部不退化。
///
/// 颜色全部取 [GlassConfig] token 与主题 `colorScheme.primary`，
/// 不硬编码刺眼白色。
library;

import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/tv/tv_option_dialog.dart';

// ═══════════════════════════════════════════════════════════════
// GlassSelect
// ═══════════════════════════════════════════════════════════════

/// 下拉选项（[GlassSelect] 用）。
class GlassSelectOption<T> {
  const GlassSelectOption({
    required this.value,
    required this.label,
    this.key,
  });

  /// 选项值（回传给 [GlassSelect.onSelected]）。
  final T value;

  /// 展示文案。
  final String label;

  /// 选项行定位键（弹层/菜单里使用；TV 弹层透传给 `TvOptionEntry.key`）。
  final Key? key;
}

/// 玻璃胶囊下拉选择器——替代设置页所有 `DropdownButton`。
///
/// - 非 TV：点击弹**玻璃底部菜单**（圆角深色玻璃 + 勾选态）。
/// - TV：点击弹**居中弹层** [showTvOptionDialog]（D-pad 上下切换 + OK 选择），
///   与设置行整行聚焦的遥控路径同款弹层、同一套选项键。
///
/// 点击区为整个胶囊（≥ 32dp 高），并带 `Semantics(button: true)`，
/// 保证触屏 / 鼠标 / 遥控 / 读屏全部可达。
class GlassSelect<T> extends StatelessWidget {
  const GlassSelect({
    super.key,
    required this.value,
    required this.options,
    required this.onSelected,
    this.title,
    this.tvMode = false,
    this.enabled = true,
    this.maxLabelWidth = 148,
  });

  /// 当前值（必须在 [options] 里；找不到时降级显示 `$value`）。
  final T value;

  /// 全部选项。
  final List<GlassSelectOption<T>> options;

  /// 选中回调。
  final ValueChanged<T> onSelected;

  /// 弹层标题（TV 居中弹层 / 底部菜单共用）。
  final String? title;

  /// TV 模式：弹层走 D-pad 可选的 [showTvOptionDialog]。
  final bool tvMode;

  /// 置灰（不可点，胶囊降为弱色）。
  final bool enabled;

  /// 当前值文案最大宽度（超长省略，防撑破行宽）。
  final double maxLabelWidth;

  String get _label {
    for (final option in options) {
      if (option.value == value) return option.label;
    }
    return '$value';
  }

  void _open(BuildContext context) {
    if (!enabled) return;
    if (tvMode) {
      showTvOptionDialog<T>(
        context: context,
        title: title ?? '请选择',
        currentValue: value,
        onSelected: onSelected,
        options: [
          for (final option in options)
            TvOptionEntry(
              value: option.value,
              label: option.label,
              key: option.key,
            ),
        ],
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _GlassSelectSheet<T>(
        title: title,
        value: value,
        options: options,
        onSelected: (next) {
          Navigator.of(sheetContext).pop();
          onSelected(next);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final selected = enabled;
    return Semantics(
      button: true,
      enabled: enabled,
      label: title == null ? _label : '$title：$_label',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: enabled ? () => _open(context) : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              // 玻璃胶囊：淡着色 + 高光描边（取 GlassConfig token）。
              color: enabled
                  ? GlassConfig.panelTint
                  : Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: enabled
                    ? GlassConfig.rimColor
                    : Colors.white.withValues(alpha: 0.12),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    _label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.2,
                      fontWeight: FontWeight.w500,
                      color: selected
                          ? HimiText.primary(context)
                          : HimiText.t38(context),
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.expand_more,
                  size: 16,
                  color: enabled
                      ? accent.withValues(alpha: 0.9)
                      : HimiText.t24(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [GlassSelect] 非 TV 的玻璃底部菜单。
class _GlassSelectSheet<T> extends StatelessWidget {
  const _GlassSelectSheet({
    required this.value,
    required this.options,
    required this.onSelected,
    this.title,
  });

  final T value;
  final List<GlassSelectOption<T>> options;
  final ValueChanged<T> onSelected;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Container(
      decoration: BoxDecoration(
        // 弹层深色玻璃（与全局 bottomSheetTheme 同族）。
        color: GlassConfig.popupTint,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: GlassConfig.playerPanelRim),
      ),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          if (title != null) ...[
            const SizedBox(height: 12),
            Text(
              title!,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: HimiText.t75(context),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final option in options)
                    Semantics(
                      button: true,
                      selected: option.value == value,
                      child: InkWell(
                        key: option.key,
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => onSelected(option.value),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 11),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  option.label,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: option.value == value
                                        ? accent
                                        : HimiText.primary(context),
                                    fontWeight: option.value == value
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (option.value == value)
                                Icon(Icons.check, size: 18, color: accent),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// GlassSwitch
// ═══════════════════════════════════════════════════════════════

/// 液态玻璃开关——替换设置页所有 `Switch`。
///
/// 视觉：圆润拨钮（纯白 + 轻描边）、开态主题色半透明轨道、0.5dp
/// 高光轨道描边；关闭玻璃/禁用态自动弱化。
///
/// 实现是 `SwitchTheme` + 语义 [Switch]：**语义控件本体保留**，
/// 无障碍（`toggled`）、焦点遍历、TV 遥控 OK 切换、
/// `find.byType(Switch)` 测试定位全部与原生一致。
class GlassSwitch extends StatelessWidget {
  const GlassSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  /// 当前开关状态。
  final bool value;

  /// 切换回调；传 null 为置灰不可点（依赖未满足等场景）。
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Theme(
      data: Theme.of(context).copyWith(
        switchTheme: SwitchThemeData(
          // 拨钮：圆润纯白（禁用时弱化为半透明白）。
          thumbColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? Colors.white.withValues(alpha: 0.38)
                : Colors.white,
          ),
          // 轨道：开 = 主题色 55%（玻璃着色感），关 = 白 12%。
          trackColor: WidgetStateProperty.resolveWith(
            (states) {
              if (states.contains(WidgetState.disabled)) {
                return Colors.white.withValues(alpha: 0.08);
              }
              return states.contains(WidgetState.selected)
                  ? accent.withValues(alpha: 0.55)
                  : Colors.white.withValues(alpha: 0.12);
            },
          ),
          // 轨道描边：关态高光定界，开态融入主题色。
          trackOutlineColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? Colors.transparent
                : Colors.white.withValues(alpha: 0.24),
          ),
          trackOutlineWidth: const WidgetStatePropertyAll<double?>(0.5),
        ),
      ),
      child: Switch(
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// GlassSlider
// ═══════════════════════════════════════════════════════════════

/// 液态玻璃滑杆——替换设置页所有 `Slider`。
///
/// 视觉：主题色已滑轨道 + 白 24% 未滑轨道、纯白圆钮、拖动时主题色
/// 值气泡**随动**显示（[Slider] `label`）；可选 [valueText] 在轨道右侧
/// 常驻显示当前值（随值刷新）。
///
/// 实现是 `SliderTheme` + 语义 [Slider]：**语义控件本体保留**，
/// TV 遥控 ←→ 调值、上下键放行、`find.byType(Slider)` 测试定位不变。
class GlassSlider extends StatelessWidget {
  const GlassSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.label,
    this.valueText,
    this.valueTextStyle,
    this.valueWidth = 52,
  });

  /// 当前值。
  final double value;

  /// 拖动回调；传 null 为置灰不可拖。
  final ValueChanged<double>? onChanged;

  /// 值域下限。
  final double min;

  /// 值域上限。
  final double max;

  /// 离散档位（null = 连续）。
  final int? divisions;

  /// 拖动时随动值气泡文案（如 `500 MB`）。
  final String? label;

  /// 轨道右侧常驻值显示（如 `自动` / `8`）；null = 不显示。
  final String? valueText;

  /// [valueText] 文案样式（默认 12px 次级灰）。
  final TextStyle? valueTextStyle;

  /// [valueText] 占位宽度（防拖动时行宽跳动）。
  final double valueWidth;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 3,
        activeTrackColor: accent,
        inactiveTrackColor: Colors.white.withValues(alpha: 0.24),
        thumbColor: Colors.white,
        overlayColor: accent.withValues(alpha: 0.18),
        valueIndicatorColor: accent,
        valueIndicatorTextStyle: const TextStyle(
          fontSize: 12,
          color: Colors.white,
        ),
        showValueIndicator: label == null
            ? ShowValueIndicator.never
            // 「拖动时随动」：离散档/连续滑杆各自对应的拖动显示模式。
            : (divisions == null
                ? ShowValueIndicator.onlyForContinuous
                : ShowValueIndicator.onlyForDiscrete),
      ),
      child: Slider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        label: label,
        onChanged: onChanged,
      ),
    );
    if (valueText == null) return slider;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Expanded(child: slider),
        const SizedBox(width: 6),
        SizedBox(
          width: valueWidth,
          child: Text(
            valueText!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: valueTextStyle ??
                TextStyle(fontSize: 12, color: HimiText.secondary(context)),
          ),
        ),
      ],
    );
  }
}
