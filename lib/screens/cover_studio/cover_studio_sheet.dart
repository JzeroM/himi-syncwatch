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

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/services/cover_studio/builtin_cover_templates.dart';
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
/// 754 P5（面板可见性根治）：真机实证 GlassModalSheet 在部分 Windows
/// 环境「构建但不上屏」（隐形 barrier 吞点击 = 假死）——
/// - **桌面**：直接用玻璃质感 [Dialog] 呈现（BackdropFilter 磨砂壳），
///   一步绕开液态弹层呈现管线；
/// - **移动端/TV**：保留 GlassModalSheet + **上屏看门狗**（~800ms 内面板
///   RenderBox 未真实进窗 → 自动关掉隐形弹层 fallback 玻璃 Dialog）。
/// 全链埋点进 himi_logs（tag=Cover），「面板上屏」是看到面板的铁证。
Future<bool?> showCoverStudioSheet(
  BuildContext context, {
  required LibraryFolder library,
  required EmbyServerConfig server,
  required MediaServerService service,
}) {
  Widget sheet() => Material(
        type: MaterialType.transparency,
        child: _CoverStudioSheet(
            library: library, server: server, service: service),
      );

  Widget glassDialog() => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xCC1B1B20),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white24),
              ),
              padding: const EdgeInsets.all(12),
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: 960, maxHeight: 720),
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
    LogService().log('Cover', '桌面直开玻璃 Dialog（绕开液态弹层管线）');
    return showDialog<bool>(
      context: context,
      builder: (_) => glassDialog(),
    );
  }

  // 移动端/TV：GlassModalSheet + 上屏看门狗。
  final controller = lg.GlassModalSheetController();
  var presented = false;
  final sheetFuture = lg.GlassModalSheet.show<bool>(
    context: context,
    controller: controller,
    initialState: lg.GlassSheetState.full,
    builder: (_) {
      LogService().log('Cover', '工作室弹层已构建');
      // GlassModalSheet 不带 Material 祖先（TextField/Switch 需要）。
      return Material(
        type: MaterialType.transparency,
        child: _CoverStudioSheet(
          library: library,
          server: server,
          service: service,
          onPresented: () => presented = true,
        ),
      );
    },
  );
  return Future<bool?>.delayed(const Duration(milliseconds: 800)).then((_) {
    if (presented) return sheetFuture;
    // 面板未真实上屏 → 关掉隐形弹层（snapToState(hidden) 同步 pop 路由），
    // fallback 玻璃 Dialog 重开——用户必然看得见、点得动。
    LogService().log('Cover', '弹层 800ms 未上屏——fallback 玻璃 Dialog（P5 看门狗）');
    try {
      controller.snapToState(lg.GlassSheetState.hidden, animate: false);
    } catch (_) {}
    return showDialog<bool>(
      context: context,
      builder: (_) => glassDialog(),
    );
  });
}

class _CoverStudioSheet extends ConsumerStatefulWidget {
  const _CoverStudioSheet({
    required this.library,
    required this.server,
    required this.service,
    this.onPresented,
  });

  final LibraryFolder library;
  final EmbyServerConfig server;
  final MediaServerService service;

  /// 754 P5：面板真实上屏回调（RenderBox 进窗才算；看门狗判据）。
  final VoidCallback? onPresented;

  @override
  ConsumerState<_CoverStudioSheet> createState() => _CoverStudioSheetState();
}

class _CoverStudioSheetState extends ConsumerState<_CoverStudioSheet> {
  /// 756：当前模板——内置 7 套与社区导入统一为 [FabricCoverTemplate]，
  /// 与官方同构的 textVar 单一渲染路径（官方内置同样用 textVar 标记）。
  FabricCoverTemplate? _selected;
  bool _selectedIsBuiltin = true;

  /// 756：官方内置 7 套（assets/cover_templates/，MIT 原版 JSON）。
  List<FabricCoverTemplate> _builtin = const [];

  /// 754 P7：已导入模板（名 + 分类元数据）；分类 chips 过滤用。
  List<({String name, List<String> uses})> _imported = const [];

  /// 754 P7：当前分类（内置/媒体库/合集；无「全部」，默认内置）。
  String _category = '内置';

