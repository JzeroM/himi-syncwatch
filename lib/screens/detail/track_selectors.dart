import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/track_provider.dart';
import 'package:himi_syncwatch/utils/motion.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/widgets/tv/tv_option_dialog.dart';

/// 详情页操作图标行：字幕 / 音轨选择器入口（电影与剧集页共用）。
///
/// - 字幕图标：`subtitleStreams` 非空时显示
/// - 音轨图标：音轨多于一条时显示
/// - 点击弹出选择器 bottom sheet。电影模式不传 [selection]/
///   [onSelectionChanged]，读写全局 [pendingTrackSelectionProvider]；
///   剧集模式传入 per-episode 的选择与回调（避免多集互相覆盖）
/// - TV 模式用 [TvFocusable] 包裹（焦点环 + Enter 走 onTap），触摸走内层按钮
///
/// 版本选择入口已移除（v1.1.232）：多版本由「开始播放」两步流程选择，
/// 「可用版本」列表可点选切换。
class TrackActionRow extends ConsumerWidget {
  final MediaItem item;

  /// 当前版本的字幕/音轨流（由详情页按选中版本计算后传入）。
  final List<MediaStream> subtitleStreams;
  final List<MediaStream> audioStreams;

  /// 当前预选（剧集模式传入 per-episode 值；null = 读全局 provider）。
  final TrackSelection? selection;

  /// 选择变化回调（剧集模式传入；null = 写全局 provider）。
  final ValueChanged<TrackSelection>? onSelectionChanged;

  /// 收藏态（null/未提供 = 不显示收藏入口）。
  final bool? isFavorite;

  /// 点击收藏/取消收藏（非空即显示爱心控件）。
  final VoidCallback? onToggleFavorite;

  /// 已观看态（配合 [onToggleWatched] 显示对勾控件）。
  final bool? isWatched;

  /// 点击标记/取消已观看（非空即显示对勾控件）。
  final VoidCallback? onToggleWatched;

  /// 从头播放（非空即显示，渲染在版本控件之前）。
  final VoidCallback? onPlayFromBeginning;

  const TrackActionRow({
    super.key,
    required this.item,
    this.subtitleStreams = const [],
    this.audioStreams = const [],
    this.selection,
    this.onSelectionChanged,
    this.isFavorite,
    this.onToggleFavorite,
    this.isWatched,
    this.onToggleWatched,
    this.onPlayFromBeginning,
    this.hideTrackSelectors = false,
  });

  /// 708 桌面：隐藏字幕/音轨图标钮（职责交给右侧下拉框）；
  /// 从头播放/收藏/已观看仍在本行。
  final bool hideTrackSelectors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showSubtitle = subtitleStreams.isNotEmpty && !hideTrackSelectors;
    final showAudio = audioStreams.length > 1 && !hideTrackSelectors;
    final showFavorite = onToggleFavorite != null;
    final showWatched = onToggleWatched != null;
    final showFromBeginning = onPlayFromBeginning != null;
    if (!showSubtitle &&
        !showAudio &&
        !showFavorite &&
        !showWatched &&
        !showFromBeginning) {
      return const SizedBox.shrink();
    }

    // watch 无条件调用（Riverpod 约束）；剧集模式用显式 selection 覆盖
    final providerSelection = ref.watch(pendingTrackSelectionProvider);
    final current = selection ?? providerSelection;
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));

    Widget button({
      required Key key,
      required IconData icon,
      required bool active,
      required VoidCallback onTap,
    }) {
      final iconWidget = IconButton(
        key: key,
        icon: Icon(icon),
        color: active
            ? Theme.of(context).colorScheme.primary
            : HimiText.primary(context),
        tooltip: null,
        onPressed: onTap,
      );
      if (!tvMode) return iconWidget;
      return TvFocusable(
        radius: 12,
        onTap: onTap,
        child: ExcludeFocus(child: iconWidget),
      );
    }

    final children = <Widget>[
      if (showFromBeginning)
        button(
          key: const Key('playFromBeginningButton'),
          icon: Icons.replay,
          active: false,
          onTap: onPlayFromBeginning!,
        ),
      if (showSubtitle)
        button(
          key: const Key('subtitleSelectorButton'),
          icon: Icons.subtitles_outlined,
          active: current?.subtitleIndex != null,
          onTap: () => showSubtitleSelector(
            context,
            ref,
            subtitleStreams,
            current: selection,
            onChanged: onSelectionChanged,
          ),
        ),
      if (showAudio)
        button(
          key: const Key('audioSelectorButton'),
          icon: Icons.audiotrack,
          active: current?.audioIndex != null,
          onTap: () => showAudioSelector(
            context,
            ref,
            audioStreams,
            current: selection,
            onChanged: onSelectionChanged,
          ),
        ),
      if (showFavorite)
        _FavoritePop(
          active: isFavorite ?? false,
          child: button(
            key: const Key('favoriteButton'),
            icon: (isFavorite ?? false) ? Icons.favorite : Icons.favorite_border,
            active: isFavorite ?? false,
            onTap: () {
              // 703e M4：收藏切换轻触感（「减少动画」静音）。
              if (!Motion.reduced(context)) {
                HapticFeedback.lightImpact().ignore();
              }
              onToggleFavorite!();
            },
          ),
        ),
      if (showWatched)
        button(
          key: const Key('watchedButton'),
          icon: (isWatched ?? false)
              ? Icons.check_circle
              : Icons.check_circle_outline,
          active: isWatched ?? false,
          onTap: onToggleWatched!,
        ),
    ];

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          children[i],
        ],
      ],
    );
  }
}

