import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:himi_syncwatch/core/ui_tokens.dart';
import 'package:himi_syncwatch/providers/agora_provider.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/native_player_provider.dart';
import 'package:himi_syncwatch/services/room/qr_image_decoder.dart';
import 'package:himi_syncwatch/utils/gallery_picker.dart';
import 'package:himi_syncwatch/utils/room_code.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/tintable_icon.dart';
import 'package:himi_syncwatch/widgets/tv/tv_exclude_editable.dart';
import 'package:himi_syncwatch/widgets/tv/tv_focusable.dart';
import 'package:himi_syncwatch/widgets/app_toast.dart';
import 'package:himi_syncwatch/services/player/mpv_session_platform.dart';
import 'package:himi_syncwatch/services/player/room_split_prewarm.dart';
import 'package:himi_syncwatch/core/himi_colors.dart';

/// 顶部「房间」入口按钮 + 房间卡片全套交互
/// （创建房间 / 加入房间 / 扫码 / 房间码）。
///
/// 从首页 AppBar 迁出为共享组件：TV 顶栏与首页顶栏（非 TV）复用。
/// TV 模式渲染为带焦点环的 [TvFocusable]，非 TV 保持原 IconButton 形态。
class RoomMenuButton extends ConsumerWidget {
  const RoomMenuButton({super.key, this.qrScan, this.imageScan});

  /// 测试注入点：返回房间码模拟扫码结果；为 null 时走真实 `/scan` 路由。
  @visibleForTesting
  final Future<String?> Function()? qrScan;

  /// 测试注入点：Windows 无相机，返回图片解码出的房间码；
  /// 为 null 时打开系统文件选择框。
  @visibleForTesting
  final Future<String?> Function()? imageScan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tvMode = ref.watch(settingsProvider.select((s) => s.tvMode));
    final hasServer = ref.watch(embyConfigProvider)?.isAuthenticated ?? false;
    final open = () => _showRoomCard(context, ref, hasServer: hasServer);