  int _backgroundSeed = 0;
  bool _followTheme = false;

  /// 758 P10：标题微调（主/副 × 字号倍率/画布偏移/颜色覆盖）。
  double _primaryScale = 1.0;
  double _secondaryScale = 1.0;
  Offset _primaryOffset = Offset.zero;
  Offset _secondaryOffset = Offset.zero;
  Color? _primaryColor;
  Color? _secondaryColor;

  /// 微调目标（0 = 主标题，1 = 副标题）。
  int _tuneTarget = 0;

  /// 预览标题命中区（画布坐标；拖拽/选中框用）。
  final Map<String, Rect> _titleBoxes = {};
  int _dragTarget = -1;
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

  /// 754 P4：素材（按模板图位数裁剪）+ 渐进就绪槽位（对齐 _materials）。
  List<CoverMaterial> _materials = const [];
  List<ui.Image?> _slots = const [];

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
    _schedulePresentedCheck(0);
  }

  /// 754 P5：面板「真实上屏」检测（RenderBox 进窗才算；看门狗判据）。
  void _schedulePresentedCheck(int attempt) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.onPresented == null) return;
      final box = context.findRenderObject() as RenderBox?;
      final screen = MediaQuery.sizeOf(context);
      var visible = false;
      if (box != null && box.attached && box.hasSize) {
        final tl = box.localToGlobal(Offset.zero);
        visible = tl.dx < screen.width &&
            tl.dy < screen.height &&
            tl.dx + box.size.width > 0 &&
            tl.dy + box.size.height > 0;
      }
      if (visible) {
        widget.onPresented!.call();
        LogService().log('Cover', '面板上屏');
      } else if (attempt < 5) {
        _schedulePresentedCheck(attempt + 1);
      }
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

  String get _templateKey {
    final sel = _selected;
    if (sel == null) return '';
    return (_selectedIsBuiltin ? 'builtin:' : 'import:') + sel.name;
  }

  /// 758 P10：标题样式组装（toDrawables 传参）。
  CoverTitleStyle _styleOf(int target) => target == 0
      ? CoverTitleStyle(
          fontScale: _primaryScale,
          offset: _primaryOffset,
          color: _primaryColor,
        )
      : CoverTitleStyle(
          fontScale: _secondaryScale,
          offset: _secondaryOffset,
          color: _secondaryColor,
        );

  /// 旧版内置模板 id → 官方名（草稿兼容迁移）。
  static const Map<String, String> _legacyBuiltinNames = {
    'stacked-cards': '圆角叠卡',
    'poster-wall': '直列海报墙',
    'diagonal-hero': '斜切大图',
    'centered-title': '柔雾居中标题',
  };

  /// 754 P4：当前模板实际引用的素材图位数（按需加载依据）。
  int get _neededSlotCount => _selected?.imageSlotCount ?? 1;

  /// 754 P7：导入模板分类归属（meta uses 含 collection → 合集，否则媒体库）。
  List<String> _usesOf(String name) {
    for (final e in _imported) {
      if (e.name == name) return e.uses;
    }
    return const ['library'];
  }

  Future<void> _restoreDraftAndLoad() async {
    try {
      _builtin = await BuiltinCoverTemplates.load();
    } catch (e) {
      LogService().log('Cover', '内置模板加载失败：$e');
    }
    try {
      final names = await ImportedTemplateStore.list();
      final withMeta = <({String name, List<String> uses})>[];
      for (final n in names) {
        // 758 P8：旧误导入的竖版模板隐藏（横版用途不适用）。
        if (await ImportedTemplateStore.isVerticalImported(n)) continue;
        final meta = await ImportedTemplateStore.metaFor(n);
        withMeta.add((name: n, uses: meta.uses));
      }
      _imported = withMeta;
    } catch (e) {
      LogService().log('Cover', '模板列表加载失败：$e');
    }
    try {
      final draft = await CoverStudioDrafts.load(_draftKey);
      FabricCoverTemplate? selected;
      var isBuiltin = true;
      var category = '内置';
      if (draft != null) {
        final key = draft.templateId;
        if (key.startsWith('import:')) {
          final name = key.substring('import:'.length);
          selected = await ImportedTemplateStore.load(name);
          if (selected != null) {
            isBuiltin = false;
            category = _usesOf(name).contains('collection') ? '合集' : '媒体库';
          }
        } else {
          // builtin:<名> 或旧 4 id（映射官方名）。
          final name = key.startsWith('builtin:')
              ? key.substring('builtin:'.length)
              : (_legacyBuiltinNames[key] ?? '');
          for (final t in _builtin) {
            if (t.name == name) {
              selected = t;
              break;
            }
          }
        }
      }
      selected ??= _builtin.isNotEmpty ? _builtin.first : null;
      if (mounted) {
        setState(() {
          _selected = selected;
          _selectedIsBuiltin = isBuiltin;
          _category = category;
          if (draft != null) {
            _backgroundSeed = draft.backgroundSeed;
            _followTheme = draft.followTheme;
            // 758 P10：标题微调回填（每库记忆）。
            _primaryScale = draft.primaryFontScale;
            _secondaryScale = draft.secondaryFontScale;
            _primaryOffset =
                Offset(draft.primaryOffsetX, draft.primaryOffsetY);
            _secondaryOffset =
                Offset(draft.secondaryOffsetX, draft.secondaryOffsetY);
            _primaryColor = draft.primaryColor == null
                ? null
                : Color(draft.primaryColor!);
            _secondaryColor = draft.secondaryColor == null
                ? null
                : Color(draft.secondaryColor!);
            if (draft.primaryTitle.isNotEmpty) {
              _primaryCtrl.text = draft.primaryTitle;
            }
            if (draft.secondaryTitle.isNotEmpty) {
              _secondaryCtrl.text = draft.secondaryTitle;
            }
          }
        });
      }
    } catch (e) {
      LogService().log('Cover', '草稿回填失败：$e');
    }
    await _refreshMaterials();
  }

  /// 754 P4：按需张数 + 快图渐进（下一张画一张，去全屏转圈）。
  /// 「换一批」= 重新采样 + 重新取图（拍板），新批不重复。
  Future<void> _refreshMaterials() async {
    final sw = Stopwatch()..start();
    try {
      final need = _neededSlotCount;
      final pool = await _sampler.sample(
        widget.service,
        widget.library.id,
        random: Random(_backgroundSeed),
      );
      final use = pool.take(need).toList();
      LogService().log('Cover',
          '素材采样完成：池 ${pool.length} / 按需 ${use.length}（${sw.elapsedMilliseconds}ms）');
      if (!mounted) return;
      setState(() {
        _materials = use;
        _slots = List<ui.Image?>.filled(use.length, null);
      });
      await _loader.loadAllPreview(use, onProgress: (slots) {
        if (mounted) setState(() => _slots = List.of(slots));
      });
      LogService().log('Cover', '快图加载完成（${sw.elapsedMilliseconds}ms）');
    } catch (e) {
      LogService().log('Cover', '素材加载异常：$e（${sw.elapsedMilliseconds}ms）');
    }
  }

  void _randomize() {
    // 754 拍板：换一批 = 重新采样 + 重新取图。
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
          // 758 P10：标题微调记忆。
          primaryFontScale: _primaryScale,
          secondaryFontScale: _secondaryScale,
          primaryOffsetX: _primaryOffset.dx,
          primaryOffsetY: _primaryOffset.dy,
          secondaryOffsetX: _secondaryOffset.dx,
          secondaryOffsetY: _secondaryOffset.dy,
          primaryColor: _primaryColor?.toARGB32(),
          secondaryColor: _secondaryColor?.toARGB32(),
        ),
      );

  /// 754 P4：导出走高清（1400/q90；单张失败回退快图；导出后释放高清）。
  Future<Uint8List> _export() async {
    final sw = Stopwatch()..start();
    final highs = await _loader.loadHighSet(
      _materials,
      onProgress: (d, t) {
        if (d == t) {
          LogService().log('Cover', '高清取图完成 $d/$t（${sw.elapsedMilliseconds}ms）');
        }
      },
    );
    final imgs = <ui.Image?>[
      for (var i = 0; i < _materials.length; i++)
        highs[i] ?? (i < _slots.length ? _slots[i] : null),
    ];
    try {
      // 756：单路径——内置/社区统一 Fabric 指令渲染（textVar 标题替换）。
      final fabric = _selected;
      return await CoverRenderer.exportPngFromDrawables(
        drawables: fabric == null
            ? const []
            : fabric.toDrawables(
                primaryTitle: _primaryCtrl.text.trim(),
                secondaryTitle: _secondaryCtrl.text.trim(),
                primaryStyle: _styleOf(0),
                secondaryStyle: _styleOf(1),
              ),
        images: imgs,
        background: fabric?.paletteFor(
          _backgroundSeed,
          accent: _followTheme ? Theme.of(context).colorScheme.primary : null,
        ),
        sourceWidth: fabric?.canvasWidth ?? kCoverCanvasWidth,
        sourceHeight: fabric?.canvasHeight ?? kCoverCanvasHeight,
      );
    } finally {
      CoverMaterialLoader.disposeHigh(highs);
    }
  }

  /// 753 P1：预览 Picture 按参数指纹缓存（参数/素材不变不重建）。
  /// 754 P4：渐进槽位（未就绪图位渲染留背景，就绪一张画一张）。
  /// 756：单路径——内置/社区统一 Fabric 指令渲染（textVar 标题替换）。
  ui.Picture _buildPreview() {
    final fabric = _selected;
    final key = '$_templateKey|${_primaryCtrl.text}|${_secondaryCtrl.text}|'
        '$_backgroundSeed|$_followTheme|'
        '${[for (final i in _slots) identityHashCode(i)].join(',')}';
    final cached = _previewPicture;
    if (cached != null && key == _previewKey) return cached;
    final pic = CoverRenderer.buildPictureFromDrawables(
      drawables: fabric == null
          ? const []
          : fabric.toDrawables(
              primaryTitle: _primaryCtrl.text.trim(),
              secondaryTitle: _secondaryCtrl.text.trim(),
              primaryStyle: _styleOf(0),
              secondaryStyle: _styleOf(1),
            ),
      images: _slots,
      background: fabric?.paletteFor(
        _backgroundSeed,
        accent: _followTheme ? Theme.of(context).colorScheme.primary : null,
      ),
      sourceWidth: fabric?.canvasWidth ?? kCoverCanvasWidth,
      sourceHeight: fabric?.canvasHeight ?? kCoverCanvasHeight,
    );
    cached?.dispose();
    _previewPicture = pic;
    _previewKey = key;
    // 758 P10：记录 textVar 标题命中区（画布坐标；预览拖拽/选中框用）。
    _titleBoxes.clear();
    if (fabric != null) {
      for (final d in fabric.toDrawables(
        primaryTitle: _primaryCtrl.text.trim(),
        secondaryTitle: _secondaryCtrl.text.trim(),
        primaryStyle: _styleOf(0),
        secondaryStyle: _styleOf(1),
      )) {
        if (d is CoverTextDrawable && d.textVar != null) {
          _titleBoxes[
                  d.textVar == '{{primary_title}}' ? 'primary' : 'secondary'] =
              Rect.fromLTWH(d.left, d.top, d.width, d.height);
        }
      }
    }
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
          const SizedBox(height: 10),
          _buildCategoryRow(),
          const SizedBox(height: 10),
          _buildTemplateStrip(horizontal: true),
          const SizedBox(height: 12),
          _buildTitleInputs(context),
          const SizedBox(height: 10),
          _buildTitleFineTune(context),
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
                _buildCategoryRow(),
                const SizedBox(height: 10),
                _buildTemplateStrip(horizontal: false),
                const SizedBox(height: 12),
                _buildTitleInputs(context),
                const SizedBox(height: 10),
                _buildTitleFineTune(context),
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
          const SizedBox(height: 12),
          _buildCategoryRow(),
          const SizedBox(height: 10),
          _buildTemplateStrip(horizontal: true),
          const SizedBox(height: 12),
          // TV 无输入法：主标题固定库名，副标题预设步进。
          _buildTvSubtitlePresets(context),
          const SizedBox(height: 12),
          _buildTitleFineTune(context),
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
    // 754 P4：恒渲染 + 右下角渐进角标 n/N。
    // 758 P10：预览直接拖拽标题（命中 textVar 区）+ 选中框。
    final done = _slots.where((e) => e != null).length;
    final total = _materials.length;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final canvasW = _selected?.canvasWidth ?? kCoverCanvasWidth;
            final k = constraints.maxWidth / canvasW;
            return Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _PreviewPainter(_buildPreview())),
                if (total > 0 && done < total)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$done/$total',
                        style:
                            const TextStyle(color: Colors.white, fontSize: 11),
                      ),
                    ),
                  ),
                // 选中框（拖拽/步进目标高亮）。
                CustomPaint(
                  painter: _SelectionPainter(_titleBoxes, _dragTarget >= 0
                      ? _dragTarget
                      : _tuneTarget, k),
                ),
                Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (e) {
                    final src = e.localPosition / k;
                    for (final entry in _titleBoxes.entries) {
                      if (entry.value.inflate(12).contains(src)) {
                        setState(() {
                          _dragTarget = entry.key == 'primary' ? 0 : 1;
                          _tuneTarget = _dragTarget;
                        });
                        return;
                      }
                    }
                    setState(() => _dragTarget = -1);
                  },
                  onPointerMove: (e) {
                    if (_dragTarget < 0) return;
                    final delta = e.localDelta / k;
                    setState(() {
                      if (_dragTarget == 0) {
                        _primaryOffset += delta;
                      } else {
                        _secondaryOffset += delta;
                      }
                    });
                  },
                  onPointerUp: (_) {
                    if (_dragTarget >= 0) {
                      _dragTarget = -1;
                      _saveDraft();
                      setState(() {});
                    }
                  },
                  child: const SizedBox.expand(),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// 754 P7：分类 chips（内置/媒体库/合集，无「全部」）+ 社区模板**独立按钮**。
  Widget _buildCategoryRow() {
    return Row(
      children: [
        _OptionChip(
          label: '内置',
          selected: _category == '内置',
          onTap: () => setState(() => _category = '内置'),
        ),
        const SizedBox(width: 8),
        _OptionChip(
          label: '媒体库',
          selected: _category == '媒体库',
          onTap: () => setState(() => _category = '媒体库'),
        ),
        const SizedBox(width: 8),
        _OptionChip(
          label: '合集',
          selected: _category == '合集',
          onTap: () => setState(() => _category = '合集'),
        ),
        const Spacer(),
        // 社区模板独立按钮（拍板：移出模板卡片流）。
        TvFocusable(
          radius: 10,
          scale: 1.0,
          onTap: _openStore,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: Theme.of(context)
                  .colorScheme
                  .primary
                  .withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: Theme.of(context).colorScheme.primary),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.storefront,
                    size: 15, color: HimiText.primary(context)),
                const SizedBox(width: 6),
                Text(
                  '社区模板',
                  style: TextStyle(
                    color: HimiText.primary(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 当前分类下的模板卡片（754 P7）。
  List<Widget> _templateCardsForCategory() {
    switch (_category) {
      case '媒体库':
        // 756 F1：双类模板（uses 同含 library/collection）两边都显示。
        return [
          for (final e in _imported)
            if (e.uses.contains('library'))
              _importedCard(e.name),
        ];
      case '合集':
        return [
          for (final e in _imported)
            if (e.uses.contains('collection'))
              _importedCard(e.name),
        ];
      default: // 内置：官方 7 套原版
        return [
          for (final t in _builtin)
            _TemplateCard(
              label: t.name,
              selected: _selectedIsBuiltin && _selected?.name == t.name,
              onTap: () => setState(() {
                _selected = t;
                _selectedIsBuiltin = true;
              }),
            ),
        ];
    }
  }

  Widget _importedCard(String name) => _TemplateCard(
        label: name,
        selected: !_selectedIsBuiltin && _selected?.name == name,
        onTap: () async {
          final tpl = await ImportedTemplateStore.load(name);
          if (tpl == null || !mounted) return;
          setState(() {
            _selected = tpl;
            _selectedIsBuiltin = false;
          });
        },
        onLongPress: () => _confirmDeleteImported(name),
      );

  Widget _buildTemplateStrip({required bool horizontal}) {
    final cards = _templateCardsForCategory();
    if (cards.isEmpty) {
      return SizedBox(
        height: horizontal ? 64 : null,
        child: Center(
          child: Text(
            _category == '内置' ? '暂无模板' : '暂无导入的$_category模板',
            style:
                TextStyle(color: HimiText.secondary(context), fontSize: 12),
          ),
        ),
      );
    }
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

  /// 打开社区商店；关闭后刷新「我的模板」（含分类元数据）。
  Future<void> _openStore() async {
    await showCoverStoreSheet(context);
    if (!mounted) return;
    final names = await ImportedTemplateStore.list();
    final withMeta = <({String name, List<String> uses})>[];
    for (final n in names) {
      // 758 P8：竖版模板隐藏。
      if (await ImportedTemplateStore.isVerticalImported(n)) continue;
      final meta = await ImportedTemplateStore.metaFor(n);
      withMeta.add((name: n, uses: meta.uses));
    }
    if (mounted) setState(() => _imported = withMeta);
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
      _imported = [for (final e in _imported) if (e.name != name) e];
      // 删的是当前选中的社区模板 → 回落第一套内置。
      if (!_selectedIsBuiltin && _selected?.name == name) {
        _selected = _builtin.isNotEmpty ? _builtin.first : null;
        _selectedIsBuiltin = true;
      }
    });
  }

  Widget _buildTitleInputs(BuildContext context) {
    return Column(
      children: [
        TextField(
          key: const ValueKey('coverPrimaryTitle'),
          controller: _primaryCtrl,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: '主标题',
            hintText: '留空保留模板原文',
          ),
          style: TextStyle(color: HimiText.primary(context)),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('coverSecondaryTitle'),
          controller: _secondaryCtrl,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: '副标题',
            hintText: '留空保留模板原文',
          ),
          style: TextStyle(color: HimiText.primary(context)),
        ),
      ],
    );
  }

  /// 758 P10：标题微调区——字号滑杆 / 颜色 / 步进（预览直接拖拽另见）。
  Widget _buildTitleFineTune(BuildContext context) {
    final isPrimary = _tuneTarget == 0;
    final scale = isPrimary ? _primaryScale : _secondaryScale;
    final color = isPrimary ? _primaryColor : _secondaryColor;
    void setScale(double v) {
      setState(() {
        if (isPrimary) {
          _primaryScale = v;
        } else {
          _secondaryScale = v;
        }
      });
    }

    void setColor(Color? c) {
      setState(() {
        if (isPrimary) {
          _primaryColor = c;
        } else {
          _secondaryColor = c;
        }
      });
    }

    void nudge(double dx, double dy) {
      setState(() {
        if (isPrimary) {
          _primaryOffset += Offset(dx, dy);
        } else {
          _secondaryOffset += Offset(dx, dy);
        }
      });
    }

    void reset() {
      setState(() {
        if (isPrimary) {
          _primaryScale = 1.0;
          _primaryOffset = Offset.zero;
          _primaryColor = null;
        } else {
          _secondaryScale = 1.0;
          _secondaryOffset = Offset.zero;
          _secondaryColor = null;
        }
      });
    }

    const presetColors = <({String label, Color? value})>[
      (label: '模板原色', value: null),
      (label: '白', value: Color(0xFFFFFFFF)),
      (label: '黑', value: Color(0xFF111111)),
      (label: '金', value: Color(0xFFFFD27F)),
      (label: '银', value: Color(0xFFDDE3EC)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _OptionChip(
              label: '主标题',
              selected: isPrimary,
              onTap: () => setState(() => _tuneTarget = 0),
            ),
            const SizedBox(width: 8),
            _OptionChip(
              label: '副标题',
              selected: !isPrimary,
              onTap: () => setState(() => _tuneTarget = 1),
            ),
            const Spacer(),
            TvFocusable(
              radius: 10,
              scale: 1.0,
              onTap: reset,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white24),
                ),
                child: Text(
                  '归零',
                  style: TextStyle(
                      color: HimiText.primary(context), fontSize: 12),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text('字号',
                style: TextStyle(
                    color: HimiText.secondary(context), fontSize: 12)),
            Expanded(
              child: Slider(
                value: scale.clamp(0.7, 1.5),
                min: 0.7,
                max: 1.5,
                divisions: 16,
                onChanged: setScale,
              ),
            ),
            SizedBox(
              width: 40,
              child: Text('${(scale * 100).round()}%',
                  style: TextStyle(
                      color: HimiText.primary(context), fontSize: 11)),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final c in presetColors)
              _colorSwatch(context, c.label, c.value, color == c.value,
                  () => setColor(c.value)),
            _colorSwatch(context, '主题', null, false, () {},
                trailing: () => _pickCustomColor(context, color, setColor)),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text('位置',
                style: TextStyle(
                    color: HimiText.secondary(context), fontSize: 12)),
            const SizedBox(width: 8),
            _nudgeButton(context, Icons.keyboard_arrow_up, () => nudge(0, -8)),
            _nudgeButton(context, Icons.keyboard_arrow_down, () => nudge(0, 8)),
            _nudgeButton(
                context, Icons.keyboard_arrow_left, () => nudge(-8, 0)),
            _nudgeButton(
                context, Icons.keyboard_arrow_right, () => nudge(8, 0)),
            const SizedBox(width: 8),
            Text('（或直接拖预览标题）',
                style: TextStyle(
                    color: HimiText.t54(context), fontSize: 11)),
          ],
        ),
      ],
    );
  }

  Widget _colorSwatch(BuildContext context, String label, Color? value,
      bool selected, VoidCallback onTap,
      {VoidCallback? trailing}) {
    final display = value ?? Colors.white.withValues(alpha: 0.25);
    return TvFocusable(
      radius: 8,
      scale: 1.0,
      onTap: trailing ?? onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: selected ? 0.16 : 0.06),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : Colors.white24,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: display,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: Colors.white30),
              ),
            ),
            const SizedBox(width: 5),
            Text(label,
                style: TextStyle(
                    color: HimiText.primary(context), fontSize: 11)),
          ],
        ),
      ),
    );
  }

  Widget _nudgeButton(
      BuildContext context, IconData icon, VoidCallback onTap) {
    return TvFocusable(
      radius: 8,
      scale: 1.0,
      onTap: onTap,
      child: Container(
        width: 30,
        height: 26,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white24),
        ),
        child: Icon(icon, size: 18, color: HimiText.primary(context)),
      ),
    );
  }

  /// 自定义标题颜色（HSV 三滑杆弹窗，轻量级）。
  Future<void> _pickCustomColor(BuildContext context, Color? current,
      void Function(Color?) apply) async {
    final init = HSVColor.fromColor(current ?? Colors.white);
    var hsv = init;
    final result = await showDialog<Color>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('自定义颜色'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 36,
                  decoration: BoxDecoration(
                    color: hsv.toColor(),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white24),
                  ),
                ),
                for (final spec in [
                  ('色相', 0.0, 360.0, hsv.hue, (v) => hsv = hsv.withHue(v)),
                  ('饱和', 0.0, 1.0, hsv.saturation,
                      (v) => hsv = hsv.withSaturation(v)),
                  ('明度', 0.0, 1.0, hsv.value, (v) => hsv = hsv.withValue(v)),
                ])
                  Row(
                    children: [
                      Text(spec.$1,
                          style: const TextStyle(fontSize: 12)),
                      Expanded(
                        child: Slider(
                          value: spec.$4.clamp(spec.$2, spec.$3),
                          min: spec.$2,
                          max: spec.$3,
                          onChanged: (v) => setLocal(() => spec.$5(v)),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(hsv.toColor()),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    if (result != null) apply(result);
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

/// 758 P10：标题选中框（预览 overlay，不进导出 picture）。
class _SelectionPainter extends CustomPainter {
  _SelectionPainter(this.boxes, this.target, this.scale);

  final Map<String, Rect> boxes;

  /// 0 = 主标题，1 = 副标题。
  final int target;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = boxes[target == 0 ? 'primary' : 'secondary'];
    if (rect == null) return;
    final r = Rect.fromLTWH(
      rect.left * scale,
      rect.top * scale,
      rect.width * scale,
      rect.height * scale,
    );
    canvas.drawRect(
      r.inflate(3),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xAA8B5CF6),
    );
  }

  @override
  bool shouldRepaint(_SelectionPainter old) =>
      old.target != target || old.scale != scale || old.boxes != boxes;
}
