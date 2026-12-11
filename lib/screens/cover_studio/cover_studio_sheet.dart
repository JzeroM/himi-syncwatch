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
import 'package:himi_syncwatch/services/cover_studio/cover_store_service.dart';
import 'package:himi_syncwatch/services/cover_studio/cover_template.dart';
import 'package:himi_syncwatch/services/cover_studio/fabric_template.dart';
import 'package:himi_syncwatch/services/cover_studio/library_cover_uploader.dart';
import 'package:himi_syncwatch/screens/cover_studio/cover_store_sheet.dart';
import 'package:himi_syncwatch/services/emby_error.dart';
import 'package:himi_syncwatch/services/emby_service.dart' show LibraryFolder;
import 'package:himi_syncwatch/services/log_service.dart';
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
///
/// 753 P1（Windows 卡住修复）：玻璃菜单 → 玻璃弹层二连开存在路由呈现
/// 竞态（真机实证「点击后无异常静默」挂起）——看门狗 2s 内弹层内容未
/// 构建即判定呈现挂起，自动 fallback 用 [showDialog] 重开；正常路径行为
/// 不变。全链埋点进 himi_logs（tag=Cover），复现即可定位卡点。
Future<bool?> showCoverStudioSheet(
  BuildContext context, {
  required LibraryFolder library,
  required EmbyServerConfig server,
  required MediaServerService service,
}) async {
  var built = false;
  final sheetFuture = lg.GlassModalSheet.show<bool>(
    context: context,
    initialState: lg.GlassSheetState.full,
    builder: (_) {
      built = true;
      LogService().log('Cover', '工作室弹层已构建');
      return Material(
        type: MaterialType.transparency,
        child:
            _CoverStudioSheet(library: library, server: server, service: service),
      );
    },
  );
  await Future<void>.delayed(const Duration(seconds: 2));
  if (built) return sheetFuture;
  // 呈现挂起 → fallback（原弹层 future 悬空，日志留痕供定位）。
  LogService().log('Cover', '弹层 2s 未构建——fallback showDialog（P1 看门狗）');
  return showDialog<bool>(
    context: context,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900, maxHeight: 720),
        child: Material(
          type: MaterialType.transparency,
          child:
              _CoverStudioSheet(library: library, server: server, service: service),
        ),
      ),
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

  /// 753 P3：社区模板（导入）当前选中；非 null 时渲染走 Fabric 指令路径。
  FabricCoverTemplate? _fabric;
  List<String> _importedNames = const [];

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

  List<ui.Image> _images = const [];

  /// 753 P1：预览 Picture 缓存（参数变更才重建；build 零重活）。
  ui.Picture? _previewPicture;
  String? _previewKey;

  String get _draftKey =>
      CoverStudioDrafts.keyFor(widget.server.id, widget.library.id);

  @override
  void initState() {
    super.initState();
    LogService().log('Cover', '工作室 initState：${widget.library.name}');
    try {
      _restoreDraftAndLoad();
    } catch (e) {
      LogService().log('Cover', 'initState 异常：$e');
    }
    _uploader.permission.isAdmin().then((v) {
      if (mounted) setState(() => _isAdmin = v);
    }).catchError((Object e) {
      LogService().log('Cover', '权限判定失败：$e');
    });
  }

  @override
  void dispose() {
    _primaryCtrl.dispose();
    _secondaryCtrl.dispose();
    _previewPicture?.dispose();
    _loader.dispose();
    super.dispose();
  }

  String get _templateKey =>
      _fabric == null ? _template.id : 'import:${_fabric!.name}';

  Future<void> _restoreDraftAndLoad() async {
    try {
      _importedNames = await ImportedTemplateStore.list();
    } catch (e) {
      LogService().log('Cover', '模板列表加载失败：$e');
    }
    try {
      final draft = await CoverStudioDrafts.load(_draftKey);
      if (draft != null && mounted) {
        // 753 P3：模板键支持 `import:<名>`（社区模板草稿回填；异步加载在
        // setState 外完成后统一落状态）。
        FabricCoverTemplate? fabric;
        var template = _template;
        if (draft.templateId.startsWith('import:')) {
          final name = draft.templateId.substring('import:'.length);
          fabric = await ImportedTemplateStore.load(name);
        } else {
          template = CoverTemplate.builtin.firstWhere(
            (t) => t.id == draft.templateId,
            orElse: () => _template,
          );
        }
        if (mounted) {
          setState(() {
            _template = template;
            _fabric = fabric;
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
      }
    } catch (e) {
      LogService().log('Cover', '草稿回填失败：$e');
    }
    await _refreshMaterials();
  }

  Future<void> _refreshMaterials() async {
    setState(() => _loading = true);
    final sw = Stopwatch()..start();
    try {
      final mats = await _sampler.sample(
        widget.service,
        widget.library.id,
        random: Random(_backgroundSeed),
      );
      LogService().log('Cover', '素材采样完成：${mats.length} 张（${sw.elapsedMilliseconds}ms）');
      final images = await _loader.loadAll(mats);
      LogService().log('Cover', '素材图加载完成：${images.length}/${mats.length}（${sw.elapsedMilliseconds}ms）');
      if (!mounted) return;
      setState(() {
        _images = images;
        _loading = false;
      });
    } catch (e) {
      LogService().log('Cover', '素材加载异常：$e（${sw.elapsedMilliseconds}ms）');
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
          templateId: _templateKey,
          primaryTitle: _primaryCtrl.text,
          secondaryTitle: _secondaryCtrl.text,
          backgroundSeed: _backgroundSeed,
          followTheme: _followTheme,
        ),
      );

  /// 社区模板渲染：Fabric 指令路径（图元子集执行器）。
  Future<Uint8List> _export() {
    final fabric = _fabric;
    if (fabric != null) {
      return CoverRenderer.exportPngFromDrawables(
        drawables: fabric.toDrawables(
          primaryTitle: _primaryCtrl.text.trim(),
          secondaryTitle: _secondaryCtrl.text.trim(),
        ),
        images: _images,
        background: fabric.paletteFor(
          _backgroundSeed,
          accent: _followTheme ? Theme.of(context).colorScheme.primary : null,
        ),
        sourceWidth: fabric.canvasWidth,
        sourceHeight: fabric.canvasHeight,
      );
    }
    return CoverRenderer.exportPng(
        template: _template,
        images: _images,
        primaryTitle: _primaryCtrl.text.trim(),
        secondaryTitle: _secondaryCtrl.text.trim(),
        backgroundSeed: _backgroundSeed,
        accentColor: _followTheme
            ? Theme.of(context).colorScheme.primary
            : null,
      );
  }

  /// 753 P1：预览 Picture 按参数指纹缓存（参数/素材不变不重建）。
  /// 753 P3：社区模板走 Fabric 指令渲染分支。
  ui.Picture _buildPreview() {
    final fabric = _fabric;
    final key = '$_templateKey|${_primaryCtrl.text}|${_secondaryCtrl.text}|'
        '$_backgroundSeed|$_followTheme|'
        '${[for (final i in _images) identityHashCode(i)].join(',')}';
    final cached = _previewPicture;
    if (cached != null && key == _previewKey) return cached;
    final pic = fabric != null
        ? CoverRenderer.buildPictureFromDrawables(
            drawables: fabric.toDrawables(
              primaryTitle: _primaryCtrl.text.trim(),
              secondaryTitle: _secondaryCtrl.text.trim(),
            ),
            images: _images,
            background: fabric.paletteFor(
              _backgroundSeed,
              accent:
                  _followTheme ? Theme.of(context).colorScheme.primary : null,
            ),
            sourceWidth: fabric.canvasWidth,
            sourceHeight: fabric.canvasHeight,
          )
        : CoverRenderer.buildPicture(
            template: _template,
            images: _images,
            primaryTitle: _primaryCtrl.text.trim(),
            secondaryTitle: _secondaryCtrl.text.trim(),
            backgroundSeed: _backgroundSeed,
            accentColor:
                _followTheme ? Theme.of(context).colorScheme.primary : null,
          );
    cached?.dispose();
    _previewPicture = pic;
    _previewKey = key;
    return pic;
  }

  /// 设为封面（本机）：所有人可用，无确认框，即点即生效。
  Future<void> _applyLocal() async {
    LogService().log('Cover', '设为本地封面：开始导出');
    setState(() => _busy = true);
    try {
      final bytes = await _export();
      LogService().log('Cover', '设为本地封面：导出 ${bytes.length}B，落盘');
      await _uploader.saveLocal(widget.library.id, bytes);
      await _saveDraft();
      if (!mounted) return;
      showAppToast(context, '已设为本地封面');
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
    final cards = <Widget>[
      for (final t in CoverTemplate.builtin)
        _TemplateCard(
          label: t.name,
          selected: _fabric == null && t.id == _template.id,
          onTap: () => setState(() {
            _fabric = null;
            _template = t;
          }),
        ),
      // 753 P3：我的模板（社区导入；长按删除）。
      for (final name in _importedNames)
        _TemplateCard(
          label: name,
          selected: _fabric?.name == name,
          onTap: () async {
            final tpl = await ImportedTemplateStore.load(name);
            if (tpl == null || !mounted) return;
            setState(() => _fabric = tpl);
          },
          onLongPress: () => _confirmDeleteImported(name),
        ),
      _TemplateCard(
        label: '社区模板…',
        selected: false,
        onTap: _openStore,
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

  /// 打开社区商店；关闭后刷新「我的模板」。
  Future<void> _openStore() async {
    await showCoverStoreSheet(context);
    if (!mounted) return;
    final names = await ImportedTemplateStore.list();
    if (mounted) setState(() => _importedNames = names);
  }

  /// 长按删除已导入模板（确认框拦截）。
  Future<void> _confirmDeleteImported(String name) async {
    final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('删除模板'),
            content: Text('删除已导入的「$name」？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('删除'),
              ),
            ],
          ),
        ) ??
        false;
    if (!ok || !mounted) return;
    await ImportedTemplateStore.delete(name);
    if (!mounted) return;
    setState(() {
      _importedNames = [for (final n in _importedNames) if (n != name) n];
      if (_fabric?.name == name) _fabric = null;
    });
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
      label: '设为本地封面',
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
    required this.label,
    required this.selected,
    required this.onTap,
    this.onLongPress,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      radius: 12,
      onTap: onTap,
      onLongPress: onLongPress,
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
          label,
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
