/// 媒体库封面工作室 · 主面板（手机全屏弹层 / 桌面双栏 / TV 焦点大面板）。
///
/// 入口：媒体库卡片长按（触屏）/ 右键（桌面）/ 长按 OK（TV）→ 菜单
/// 「自定义封面」。模板 + 参数 + 「换一批」（拍板一期不做自由拖拽编辑器）；
/// 「设为封面（本机）」所有人可用且**不自动上传**；「上传到服务器」仅
/// 管理员/服主可见、**确认框后手动触发**（拍板）。
library;

import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_material_sampler.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_renderer.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_studio_drafts.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_template.dart';
import 'package:himi_syncwatch/services/cover_studio/library_cover_uploader.dart';
import 'package:himi_syncwatch/services/emby_error.dart';
import 'package:himi_syncwatch/services/emby_service.dart' show LibraryFolder;
import 'package:himi_syncwatch/services/media_server_service.dart';
import 'package:himi_syncwatch/widgets/app_toast.dart';
import 'package:himi_syncwatch/widgets/glass/glass_context_menu.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

/// 库卡片长按菜单：「自定义封面」。
Future<void> showLibraryCoverMenu(
  BuildContext context,
  Rect anchor,
  VoidCallback onCustomCover,
) {
  return showGlassContextMenu(
    context,
    anchor: anchor,
    actions: [
      GlassMenuAction(
        icon: Icons.wallpaper_outlined,
        label: '自定义封面',
        onTap: onCustomCover,
      ),
    ],
  );
}

/// 打开封面工作室；返回 true = 封面已变化（调用方刷新显示）。
Future<bool?> showCoverStudioSheet(
  BuildContext context, {
  required LibraryFolder library,
  required EmbyServerConfig server,
  required MediaServerService service,
}) {
  return lg.GlassModalSheet.show<bool>(
    context: context,
    initialState: lg.GlassSheetState.full,
    builder: (_) => Material(
      type: MaterialType.transparency,
      child: _CoverStudioSheet(library: library, server: server, service: service),
    ),
  );
}

class _CoverStudioSheet extends ConsumerStatefulWidget {
  const _CoverStudioSheet({
    required this.library,
    required this.server,
    required this.service,
  });

  final LibraryFolder library;
  final EmbyServerConfig server;
  final MediaServerService service;

  @override
  ConsumerState<_CoverStudioSheet> createState() => _CoverStudioSheetState();
}

class _CoverStudioSheetState extends ConsumerState<_CoverStudioSheet> {
  CoverTemplate _template = CoverTemplate.builtin.first;
  int _backgroundSeed = 0;
  bool _followTheme = false;
  bool _loading = true;
  bool _busy = false;
  bool _isAdmin = false;

  late final TextEditingController _primaryCtrl =
      TextEditingController(text: widget.library.name);
  late final TextEditingController _secondaryCtrl =
      TextEditingController(text: '甄选合集');

  final CoverMaterialSampler _sampler = const CoverMaterialSampler();
  late final CoverMaterialLoader _loader =
      CoverMaterialLoader(token: widget.server.accessToken ?? '');
  late final LibraryCoverUploader _uploader =
      LibraryCoverUploader(service: widget.service, server: widget.server);

  List<CoverMaterial> _materials = const [];
  List<ui.Image> _images = const [];

  String get _draftKey =>
      CoverStudioDrafts.keyFor(widget.server.id, widget.library.id);

  @override
  void initState() {
    super.initState();
    _restoreDraftAndLoad();
    _uploader.permission.isAdmin().then((v) {
      if (mounted) setState(() => _isAdmin = v);
    });
  }

  @override
  void dispose() {
    _primaryCtrl.dispose();
    _secondaryCtrl.dispose();
    _loader.dispose();
    super.dispose();
  }

  Future<void> _restoreDraftAndLoad() async {
    final draft = await CoverStudioDrafts.load(_draftKey);
    if (draft != null && mounted) {
      setState(() {
        _template = CoverTemplate.builtin.firstWhere(
          (t) => t.id == draft.templateId,
          orElse: () => _template,
        );
        _backgroundSeed = draft.backgroundSeed;
        _followTheme = draft.followTheme;
        if (draft.primaryTitle.isNotEmpty) {
          _primaryCtrl.text = draft.primaryTitle;
        }
        if (draft.secondaryTitle.isNotEmpty) {
          _secondaryCtrl.text = draft.secondaryTitle;
        }
      });
    }
    await _refreshMaterials();
  }