    if (tvMode) {
      return TvFocusable(
        radius: 12,
        onTap: open,
        child: const SizedBox(
          width: 44,
          height: 44,
          child: Icon(Icons.meeting_room_outlined,
              color: HimiColors.onGlassPrimary),
        ),
      );
    }
    return IconButton(
      // 703e T2/704+：对齐标题胶囊（40×40 钮 + 图标 20 → 胶囊同高 44）。
      // 704：tapTargetSize shrinkWrap——48 触控垫会把胶囊撑大。
      icon: const Icon(
        Icons.meeting_room_outlined,
        size: UiTokens.topCapsuleIconSize,
        color: HimiColors.onGlassPrimary,
      ),
      tooltip: '房间',
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      constraints: const BoxConstraints(
        minWidth: UiTokens.topCapsuleButtonSize,
        minHeight: UiTokens.topCapsuleButtonSize,
      ),
      onPressed: open,
    );
  }

  /// 房间入口玻璃卡片：创建房间 / 加入房间二选一。
  Future<void> _showRoomCard(
    BuildContext context,
    WidgetRef ref, {
    required bool hasServer,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 36),
        child: Material(
          type: MaterialType.transparency,
          // 787：面板宽度封顶 520——此前 Column(stretch) 撑满整窗宽，
          // 桌面上成一条 ~1200px 长条（用户反馈「太长」）。
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: GlassContainer(
            borderRadius: const BorderRadius.all(Radius.circular(20)),
            padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.only(left: 12, bottom: 4),
                  child: Text(
                    '房间',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: HimiColors.onGlassPrimary,
                    ),
                  ),
                ),
                _roomOption(
                  dialogContext: dialogContext,
                  icon: Icons.add_circle_outline,
                  iconAsset: ComponentIcons.roomCreate,
                  title: '创建房间',
                  subtitle: '开一局同步观影',
                  enabled: hasServer,
                  run: () => showCreateRoom(context, ref),
                ),
                _roomOption(
                  dialogContext: dialogContext,
                  icon: Icons.group_add,
                  iconAsset: ComponentIcons.roomJoin,
                  title: '加入房间',
                  subtitle: '粘贴或扫码加入',
                  enabled: true,
                  run: () => showJoinRoomDialog(context, ref,
                      qrScan: qrScan, imageScan: imageScan),
                ),
              ],
            ),
            ),
          ),
        ),
      ),
    );
  }

  /// 785：公开静态入口——桌面房间圆胶囊复用同一面板（不重写）；
  /// await 用于面板关闭后还原常态图标。
  static Future<void> showRoomCard(
    BuildContext context,
    WidgetRef ref, {
    required bool hasServer,
    Future<String?> Function()? qrScan,
    Future<String?> Function()? imageScan,
  }) async {
    await RoomMenuButton(qrScan: qrScan, imageScan: imageScan)
        ._showRoomCard(context, ref, hasServer: hasServer);
  }

  Widget _roomOption({
    required BuildContext dialogContext,
    required IconData icon,
    String? iconAsset,
    required String title,
    required String subtitle,
    required bool enabled,
    required VoidCallback run,
  }) {
    return Opacity(
      opacity: enabled ? 1 : 0.38,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: enabled
            ? () {
                Navigator.pop(dialogContext);
                run();
              }
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              // 705：换自绘 PNG（room_create/room_join），Material 兜底。
              if (iconAsset != null)
                TintableIcon(
                  iconAsset,
                  size: 24,
                  fallback: icon,
                  color: HimiColors.onGlassSecondary,
                )
              else
                Icon(icon, size: 24, color: HimiColors.onGlassSecondary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: HimiColors.onGlassPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: HimiColors.onGlassSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 20, color: HimiColors.onGlassMuted),
            ],
          ),
        ),
      ),
    );
  }

  /// 加入房间流程面板（N28 公共入口：②款导航「加入」子滴直调）。
  static void showJoinRoomDialog(
    BuildContext context,
    WidgetRef ref, {
    Future<String?> Function()? qrScan,
    Future<String?> Function()? imageScan,
  }) {
    final codeController = TextEditingController();
    final nameController = TextEditingController();
    // TV 防御性屏蔽（当前首页 TV 无房间入口；组件已预留 TV 分支，
    // 一旦接入顶栏不会出现输入框焦点卡死）
    final tvMode = ref.read(settingsProvider.select((s) => s.tvMode));
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('加入房间'),
        content: tvExcludeEditable(
          tvMode: tvMode,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: codeController,
                decoration: const InputDecoration(
                  hintText: '粘贴房间码',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
                minLines: 1,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  hintText: '你的昵称',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    // 631：鸿蒙没有 image_picker 实现，相机扫码
                    // （mobile_scanner）也无鸿蒙实现，故与 Windows 同路
                    // ——从相册选图后用纯 Dart 的 QrImageDecoder 解码。
                    final galleryOnly =
                        defaultTargetPlatform == TargetPlatform.windows ||
                            GalleryPicker.isOhos;
                    final result = galleryOnly
                        ? await (imageScan?.call() ??
                            _pickRoomCodeFromImage(context))
                        : await (qrScan?.call() ??
                            context.push<String>('/scan'));
                    if (result == null || !context.mounted) return;
                    final roomData = RoomCode.decode(result);
                    if (roomData == null) {
                      showAppToast(context, '扫码结果无效');
                      return;
                    }
                    final name = nameController.text.trim();
                    if (name.isEmpty) {
                      // 弹窗保持打开，把码写回输入框，等昵称填好后点「加入」
                      codeController.text = result;
                      showAppToast(context, '已扫描到房间码，请填写昵称后加入');
                      return;
                    }
                    Navigator.pop(dialogContext);
                    // 649：原生播放器已开着 → 只聚焦窗口，不重复 push。
                    if (ref.read(nativePlayerActiveProvider)) {
                      await MpvSessionPlatform.focusHostWindow();
                      return;
                    }
                    // 808：进房前预摆位（同开房入口；失败静默回退）。
                    await RoomSplitPrewarm.prepare();
                    if (!context.mounted) {
                      unawaited(RoomSplitPrewarm.abort());
                      return;
                    }
                    context.push(
                      '/player/_?roomCode=${Uri.encodeComponent(result)}&isHost=false&name=${Uri.encodeComponent(name)}',
                    );
                  },
                  // 705：扫码/相册钮换自绘 room_scan（平台条件图标保留作
                  // Material 兜底）。
                  icon: TintableIcon(
                    ComponentIcons.roomScan,
                    size: 18,
                    fallback: defaultTargetPlatform == TargetPlatform.windows ||
                            GalleryPicker.isOhos
                        ? Icons.image_outlined
                        : Icons.qr_code_scanner,
                  ),
                  label: Text(
                    defaultTargetPlatform == TargetPlatform.windows ||
                            GalleryPicker.isOhos
                        ? '从相册选图'
                        : '扫码加入',
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final code = codeController.text.trim();
              final name = nameController.text.trim();
              if (code.isNotEmpty && name.isNotEmpty) {
                Navigator.pop(dialogContext);
                final roomData = RoomCode.decode(code);
                if (roomData == null) {
                  showAppToast(context, '房间码无效');
                  return;
                }
                // 649：原生播放器已开着 → 只聚焦窗口，不重复 push。
                if (ref.read(nativePlayerActiveProvider)) {
                  unawaited(MpvSessionPlatform.focusHostWindow());
                  return;
                }
                context.push(
                  '/player/_?roomCode=${Uri.encodeComponent(code)}&isHost=false&name=${Uri.encodeComponent(name)}',
                );
              }
            },
            child: const Text('加入'),
          ),
        ],
      ),
    );
  }

  /// Windows / 鸿蒙无相机扫码实现：打开相册选图，本地解码二维码。
  ///
  /// 631：鸿蒙此前被硬编码拦截（「鸿蒙暂不支持相册选图」），但底层能力
  /// 其实齐备——`QrImageDecoder` 是**纯 Dart**（image + zxing2，零平台
  /// 依赖），`file_picker_ohos` 提供鸿蒙原生相册选择并返回真实文件路径。
  /// 故与 Windows 走同一条路。
  static Future<String?> _pickRoomCodeFromImage(BuildContext context) async {
    try {
      final picked = await GalleryPicker.pickImage();
      if (picked == null) return null;
      final code = await Isolate.run(
        () => QrImageDecoder.decodeFile(picked.path),
      );
      if (code == null && context.mounted) {
        showAppToast(context, '图片中未找到有效房间码');
      }
      return code;
    } catch (_) {
      if (context.mounted) showAppToast(context, '图片解析失败');
      return null;
    }
  }

  /// 创建房间流程面板（N28 公共入口：②款导航「开房」子滴直调）。
  static Future<void> showCreateRoom(BuildContext context, WidgetRef ref) async {
    final agoraConfig = ref.read(agoraConfigProvider);
    if (agoraConfig == null || !agoraConfig.isConfigured) {
      if (context.mounted) {
        showAppToast(context, '请先在「声网配置」页填写 App ID 和 App Certificate');
      }
      return;
    }

    final tokenCount = await _showTokenCountDialog(context, ref);
    if (tokenCount == null) return;

    final channel = RoomCode.generateChannelId();
    final roomCode = RoomCode.encode(
      appId: agoraConfig.appId,
      appCertificate: agoraConfig.appCertificate,
      channel: channel,
      tokenCount: tokenCount,
    );

    if (context.mounted) {
      // 649：原生播放器已开着 → 只聚焦窗口，不重复 push。
      if (ref.read(nativePlayerActiveProvider)) {
        await MpvSessionPlatform.focusHostWindow();
        return;
      }
      // 808：**进房前预摆位**——窗口几何/样式在 push 之前完成，房间页
      // 首帧即最终几何（失败静默，进房后走原有摆位链路）。
      await RoomSplitPrewarm.prepare();
      if (!context.mounted) {
        unawaited(RoomSplitPrewarm.abort());
        return;
      }
      context.push(
        '/player/_?roomCode=${Uri.encodeComponent(roomCode)}&isHost=true',
      );
    }
  }

  static Future<int?> _showTokenCountDialog(BuildContext context, WidgetRef ref) {
    final controller = TextEditingController(text: '2');
    final tvMode = ref.read(settingsProvider.select((s) => s.tvMode));
    return showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('开房间'),
        content: tvExcludeEditable(
          tvMode: tvMode,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('房间最大人数', style: TextStyle(fontSize: 14)),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                autofocus: !tvMode,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final n = int.tryParse(controller.text.trim());
              if (n != null && n > 0 && n <= 100) {
                Navigator.pop(ctx, n);
              }
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }
}
