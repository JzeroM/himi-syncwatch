/// 社区模板商店面板：浏览 / 搜索 / 导入社区模板（library-cover-store）。
///
/// 数据源 raw.githubusercontent 直取（无 token）；导入持久化到
/// [ImportedTemplateStore] 并保留 author 署名；离线导入走
/// `BackupFileIo.pick()`（选 template.json）。
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/services/backup/backup_file_io.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_store_service.dart';
import 'package:himi_syncwatch/services/log_service.dart';
import 'package:himi_syncwatch/widgets/app_toast.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;
import 'package:himi_syncwatch/core/himi_colors.dart';
import 'package:himi_syncwatch/widgets/skeleton.dart';
import '../../core/ui_tokens.dart';

/// 打开商店面板；返回 true = 有新导入（调用方刷新模板选择器）。
/// [store] 可注入（测试 mock / 调用方共享预热实例）。
///
/// 761：与工作室同款分发——**桌面直开玻璃 Dialog**（绕开液态弹层管线，
/// 754 P5 真机实证的「构建但不上屏」隐形假死），移动端/TV 保留
/// GlassModalSheet。面板**先进后加载**（骨架即上屏，目录后台竞速加载）。
Future<bool?> showCoverStoreSheet(
  BuildContext context, {
  CoverStoreService? store,
}) {
  Widget sheet() => Material(
        type: MaterialType.transparency,
        child: _CoverStoreSheet(store: store),
      );

  Widget glassDialog() => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(UiTokens.radiusXl),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              decoration: BoxDecoration(
                color: HimiColors.of(context).popupBg,
                borderRadius: BorderRadius.circular(UiTokens.radiusXl),
                border: Border.all(color: HimiColors.of(context).border),
              ),
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                // 763：显式定界（Dialog 的 IntrinsicWidth 会按内容定宽高）。
                width: (MediaQuery.sizeOf(context).width - 72)
                    .clamp(320.0, 960.0),
                height: (MediaQuery.sizeOf(context).height - 72)
                    .clamp(360.0, 720.0),
                child: sheet(),
              ),
            ),
          ),
        ),
      );

  final desktop = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);
  if (desktop) {
    LogService().log('Cover', '商店：桌面直开玻璃 Dialog（绕开液态弹层管线）');
    return showDialog<bool>(
      context: context,
      builder: (_) => glassDialog(),
    );
  }
  return lg.GlassModalSheet.show<bool>(
    context: context,
    initialState: lg.GlassSheetState.full,
    builder: (_) => sheet(),
  );
}

class _CoverStoreSheet extends StatefulWidget {
  const _CoverStoreSheet({this.store});

  final CoverStoreService? store;

  @override
  State<_CoverStoreSheet> createState() => _CoverStoreSheetState();
}

class _CoverStoreSheetState extends State<_CoverStoreSheet> {
  late final CoverStoreService _store = widget.store ?? CoverStoreService();
  final TextEditingController _searchCtrl = TextEditingController();

