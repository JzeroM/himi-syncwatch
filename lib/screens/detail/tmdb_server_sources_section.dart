import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/models/media_item.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/services/server_sources_service.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/server_card.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import '../../core/ui_tokens.dart';

/// 详情页「资源渠道」栏：所有模式显示（含飞牛），多信号匹配跨服务器副本
/// （不依赖 TMDB 配置）；副本 <2 自动隐藏。
class TmdbServerSourcesSection extends ConsumerStatefulWidget {
  const TmdbServerSourcesSection({
    super.key,
    required this.item,
    this.currentServerId,
  });

  final MediaItem item;
  final String? currentServerId;

  @override
  ConsumerState<TmdbServerSourcesSection> createState() =>
      _TmdbServerSourcesSectionState();
}

class _TmdbServerSourcesSectionState
    extends ConsumerState<TmdbServerSourcesSection> {
  List<ServerSourceEntry> _entries = const [];
  bool _loading = true;

  /// 820：是否仍在流式加载（尾部挂骨架占位，已到位的渠道照常显示）。
  bool _streaming = true;

  /// 加载代次（切片/换服务器时作废旧回调，防串味）。
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant TmdbServerSourcesSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.currentServerId != widget.currentServerId) {
      // 820：换片/换服务器 → 清空并按新的流式加载重来。
      setState(() {
        _entries = const [];
        _loading = true;
        _streaming = true;
      });
      _load();
    }
  }

  Future<void> _load() async {
    final service = ref.read(serverSourcesServiceProvider);
    // 820：流式出现——当前服务器那条同步就推（网络零成本），其余服务器
    // 谁先命中谁先出，不再等最慢那台（此前 Future.wait 导致「等一会儿才
    // 整块出现」）。结果仍按 findSources 的完整列表兜底对齐。
    final generation = ++_loadGeneration;
    var streamed = <ServerSourceEntry>[];
    try {
      final entries = await service.findSources(
        widget.item,
        ref.read(embyServerListProvider),
        activeServerId: ref.read(embyConfigProvider)?.id,
        currentServerId: widget.currentServerId,
        onFound: (entry) {
          if (!mounted || generation != _loadGeneration) return;
          // 已在列表里的不重复追加（缓存命中会走同一回调）。
          if (streamed.any((e) => e.server.id == entry.server.id)) return;
          setState(() {
            streamed = [...streamed, entry];
            _entries = streamed;
            // 已有内容就不再显示加载态：尾部只挂骨架占位。
            _loading = false;
          });
        },
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _entries = entries;
        _loading = false;
        _streaming = false;
      });
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _loading = false;
          _streaming = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // 820：完全没内容时才转圈（当前服务器那条同步就到位，通常一闪而过）。
    if (_loading && _entries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    // 只有 1 条且仍在加载：占位等其余服务器，避免「闪现后消失」。
    if (_entries.length < 2 && !_streaming) return const SizedBox.shrink();
    final tailSkeleton = _streaming ? 1 : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            '资源渠道',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        SizedBox(
          height: 68,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _entries.length + tailSkeleton,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              // 820：尾部骨架占位（横向同高，减少「陆续出现」时的版式跳动）。
              if (index >= _entries.length) {
                return const _SourceTailSkeleton();
              }
              final entry = _entries[index];
              final current = entry.server.id == widget.currentServerId;
              return TvFocusable(
                radius: 12,
                onTap: () {
                  if (current) return;
                  context.pushReplacement(
                    '/detail/${entry.item.id}?server=${Uri.encodeComponent(entry.server.id)}&aggregate=true',
                  );
                },
                child: GlassContainer(
                  borderRadius: BorderRadius.circular(UiTokens.radiusMd),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ServerAvatar(
                        label: entry.server.label,
                        size: 34,
                        imageUrl: serverAvatarUrl(entry.server),
                        imageHeaders: {
                          if (entry.server.accessToken != null)
                            'X-Emby-Token': entry.server.accessToken!,
                        },
                      ),
                      const SizedBox(width: 8),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 140),
                            child: Text(
                              entry.server.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            current ? '当前服务器' : '切换资源',
                            style: TextStyle(
                              fontSize: 11,
                              color: current
                                  ? Theme.of(context).colorScheme.primary
                                  : (Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white54
                                      : HimiText.primary(context)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 820：资源渠道尾部骨架占位（与真实渠道卡同高同宽，流式追加时版式不跳）。
class _SourceTailSkeleton extends StatelessWidget {
  const _SourceTailSkeleton();

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      borderRadius: BorderRadius.circular(UiTokens.radiusMd),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 34,
            height: 34,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: UiShadow.hairlineColor(context),
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 64,
                height: 10,
                decoration: BoxDecoration(
                  color: UiShadow.hairlineColor(context),
                  borderRadius: BorderRadius.circular(UiTokens.radiusXs),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: 40,
                height: 8,
                decoration: BoxDecoration(
                  color: UiShadow.hairlineColor(context),
                  borderRadius: BorderRadius.circular(UiTokens.radiusXs),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
