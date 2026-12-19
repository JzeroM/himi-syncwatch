/// 媒体库封面工作室 · 主面板（手机全屏弹层 / 桌面双栏 / TV 焦点大面板）。
///
/// 入口：媒体库卡片长按（触屏）/ 右键（桌面）/ 长按 OK（TV）→ 菜单
/// 「自定义封面」。模板 + 参数 + 「换一批」（拍板一期不做自由拖拽编辑器）；
/// 「设为封面（本机）」所有人可用且**不自动上传**；「上传到服务器」仅
/// 管理员/服主可见、**确认框后手动触发**（拍板）。
library;

import 'dart:io';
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
import 'package:himi_syncwatch/core/himi_colors.dart';
import '../../core/ui_tokens.dart';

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
                // 763：显式定界（Dialog 的 IntrinsicWidth 会按内容定宽高，
                // 撑破屏/矮内容溢出的根因）——屏 − 双侧边距，钳 320×360 ~
                // 960×720。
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

  /// 762：选中卡片键（`builtin:<名>` / `import:<落盘键>`）——判定与草稿
  /// 一律用**落盘键**（load 键与文件一一对应）。此前比较 tpl.name：商店
  /// 文件夹名 ≠ JSON name（62/69 套），旧数据选中框恒不亮（用户反馈）。
  String _selectedCardKey = 'builtin:未知';

  /// 756：官方内置 7 套（assets/cover_templates/，MIT 原版 JSON）。
  List<FabricCoverTemplate> _builtin = const [];

  /// 754 P7：已导入模板（名 + 分类元数据）；分类 chips 过滤用。
  List<({String name, List<String> uses})> _imported = const [];

  /// 754 P7：当前分类（内置/媒体库/合集；无「全部」，默认内置）。
  String _category = '内置';

  int _backgroundSeed = 0;
  bool _followTheme = false;

  /// 759-2：配色随机开关（默认关 = 模板原配色，拍板 A；「随机」= 每次生成
  /// 掷 mesh 配色，官方生成行为）。
  bool _randomPalette = false;

  bool _busy = false;
  bool _isAdmin = false;

  late final TextEditingController _primaryCtrl =
      TextEditingController(text: widget.library.name);
  late final TextEditingController _secondaryCtrl =
      TextEditingController(text: '甄选合集');

  final CoverMaterialSampler _sampler = CoverMaterialSampler();
  late final CoverMaterialLoader _loader =
      CoverMaterialLoader(token: widget.server.accessToken ?? '');
  late final LibraryCoverUploader _uploader =
      LibraryCoverUploader(service: widget.service, server: widget.server);

  /// 761：商店服务共享实例（预热缓存随实例走，商店面板复用）。
  final CoverStoreService _storeService = CoverStoreService();

  /// 754 P4：素材（按模板图位数裁剪）+ 渐进就绪槽位（对齐 _materials）。
  List<CoverMaterial> _materials = const [];
  List<ui.Image?> _slots = const [];

  /// 759 P11：backdrop 素材池（artworkSource=backdrop / posterBackground
  /// 用；与 _materials 对齐，不需要时恒空）。
  List<ui.Image?> _backdropSlots = const [];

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

  String get _templateKey => _selectedCardKey;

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
    // 761：预热商店目录（后台并行竞速 + 尺寸探测缓存）——点「社区模板」
    // 大概率秒进（拍板：先进商店再加载，预热只是让「加载」更常已完成）。
    _storeService.fetchCatalogVisible().then((_) {
      LogService().log('Cover', '商店目录预热完成');
    }).catchError((Object e) {
      LogService().log('Cover', '商店目录预热失败：$e');
    });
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
      var category = '内置';
      var selectedKey = 'builtin:未知';
      if (draft != null) {
        final key = draft.templateId;
        if (key.startsWith('import:')) {
          final rawName = key.substring('import:'.length);
          // 762：键制 + 旧键软迁移（resolveKey 含 tpl.name 反查）。
          final name = await ImportedTemplateStore.resolveKey(rawName);
          if (name != null) {
            selected = await ImportedTemplateStore.load(name);
            if (selected != null) {
              selectedKey = 'import:$name';
              category = _usesOf(name).contains('collection') ? '合集' : '媒体库';
            }
          }
        } else {
          // builtin:<名> 或旧 4 id（映射官方名）。
          final name = key.startsWith('builtin:')
              ? key.substring('builtin:'.length)
              : (_legacyBuiltinNames[key] ?? '');
          for (final t in _builtin) {
            if (t.name == name) {
              selected = t;
              selectedKey = 'builtin:${t.name}';
              break;
            }
          }
        }
      }
      if (selected == null) {
        selected = _builtin.isNotEmpty ? _builtin.first : null;
        if (selected != null) selectedKey = 'builtin:${selected.name}';
      }
      if (mounted) {
        setState(() {
          _selected = selected;
          _selectedCardKey = selectedKey;
          _category = category;
          if (draft != null) {
            _backgroundSeed = draft.backgroundSeed;
            _followTheme = draft.followTheme;
            _randomPalette = draft.randomPalette;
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
        _backdropSlots =
            _selected?.needsBackdrop == true ? List<ui.Image?>.filled(use.length, null) : const [];
      });
      await _loader.loadAllPreview(use, onProgress: (slots) {
        if (mounted) setState(() => _slots = List.of(slots));
      });
      // 759 P11：backdrop 池（横图）按需补拉（不阻塞海报渐进）。
      final backdrops = _backdropSlots;
      if (backdrops.isNotEmpty) {
        for (var i = 0; i < use.length; i++) {
          final url = use[i].backdropUrl;
          if (url == null || url.isEmpty) continue;
          final img = await _loader.loadPreview(url);
          if (!mounted) return;
          setState(() => backdrops[i] = img);
        }
      }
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
          randomPalette: _randomPalette,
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
                backgroundSeed: _backgroundSeed,
                randomPalette: _randomPalette,
              ),
        images: imgs,
        background: fabric?.backgroundFor(
          _backgroundSeed,
          accent:
              _followTheme ? Theme.of(context).colorScheme.primary : null,
          randomPalette: _randomPalette,
        ),
        backdropImages: _backdropSlots.isEmpty ? null : _backdropSlots,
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
        '$_backgroundSeed|$_followTheme|$_randomPalette|'
        '${[for (final i in _slots) identityHashCode(i)].join(',')}|'
        '${[for (final i in _backdropSlots) identityHashCode(i)].join(',')}';
    final cached = _previewPicture;
    if (cached != null && key == _previewKey) return cached;
    final pic = CoverRenderer.buildPictureFromDrawables(
      drawables: fabric == null
          ? const []
          : fabric.toDrawables(
              primaryTitle: _primaryCtrl.text.trim(),
              secondaryTitle: _secondaryCtrl.text.trim(),
              backgroundSeed: _backgroundSeed,
              randomPalette: _randomPalette,
            ),
      images: _slots,
      background: fabric?.backgroundFor(
        _backgroundSeed,
        accent: _followTheme ? Theme.of(context).colorScheme.primary : null,
        randomPalette: _randomPalette,
      ),
      backdropImages: _backdropSlots.isEmpty ? null : _backdropSlots,
      sourceWidth: fabric?.canvasWidth ?? kCoverCanvasWidth,
      sourceHeight: fabric?.canvasHeight ?? kCoverCanvasHeight,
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

  /// 上传到服务器（仅管理员；确认框拦截）。761 拍板：**只发服务器、不落
  /// 本地**（成功后清本地覆盖，展示即服务器封面）。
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

  /// 恢复默认（所有人）：761 拍板——**加载服务器现有封面，不重置**：只清
  /// 本地覆盖，不动服务器（撤「管理员恢复服务器默认封面」的重置动作与
  /// 确认框）。
  Future<void> _restoreDefault() async {
    setState(() => _busy = true);
    try {
      await _uploader.restoreLocal(widget.library.id);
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
    // 763：左右结构（拍板）——**左：编辑（不滚动）**，预览按可用高度等比
    // 自适应；**右：只选模板（仅右侧滚动）**，模板多不再挤爆页面。模板卡
    // 全带官方示例图（与手机版同款缩略）。高度基准由弹层显式定界供给
    //（Dialog 的 IntrinsicWidth 会按内容定尺寸——左列 Expanded 无基准、
    // 矮内容溢出的根因，见 glassDialog 的 SizedBox 定界）。
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(context),
                const SizedBox(height: 12),
                Expanded(child: Center(child: _buildPreviewBox())),
                // 763：底部编辑块 = loose Flexible(**flex:2 优先占内在高**)、
                // 内部滚动兜底——①常态：块占 intrinsic（295），预览吃剩余；
                // ②瞬时矮帧/小窗：块内滚动消化（溢出报错根因：固定块 299 >
                // 动画首帧 283）。flex 与预览 1:1 会把块压扁、按钮滚出可视
                // 区（tap 落空的根因）。
                Flexible(
                  fit: FlexFit.loose,
                  flex: 2,
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 14),
                        _buildTitleInputs(context),
                        const SizedBox(height: 8),
                        _buildBackgroundOptions(context),
                        const SizedBox(height: 14),
                        _buildButtons(context, stacked: false),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 20),
          SizedBox(
            width: 320,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildCategoryRow(),
                const SizedBox(height: 10),
                Expanded(
                  child: SingleChildScrollView(
                    child: _buildTemplateStrip(horizontal: false),
                  ),
                ),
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
    final done = _slots.where((e) => e != null).length;
    final total = _materials.length;
    return ClipRRect(
      borderRadius: BorderRadius.circular(UiTokens.radiusMd),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _PreviewPainter(_buildPreview())),
            if (total > 0 && done < total)
              Positioned(
                right: 8,
                bottom: 8,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(UiTokens.radiusSm),
                  ),
                  child: Text(
                    '$done/$total',
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
              ),
          ],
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
              borderRadius: BorderRadius.circular(UiTokens.radiusSm),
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
              preview: t.previewAsset == null
                  ? null
                  : AssetImage(t.previewAsset!),
              selected: _selectedCardKey == 'builtin:${t.name}',
              onTap: () => setState(() {
                _selected = t;
                _selectedCardKey = 'builtin:${t.name}';
              }),
            ),
        ];
    }
  }

  Widget _importedCard(String name) {
    // 759 P11：示例图诚实化——已导入模板显示官方 preview.jpg（导入时落盘）。
    final previewFile = ImportedTemplateStore.previewPath(name);
    return _TemplateCard(
        label: name,
        preview: previewFile != null && File(previewFile).existsSync()
            ? FileImage(File(previewFile))
            : null,
        selected: _selectedCardKey == 'import:$name',
        onTap: () async {
          final tpl = await ImportedTemplateStore.load(name);
          if (tpl == null || !mounted) return;
          setState(() {
            _selected = tpl;
            _selectedCardKey = 'import:$name';
          });
        },
        onLongPress: () => _confirmDeleteImported(name),
      );
  }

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
    await showCoverStoreSheet(context, store: _storeService);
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
      if (_selectedCardKey == 'import:$name') {
        _selected = _builtin.isNotEmpty ? _builtin.first : null;
        _selectedCardKey =
            _selected == null ? 'builtin:未知' : 'builtin:${_selected!.name}';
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
            hintText: '留空不显示',
          ),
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
                color: HimiColors.of(context).inputFill,
                borderRadius: BorderRadius.circular(UiTokens.radiusMd),
                border: Border.all(
                  color: _secondaryCtrl.text == p
                      ? Theme.of(context).colorScheme.primary
                      : HimiColors.of(context).border,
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
        // 759-2 拍板：默认模板原配色（= 官方示例图配色）；「随机」= 官方
        // 生成行为（每次掷色）；「跟随主题」= 主题色派生。
        _OptionChip(
          label: '原色',
          selected: !_followTheme && !_randomPalette,
          onTap: () => setState(() {
            _followTheme = false;
            _randomPalette = false;
          }),
        ),
        const SizedBox(width: 8),
        _OptionChip(
          label: '随机',
          selected: _randomPalette && !_followTheme,
          onTap: () => setState(() {
            _followTheme = false;
            _randomPalette = true;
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
    this.preview,
    this.onLongPress,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// 759 P11：官方 preview 示例图（null = 退回纯文字卡）。
  final ImageProvider? preview;

  @override
  Widget build(BuildContext context) {
    final preview = this.preview;
    return TvFocusable(
      radius: 12,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? HimiColors.of(context).navIndicator
              : HimiColors.of(context).inputFill,
          borderRadius: BorderRadius.circular(UiTokens.radiusMd),
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : HimiColors.of(context).border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (preview != null) ...[
              // 官方示例图（卡片 = 官方渲染效果，生成尽力贴齐）。
              ClipRRect(
                borderRadius: BorderRadius.circular(UiTokens.radiusXs),
                child: Image(
                  image: preview,
                  width: 72,
                  height: 44,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => SizedBox(
                      width: 72,
                      height: 44,
                      child: ColoredBox(color: HimiColors.of(context).inputFill)),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: HimiText.primary(context),
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
          ],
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
              : HimiColors.of(context).inputFill,
          borderRadius: BorderRadius.circular(UiTokens.radiusMd),
          border: Border.all(
            color: filled ? accent : HimiColors.of(context).border,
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