/// 选择器的一行选项：`value` 为 null=跟随默认、-1=关闭字幕、其余为
/// `MediaStream.index`。
class TrackOption {
  final String label;
  final int? value;

  const TrackOption(this.label, this.value);
}

/// 字幕选择器：「跟随默认」+「关闭字幕」+ 当前版本各字幕轨。
///
/// [current]/[onChanged] 为剧集模式的 per-episode 读写源；
/// 不传时读写全局 [pendingTrackSelectionProvider]（电影模式现行为）。
Future<void> showSubtitleSelector(
  BuildContext context,
  WidgetRef ref,
  List<MediaStream> streams, {
  TrackSelection? current,
  ValueChanged<TrackSelection>? onChanged,
}) {
  final audioIndex = current != null
      ? current.audioIndex
      : ref.read(pendingTrackSelectionProvider)?.audioIndex;
  final options = <TrackOption>[
    const TrackOption('跟随默认', null),
    const TrackOption('关闭字幕', -1),
    ...streams
        .where((s) => s.type == 'Subtitle')
        .map((s) => TrackOption(s.displayInfo, s.index)),
  ];
  return showTrackSelector(
    context,
    ref,
    title: '字幕',
    options: options,
    currentValue: current != null
        ? current.subtitleIndex
        : ref.read(pendingTrackSelectionProvider)?.subtitleIndex,
    onSelected: (value) {
      final next = TrackSelection(
        audioIndex: audioIndex,
        subtitleIndex: value,
      );
      if (onChanged != null) {
        onChanged(next);
      } else {
        ref.read(pendingTrackSelectionProvider.notifier).state = next;
      }
    },
  );
}

/// 音轨选择器：「跟随默认」+ 当前版本各音轨。
///
/// [current]/[onChanged] 语义同 [showSubtitleSelector]。
Future<void> showAudioSelector(
  BuildContext context,
  WidgetRef ref,
  List<MediaStream> streams, {
  TrackSelection? current,
  ValueChanged<TrackSelection>? onChanged,
}) {
  final subtitleIndex = current != null
      ? current.subtitleIndex
      : ref.read(pendingTrackSelectionProvider)?.subtitleIndex;
  final options = <TrackOption>[
    const TrackOption('跟随默认', null),
    ...streams
        .where((s) => s.type == 'Audio')
        .map((s) => TrackOption(s.displayInfo, s.index)),
  ];
  return showTrackSelector(
    context,
    ref,
    title: '音轨',
    options: options,
    currentValue: current != null
        ? current.audioIndex
        : ref.read(pendingTrackSelectionProvider)?.audioIndex,
    onSelected: (value) {
      final next = TrackSelection(
        audioIndex: value,
        subtitleIndex: subtitleIndex,
      );
      if (onChanged != null) {
        onChanged(next);
      } else {
        ref.read(pendingTrackSelectionProvider.notifier).state = next;
      }
    },
  );
}

/// 轨道选择弹层（字幕/音轨共用）：居中弹层 [showTvOptionDialog]，TV 遥控
/// D-pad 上下切换 + OK 选择（不用 RadioGroup——其内层方向键 Shortcut 会
/// 劫持 TV 导航导致弹层首次方向键即关闭跳选）。
Future<void> showTrackSelector(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required List<TrackOption> options,
  required int? currentValue,
  required void Function(int? value) onSelected,
}) {
  return showTvOptionDialog<int?>(
    context: context,
    title: title,
    currentValue: currentValue,
    onSelected: onSelected,
    options: [
      for (final option in options)
        TvOptionEntry(
          value: option.value,
          label: option.label,
          key: Key('trackOption_${option.value ?? 'auto'}'),
        ),
    ],
  );
}

/// 版本选择弹层（电影主条目与每集共用，居中弹层；当前版本对勾高亮）。
Future<void> showVersionSelector(
  BuildContext context, {
  required List<MediaSource> sources,
  required String? currentId,
  required ValueChanged<MediaSource> onSelected,
  String title = '选择版本',
}) {
  return showTvOptionDialog<String>(
    context: context,
    title: title,
    currentValue: currentId ?? '',
    onSelected: (id) {
      for (final source in sources) {
        if (source.id == id) {
          onSelected(source);
          return;
        }
      }
    },
    options: [
      for (final source in sources)
        TvOptionEntry(
          value: source.id,
          label: source.name,
          subtitle: source.displayLabel,
          key: Key('versionOption_${source.id}'),
        ),
    ],
  );
}


/// 703e M4：收藏微动效——切换时心形 pop 弹跳（key 随状态翻转重播动画）；
/// 系统「减少动画」时直出。
class _FavoritePop extends StatelessWidget {
  const _FavoritePop({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey(active),
      tween: Tween<double>(begin: 0.75, end: 1.0),
      duration: UiMotion.quick,
      curve: UiMotion.springy,
      builder: (context, t, c) => Transform.scale(scale: t, child: c),
      child: child,
    );
  }
}