  List<CoverStoreTemplate> _entries = const [];
  Set<String> _imported = {};
  String _filter = 'all'; // all | library | collection
  bool _loading = true;
  String? _error;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // 758 P8：可见目录（竖版模板 + 黑名单剔除；商店未来新增竖版同样不显示）。
      final entries = await _store.searchVisible(_searchCtrl.text);
      // 763：老数据一键迁移（JSON 名键 → 商店文件夹名，含孤儿预览收养）——
      // 预览/已导入判定/命名错位的根治；幂等。
      final catalog = await _store.fetchCatalog();
      await ImportedTemplateStore.migrateLegacyKeys(
          [for (final t in catalog) t.name]);
      // 756 F1：目录在手 → 旧导入模板缺失的分类元数据自动回填归位。
      await ImportedTemplateStore.backfillMissingMeta(entries);
      final imported = (await ImportedTemplateStore.list()).toSet();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _imported = imported;
        _loading = false;
      });
      // 763：导入即带图（存量兜底）——后台回填缺预览的模板（官方图优先，
      // 拉不到自渲染占位），完成后刷新卡片缩略。
      unawaited(ImportedTemplateStore.backfillPreviews((key) async {
        final bytes = await _store.fetchPreview(key);
        return bytes != null;
      }).then((_) {
        if (mounted) setState(() {});
      }));
    } catch (e) {
      LogService().log('Cover', '商店目录获取失败：$e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '模板目录获取失败，请检查网络';
      });
    }
  }

  Future<void> _import(CoverStoreTemplate entry) async {
    try {
      await _store.fetchTemplate(entry.name,
          uses: entry.uses, tags: entry.tags);
      await _store.fetchPreview(entry.name);
      if (!mounted) return;
      setState(() {
        _changed = true;
        _imported = {..._imported, entry.name};
      });
      showAppToast(context, '已导入「${entry.name}」');
    } catch (e) {
      LogService().log('Cover', '导入失败：${entry.name} $e');
      if (mounted) showAppToast(context, '导入失败：$e');
    }
  }

  Future<void> _offlineImport() async {
    try {
      final picked = await const BackupFileIo().pick();
      if (picked == null || !mounted) return;
      final tpl = await ImportedTemplateStore.importText(picked.name, picked.text);
      if (!mounted) return;
      setState(() {
        _changed = true;
        _imported = {..._imported, tpl.name};
      });
      showAppToast(context, '已导入「${tpl.name}」');
    } catch (e) {
      LogService().log('Cover', '离线导入失败：$e');
      if (mounted) showAppToast(context, '导入失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = [
      for (final e in _entries)
        if (_filter == 'all' || e.uses.contains(_filter)) e,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '社区模板商店',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: HimiText.primary(context),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _offlineImport,
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('从文件导入'),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  '线路：${_store.currentSource ?? '自动'}',
                  style: TextStyle(
                      color: HimiText.secondary(context), fontSize: 11),
                ),
              ),
              IconButton(
                key: const ValueKey('coverStoreClose'),
                icon: Icon(Icons.close, color: HimiText.secondary(context)),
                onPressed: () => Navigator.of(context).pop(_changed),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('coverStoreSearch'),
            controller: _searchCtrl,
            onChanged: (_) => _load(),
            decoration: const InputDecoration(
              hintText: '搜索模板 / 标签',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              _FilterChip(
                label: '全部',
                selected: _filter == 'all',
                onTap: () => setState(() => _filter = 'all'),
              ),
              _FilterChip(
                label: '媒体库',
                selected: _filter == 'library',
                onTap: () => setState(() => _filter = 'library'),
              ),
              _FilterChip(
                label: '合集',
                selected: _filter == 'collection',
                onTap: () => setState(() => _filter = 'collection'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? // 802：商店列表加载改列表骨架。
                  const SkeletonTileList(count: 4)
                : _error != null
                    ? Center(
                        child: Text(
                          _error!,
                          style: TextStyle(color: HimiText.secondary(context)),
                        ),
                      )
                    : ListView.separated(
                        itemCount: visible.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, i) =>
                            _TemplateRow(entry: visible[i]),
                      ),
          ),
        ],
      ),
    );
  }
}

class _TemplateRow extends StatelessWidget {
  const _TemplateRow({required this.entry});

  final CoverStoreTemplate entry;

  @override
  Widget build(BuildContext context) {
    final state = context.findAncestorStateOfType<_CoverStoreSheetState>();
    final imported = state?._imported.contains(entry.name) ?? false;
    final previewPath = ImportedTemplateStore.previewPath(entry.name);
    return TvFocusable(
      radius: 12,
      scale: 1.0,
      onTap: imported ? () {} : () => state?._import(entry),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: HimiColors.of(context).inputFill,
          borderRadius: BorderRadius.circular(UiTokens.radiusMd),
          border: Border.all(color: HimiColors.of(context).border),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(UiTokens.radiusSm),
              child: SizedBox(
                width: 96,
                height: 54,
                child: previewPath != null
                    ? Image.file(File(previewPath), fit: BoxFit.cover)
                    : Image.network(
                        state?._store.previewUrl(entry.name) ?? '',
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const ColoredBox(
                          color: Color(0xFF2A2A2E),
                          child: Icon(Icons.movie, size: 20),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: HimiText.primary(context),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    entry.tags.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: HimiText.secondary(context),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              imported ? '已导入' : '导入',
              style: TextStyle(
                color: imported
                    ? Theme.of(context).colorScheme.primary
                    : HimiText.primary(context),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      radius: 10,
      scale: 1.0,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? HimiColors.of(context).navIndicator
              : HimiColors.of(context).inputFill,
          borderRadius: BorderRadius.circular(UiTokens.radiusSm),
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : HimiColors.of(context).border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(color: HimiText.primary(context), fontSize: 12),
        ),
      ),
    );
  }
}
