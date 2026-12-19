import 'package:flutter/material.dart';

import 'package:himi_syncwatch/models/episode_info.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import '../../../core/ui_tokens.dart';

/// 选集面板（放进 [SelectorSidePanel] 右侧浮层，滚动由本组件提供）。
///
/// 竖排剧集卡片：16:9 缩略图在上、标题在下（`1.集名` 样式），当前集
/// 主色描边 + 对勾高亮。TV 每卡可聚焦（D-pad 上下移动，OK 切集）。
class EpisodeSelectPanel extends StatefulWidget {
  const EpisodeSelectPanel({
    super.key,
    required this.episodes,
    required this.currentIndex,
    required this.onEpisodeSelected,
    this.focusNode,
  });

  /// 完整剧集列表（与播放器 `_episodes` 对齐）。
  final List<EpisodeInfo> episodes;

  /// 当前播放集下标；-1 = 未选定（不高亮）。
  final int currentIndex;

  /// 点击卡片回调（父层负责切集并关闭面板）。
  final ValueChanged<int> onEpisodeSelected;

  /// TV 打开面板后精确落焦的卡：当前集，未选定回退第一集。
  final FocusNode? focusNode;

  /// 卡片标题：剧集 `number.name`（截图样式 `1.沈家灭门，嘉兰入林府`），
  /// number 缺失（0）直接用名字；电影用名字。
  @visibleForTesting
  static String cardTitle(EpisodeInfo ep) {
    if (ep.isMovie || ep.number <= 0) return ep.name;
    return '${ep.number}.${ep.name}';
  }

  @override
  State<EpisodeSelectPanel> createState() => _EpisodeSelectPanelState();
}

class _EpisodeSelectPanelState extends State<EpisodeSelectPanel> {
  /// 卡片行高**兜底估算**（仅在首帧一屏内一集都没布局出来时使用）。
  ///
  /// 816：旧实现把它当唯一定位依据（`currentIndex * 196`），而真实行高
  /// 随面板宽度变化（缩略图 `AspectRatio(16/9)` 自适应宽）：
  ///
  /// | 面板宽 | 实际步进 | 第 26 集偏差 |
  /// |---|---|---|
  /// | 260 | ≈173px | -581px（卡被推到视口上方外）|
  /// | 280 | ≈184px | -300px |
  /// | 300 | ≈195px | ≈0（碰巧准）|
  /// | 320 | ≈206px | +262px（卡被推到视口下方外）|
  ///
  /// iPhone 横屏屏宽 667–844 → 面板 280–320 → 偏差最大，表现为「打开
  /// 选集面板看不到当前集」。现改为**实测首卡行高** + `ensureVisible`
  /// 兜底，任意宽度/字体缩放下都准。
  static const double _fallbackCardStride = 196;

  /// 目标卡对齐视口顶部的内边距补偿（`ensureVisible alignment`）。
  static const double _viewportPadding = 8;

  /// 目标集对齐视口顶部时的留白比例（0 = 贴顶，1 = 贴底）。
  static const double _targetAlignment = 0.12;

  final ScrollController _scrollController = ScrollController();

  /// 当前集卡片 key（已构建时用于 `ensureVisible` 精确校正）。
  final GlobalKey _targetCardKey = GlobalKey();

  /// 首集卡片 key（实测行高：`首卡高 + 卡间距`）。
  final GlobalKey _firstCardKey = GlobalKey();

  /// 待执行的定位：一帧后（列表已布局）再定位。
  bool _locateScheduled = false;

  @override
  void initState() {
    super.initState();
    _scheduleLocate();
  }

  @override
  void didUpdateWidget(covariant EpisodeSelectPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 816：面板复用（父层不重建子树）时切集也要跟随重新居中——
    // 旧实现只在 initState 定位一次，切集后停在旧位置。
    if (oldWidget.currentIndex != widget.currentIndex) {
      _scheduleLocate();
    }
  }

