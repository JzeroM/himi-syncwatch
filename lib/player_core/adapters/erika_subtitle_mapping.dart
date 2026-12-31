/// Erika 字幕属性映射（引擎无关属性键 → Erika 待应用值，纯函数可单测）。
///
/// player_screen 对非 MPV 引擎统一写这套键（见 `PlayerScreen.subtitleStyleWrites`
/// 与 `_applySubtitleStyle` / `_onSubtitleDelayChanged`）：
/// - `subtitle.scale`（`sub-scale` 兼容别名）→ `ErikaPlayer.setSubtitleScale`
/// - `subtitle.margin.y`（px）→ `ErikaPlayer.setSubtitleStyle(marginVertical:)`
///   （0.4.0 起同时 `setSubtitleLayout(ErikaSubtitleLayout.output)`，见下）
/// - `subtitle.delay`（秒，浮点，与 MDK 同键同单位）→ `ErikaPlayer.setSubtitleDelay`
///
/// 766：Erika 0.3.9 起 `setSubtitleDelay` 为引擎级延迟（±10min，内嵌/外挂/位图
/// 同效），HIMI 弃用「重写字幕文件」慢路径（见 player_screen
/// `_subtitleDelayViaFileRewrite`）。
library;

import 'package:erika_flutter/erika_flutter.dart'
    show ErikaSubtitleLayout;

/// 一次属性写入解析出的待应用值（多字段可并存，未涉及的为 null）。
class ErikaSubtitlePatch {
  const ErikaSubtitlePatch({this.scale, this.marginY, this.delayMs});

  /// 字幕缩放倍率（`setSubtitleScale`）。
  final double? scale;

  /// 底部边距 px（`setSubtitleStyle(marginVertical:)`）。
  final int? marginY;

  /// 字幕延迟毫秒（`setSubtitleDelay`；正 = 晚显示，与面板语义一致）。
  final int? delayMs;

  @override
  bool operator ==(Object other) =>
      other is ErikaSubtitlePatch &&
      other.scale == scale &&
      other.marginY == marginY &&
      other.delayMs == delayMs;

  @override
  int get hashCode => Object.hash(scale, marginY, delayMs);

  @override
  String toString() =>
      'ErikaSubtitlePatch(scale: $scale, marginY: $marginY, delayMs: $delayMs)';
}

/// 解析 player_screen 写入的字幕属性键；未识别或非法值返回 null（丢弃）。
///
/// 延迟键的值是**秒**（浮点字符串，`toStringAsFixed(3)`），与 MDK 的
/// `subtitle.delay` 同键同单位，此处转毫秒交给 `setSubtitleDelay`。
ErikaSubtitlePatch? erikaSubtitlePatchFor(String key, String value) {
  switch (key) {
    case 'subtitle.scale':
    case 'sub-scale':
      final v = double.tryParse(value);
      if (v == null || !v.isFinite) return null;
      return ErikaSubtitlePatch(scale: v);
    case 'subtitle.margin.y':
      final v = int.tryParse(value);
      if (v == null) return null;
      return ErikaSubtitlePatch(marginY: v);
    case 'subtitle.delay':
      final v = double.tryParse(value);
      if (v == null || !v.isFinite) return null;
      return ErikaSubtitlePatch(delayMs: (v * 1000).round());
  }
  return null;
}


/// 837：Erika 0.4.0 字幕画布布局——`output` = 相对**完整输出区域**（含上下
/// 黑边）定位，与 MPV `subtitle.margin.y` 语义一致；0.3.9 及更早无此 API，
/// 调用方拿 false 静默降级为「画面内」定位（历史行为）。
///
/// 为什么统一用 output：2.39:1 宽银幕/竖屏/iPad 上，「画面内」定位会把
/// 字幕顶到黑边上缘，与其它引擎（MPV/MDK 均按输出区域算）观感不一致。
const ErikaSubtitleLayout kErikaSubtitleLayoutForMargin =
    ErikaSubtitleLayout.output;