  Future<void> _refreshMaterials() async {
    setState(() => _loading = true);
    try {
      final mats = await _sampler.sample(
        widget.service,
        widget.library.id,
        random: Random(_backgroundSeed),
      );
      final images = await _loader.loadAll(mats);
      if (!mounted) return;
      setState(() {
        _materials = mats;
        _images = images;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _randomize() {
    setState(() => _backgroundSeed = CoverTemplate.newSeed());
    _refreshMaterials();
  }

  Future<void> _saveDraft() => CoverStudioDrafts.save(
        _draftKey,
        CoverStudioDraft(
          templateId: _template.id,
          primaryTitle: _primaryCtrl.text,
          secondaryTitle: _secondaryCtrl.text,
          backgroundSeed: _backgroundSeed,
          followTheme: _followTheme,
        ),
      );

  Future<Uint8List> _export() => CoverRenderer.exportPng(
        template: _template,
        images: _images,
        primaryTitle: _primaryCtrl.text.trim(),
        secondaryTitle: _secondaryCtrl.text.trim(),
        backgroundSeed: _backgroundSeed,
        accentColor: _followTheme
            ? Theme.of(context).colorScheme.primary
            : null,
      );

  ui.Picture _buildPreview() => CoverRenderer.buildPicture(
        template: _template,
        images: _images,
        primaryTitle: _primaryCtrl.text.trim(),
        secondaryTitle: _secondaryCtrl.text.trim(),
        backgroundSeed: _backgroundSeed,
        accentColor:
            _followTheme ? Theme.of(context).colorScheme.primary : null,
      );

  /// 设为封面（本机）：所有人可用，无确认框，即点即生效。
  Future<void> _applyLocal() async {
    setState(() => _busy = true);
    try {
      final bytes = await _export();
      await _uploader.saveLocal(widget.library.id, bytes);
      await _saveDraft();
      if (!mounted) return;
      showAppToast(context, '已设为封面');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showAppToast(context, '生成封面失败：$e');
      }
    }
  }

  /// 上传到服务器（仅管理员；确认框拦截；成功同时落本地）。
  Future<void> _uploadToServer() async {
    final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('上传封面到服务器'),
            content: const Text(
              '将替换该媒体库在服务器上的封面，所有客户端可见，'
              '原封面会被覆盖。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('确认上传'),
              ),
            ],
          ),
        ) ??
        false;
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final bytes = await _export();
      await _uploader.uploadToServer(widget.library.id, bytes);
      await _saveDraft();
      if (!mounted) return;
      showAppToast(context, '封面已上传到服务器');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showAppToast(context, '上传失败：${friendlyEmbyError(e)}');
      }
    }
  }

  /// 恢复默认：本机即时生效；管理员额外恢复服务器封面（确认框拦截）。
  Future<void> _restoreDefault() async {
    if (_isAdmin) {
      final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('恢复默认封面'),
              content: const Text(
                '将清除本机自定义封面，并恢复该媒体库在服务器上的默认封面。',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('确认恢复'),
                ),
              ],
            ),
          ) ??
          false;
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await _uploader.restoreLocal(widget.library.id);
      if (_isAdmin) await _uploader.restoreServer(widget.library.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showAppToast(context, '恢复失败：${friendlyEmbyError(e)}');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    final wide = !tvMode && MediaQuery.sizeOf(context).width >= 720;
    return Stack(
      children: [
        if (tvMode)
          _buildTvLayout(context)
        else if (wide)
          _buildWideLayout(context)
        else
          _buildNarrowLayout(context),
        if (_busy)
          const Positioned.fill(
            child: ColoredBox(
              color: Color(0x66000000),
              child: Center(
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ── 手机（窄）：纵向滚动 ──────────────────────────────────

  Widget _buildNarrowLayout(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(context),
          const SizedBox(height: 12),
          _buildPreviewBox(),
          const SizedBox(height: 12),
          _buildTemplateStrip(horizontal: true),
          const SizedBox(height: 12),
          _buildTitleInputs(context),
          const SizedBox(height: 8),
          _buildBackgroundOptions(context),
          const SizedBox(height: 16),
          _buildButtons(context, stacked: true),
        ],
      ),
    );
  }

  // ── 桌面（宽）：左预览+操作 / 右模板+参数 ────────────────────

  Widget _buildWideLayout(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(context),
                const SizedBox(height: 12),
                _buildPreviewBox(),
                const SizedBox(height: 16),
                _buildButtons(context, stacked: false),
              ],
            ),
          ),
          const SizedBox(width: 20),
          SizedBox(
            width: 300,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTemplateStrip(horizontal: false),
                const SizedBox(height: 12),
                _buildTitleInputs(context),
                const SizedBox(height: 8),
                _buildBackgroundOptions(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── TV：大预览 + 焦点控件（无输入法）────────────────────────

  Widget _buildTvLayout(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(context),
          const SizedBox(height: 12),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: _buildPreviewBox(),
            ),
          ),
          const SizedBox(height: 16),
          _buildTemplateStrip(horizontal: true),
          const SizedBox(height: 12),
          // TV 无输入法：主标题固定库名，副标题预设步进。
          _buildTvSubtitlePresets(context),
          const SizedBox(height: 16),
          _buildButtons(context, stacked: false),
        ],
      ),
    );
  }

  // ── 共享区块 ────────────────────────────────────────────

  Widget _buildHeader(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            '封面工作室 · ${widget.library.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: HimiText.primary(context),
            ),
          ),
        ),
        IconButton(
          key: const ValueKey('coverStudioClose'),
          icon: Icon(Icons.close, color: HimiText.secondary(context)),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildPreviewBox() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: _loading && _images.isEmpty
            ? const ColoredBox(
                color: Color(0xFF1A1A1A),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            : CustomPaint(
                painter: _PreviewPainter(_buildPreview()),
              ),
      ),
    );
  }

  Widget _buildTemplateStrip({required bool horizontal}) {
    final cards = [
      for (final t in CoverTemplate.builtin)
        _TemplateCard(
          template: t,
          selected: t.id == _template.id,
          onTap: () => setState(() => _template = t),
        ),
    ];
    if (horizontal) {
      return SizedBox(
        height: 64,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: cards.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) => cards[i],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          cards[i],
        ],
      ],
    );
  }

  Widget _buildTitleInputs(BuildContext context) {
    return Column(
      children: [
        TextField(
          key: const ValueKey('coverPrimaryTitle'),
          controller: _primaryCtrl,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: '主标题'),
          style: TextStyle(color: HimiText.primary(context)),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('coverSecondaryTitle'),
          controller: _secondaryCtrl,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: '副标题'),
          style: TextStyle(color: HimiText.primary(context)),
        ),
      ],
    );
  }

  Widget _buildTvSubtitlePresets(BuildContext context) {
    const presets = ['甄选合集', '典藏片单', '精心甄选', ''];
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final p in presets)
          TvFocusable(
            radius: 12,
            onTap: () => setState(() => _secondaryCtrl.text = p),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _secondaryCtrl.text == p
                      ? Theme.of(context).colorScheme.primary
                      : Colors.white24,
                ),
              ),
              child: Text(
                p.isEmpty ? '无副标题' : p,
                style: TextStyle(color: HimiText.primary(context), fontSize: 15),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBackgroundOptions(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            '背景配色',
            style: TextStyle(color: HimiText.secondary(context), fontSize: 13),
          ),
        ),
        _OptionChip(
          label: '随机',
          selected: !_followTheme,
          onTap: () => setState(() {
            _followTheme = false;
            _backgroundSeed = CoverTemplate.newSeed();
          }),
        ),
        const SizedBox(width: 8),
        _OptionChip(
          label: '跟随主题',
          selected: _followTheme,
          onTap: () => setState(() => _followTheme = true),
        ),
      ],
    );
  }

  Widget _buildButtons(BuildContext context, {required bool stacked}) {
    final primary = _GlassActionButton(
      key: const ValueKey('coverApplyLocal'),
      label: '设为封面（本机）',
      icon: Icons.wallpaper_outlined,
      filled: true,
      onTap: _busy ? () {} : _applyLocal,
    );
    final shuffle = _GlassActionButton(
      key: const ValueKey('coverReshuffle'),
      label: '换一批',
      icon: Icons.shuffle,
      onTap: _busy ? () {} : _randomize,
    );
    final upload = _GlassActionButton(
      key: const ValueKey('coverUploadServer'),
      label: '上传到服务器',
      icon: Icons.cloud_upload_outlined,
      onTap: _busy ? () {} : _uploadToServer,
    );
    final restore = _GlassActionButton(
      key: const ValueKey('coverRestoreDefault'),
      label: '恢复默认',
      icon: Icons.settings_backup_restore,
      onTap: _busy ? () {} : _restoreDefault,
    );

    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(child: primary),
            const SizedBox(width: 10),
            Expanded(child: shuffle),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            // 仅管理员/服主可见（拍板）；默认不自动上传。
            if (_isAdmin) ...[
              Expanded(child: upload),
              const SizedBox(width: 10),
            ],
            Expanded(child: restore),
          ]),
        ],
      );
    }
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        primary,
        shuffle,
        if (_isAdmin) upload,
        restore,
      ],
    );
  }
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.picture);

  final ui.Picture picture;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / kCoverCanvasWidth);
    canvas.drawPicture(picture);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PreviewPainter old) => old.picture != picture;
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({
    required this.template,
    required this.selected,
    required this.onTap,
  });

  final CoverTemplate template;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      radius: 12,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: selected ? 0.16 : 0.07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : Colors.white24,
            width: selected ? 2 : 1,
          ),
        ),
        child: Text(
          template.name,
          style: TextStyle(
            color: HimiText.primary(context),
            fontSize: 14,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

class _OptionChip extends StatelessWidget {
  const _OptionChip({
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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: selected ? 0.16 : 0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : Colors.white24,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(color: HimiText.primary(context), fontSize: 13),
        ),
      ),
    );
  }
}

class _GlassActionButton extends StatelessWidget {
  const _GlassActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.filled = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return TvFocusable(
      radius: 12,
      scale: 1.0,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(
          color: filled
              ? accent.withValues(alpha: 0.28)
              : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: filled ? accent : Colors.white24,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: HimiText.primary(context)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: HimiText.primary(context),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