  /// 延迟到「下一帧」定位。
  ///
  /// 打开面板时外层 `PlayerControlCurtain` 正在播滑入动画，首帧
  /// `maxScrollExtent` / 卡片布局尚未稳定；等一帧后再量再跳。
  void _scheduleLocate() {
    if (_locateScheduled) return;
    _locateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _locateScheduled = false;
      if (!mounted) return;
      _locateCurrent();
    });
  }

  /// 把当前集滚进视口。
  ///
  /// 1. 实测行高（首卡 + 间距）→ `jumpTo(target * stride)`：一次性落到
  ///    附近，避免惰性列表里目标卡离视口太远而从未构建；
  /// 2. 目标卡已构建 → `ensureVisible` 精确校正（对齐视口顶部留白）；
  /// 3. 目标卡还没构建（估算偏差过大 / 字体缩放）→ 再等一帧重试。
  void _locateCurrent({int attempt = 0}) {
    final index = widget.currentIndex;
    if (index <= 0) return;
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;

    final targetCtx = _targetCardKey.currentContext;
    if (targetCtx == null || !targetCtx.mounted) {
      final stride = _measureCardStride();
      final target = (index * stride) - _viewportPadding;
      final max = position.maxScrollExtent;
      if (max <= 0) return;
      final next = target.clamp(0.0, max);
      if ((next - position.pixels).abs() > 0.5) {
        _scrollController.jumpTo(next);
      }
      // 跳转后目标卡可能刚构建出来：下一帧再精确校正一次。
      if (attempt < 3) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _locateCurrent(attempt: attempt + 1);
        });
      }
      return;
    }

    // 精确校正（动画结束也不需要：ensureVisible 自带动画克制）。
    Scrollable.ensureVisible(
      targetCtx,
      alignment: _targetAlignment,
      duration: Duration.zero,
    );
  }

  /// 实测单卡步进（卡高 + 10px 间距）；量不到时用兜底估算。
  double _measureCardStride() {
    final firstCtx = _firstCardKey.currentContext;
    if (firstCtx == null || !firstCtx.mounted) return _fallbackCardStride;
    final box = firstCtx.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return _fallbackCardStride;
    // `_firstCardKey` 挂在卡片 Padding 内部 → 高度不含 10px 间距。
    return box.size.height + 10;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = (280 * dpr).round();

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: widget.episodes.length,
      itemBuilder: (context, index) {
        final ep = widget.episodes[index];
        final selected = index == widget.currentIndex;
        // 816：实测行高/精确校正锚点——GlobalKey 挂在卡片外层
        // （TvFocusable 的 `playerEpisodeCard_N` Key 保持不变，测试与
        // 落焦查找都依赖它）。
        final KeyedSubtree card = KeyedSubtree(
          key: index == widget.currentIndex
              ? _targetCardKey
              : (index == 0 ? _firstCardKey : null),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TvFocusable(
              key: Key('playerEpisodeCard_$index'),
            focusNode: index == widget.currentIndex ||
                    (widget.currentIndex < 0 && index == 0)
                ? widget.focusNode
                : null,
            radius: 10,
            scale: 1.03,
            onTap: () => widget.onEpisodeSelected(index),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 缩略图：选中集主色描边（与详情页选中集高亮语言一致）
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(UiTokens.radiusSm),
                    border: Border.all(
                      color: selected ? primary : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(UiTokens.radiusSm),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          EmbyImage(
                            url: ep.poster,
                            fit: BoxFit.cover,
                            cacheWidth: cacheWidth,
                          ),
                          if (selected)
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.55),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(Icons.check,
                                    size: 14, color: primary),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  EpisodeSelectPanel.cardTitle(ep),
                  key: Key('playerEpisodeTitle_$index'),
                  style: TextStyle(
                    // 586 统一排版：正文一律纯白 + w500，选中只靠行底与
                    // 对勾表达（旧实现未选中行用次色 54%，同一面板两种灰度）。
                    color: GlassConfig.playerPanelTextPrimary,
                    fontSize: GlassConfig.playerPanelBodySize,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
        );
        return card;
      },
    );
  }
}
