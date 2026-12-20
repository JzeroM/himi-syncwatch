import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/server_avatar_provider.dart';
import 'package:himi_syncwatch/services/emby_error.dart';
import 'package:himi_syncwatch/services/emby_service.dart';
import 'package:himi_syncwatch/services/fntv/fntv_client.dart';
import 'package:himi_syncwatch/services/local_avatar_store.dart';
import 'package:himi_syncwatch/services/server_route_service.dart';
import 'package:himi_syncwatch/utils/gallery_picker.dart';
import 'package:himi_syncwatch/widgets/app_toast.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/server_card.dart';
import 'package:himi_syncwatch/widgets/sheet_bottom_safe_area.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;
import 'package:himi_syncwatch/core/himi_colors.dart';
import '../core/ui_tokens.dart';

/// 打开「服务设置」底部面板（重新登录 / 修改密码 / 上传头像 / STRM 直链播放）。
/// 703e M2：液态玻璃弹层 + 档位吸附（[anchorRect] 传触发钮矩形可液态变形弹出）。
Future<void> showServiceSettingsSheet(
  BuildContext context,
  EmbyServerConfig server, {
  Rect? anchorRect,
}) {
  return lg.GlassModalSheet.show<void>(
    context: context,
    morphFromRect: anchorRect,
    // 内容高（服务设置项多）→ 初始 full 态；下拖吸附 half/peek 不变。
    initialState: lg.GlassSheetState.full,
    // GlassModalSheet 不带 Material 祖先（Switch 等 Material 组件需要）。
    builder: (_) => Material(
      type: MaterialType.transparency,
      child: _ServiceSettingsSheet(server: server),
    ),
  );
}

class _ServiceSettingsSheet extends ConsumerStatefulWidget {
  const _ServiceSettingsSheet({required this.server});

  final EmbyServerConfig server;

  @override
  ConsumerState<_ServiceSettingsSheet> createState() =>
      _ServiceSettingsSheetState();
}

class _ServiceSettingsSheetState extends ConsumerState<_ServiceSettingsSheet> {
  late bool _strmDirectPlay = widget.server.strmDirectPlay;

  /// 824：多线程加速（本地多段代理），默认关。
  late bool _multiConnEnabled = widget.server.multiConnEnabled;
  late int _multiConnBlockMb = widget.server.multiConnBlockMb;

  /// 始终取列表中的最新配置（重新登录/修改密码后会更新），保证头像与用户名刷新。
  EmbyServerConfig get _server {
    final list = ref.read(embyServerListProvider);
    for (final s in list) {
      if (s.id == widget.server.id) return s;
    }
    return widget.server;
  }

  EmbyService get _service => ref.read(embyServiceForProvider(_server.id));

  /// 751 P5：飞牛影视无改密接口（fntv-electron 官方客户端同样没有），
  /// 头像本地保存；重新登录走 fn 登录端点。
  bool get _isFnos => _server.serverType == ServerTypes.fnos;

  Future<void> _relogin() async {
    final input = await _promptRelogin();
    if (input == null || !mounted) return;
    try {
      late final EmbyServerConfig updated;
      if (_isFnos) {
        // 飞牛：POST /v/api/v1/login 换新 token（账号密码即入参）。
        final client = FnTvClient(
          baseUrl: _server.effectiveUrl,
          username: input.username,
          password: input.password,
          userAgent: _server.userAgent,
        );
        final String token;
        try {
          token = await client.login();
        } finally {
          client.dispose();
        }
        updated = _server.copyWith(
          username: input.username,
          password: input.password,
          accessToken: token,
          userId: (_server.userId != null && _server.userId!.isNotEmpty)
              ? _server.userId
              : input.username,
        );
      } else {
        final authResult = await ref.read(embyAuthClientProvider).authenticate(
              serverUrl: _server.effectiveUrl,
              username: input.username,
              password: input.password,
              deviceId: _server.id,
              // 699：每服务器自定义 UA（网关 UA 白名单拦截场景）。
              userAgent: _server.userAgent,
            );
        final user = authResult['User'] as Map?;
        final userId = user?['Id'] as String? ?? '';
        final accessToken = authResult['AccessToken'] as String? ?? '';
        if (userId.isEmpty || accessToken.isEmpty) {
          throw Exception('服务端返回数据异常');
        }
        updated = _server.copyWith(
          username: input.username,
          accessToken: accessToken,
          userId: userId,
          serverId: authResult['ServerId'] as String? ?? _server.serverId,
        );
      }
      ref.read(embyServerListProvider.notifier).updateServer(updated);
      if (ref.read(embyConfigProvider)?.id == updated.id) {
        ref.read(embyConfigProvider.notifier).setConfig(updated);
      }
      await ref.read(embyAuthServiceProvider).saveSession(
            serverId: updated.serverId,
            serverUrl: updated.serverUrl,
            serverName: updated.serverName,
            userId: updated.userId ?? '',
            username: updated.username,
            accessToken: updated.accessToken ?? '',
            id: updated.id,
            routes: updated.routes.map((r) => r.toJson()).toList(),
            activeRouteUrl: updated.activeRouteUrl,
            autoFailover: updated.autoFailover,
            strmDirectPlay: updated.strmDirectPlay,
            // 751：类型/密码/UA 一并落盘——漏传会把飞牛会话降级成 Emby。
            serverType: updated.serverType,
            password: updated.password,
            userAgent: updated.userAgent,
          );
      if (!mounted) return;
      ref.read(serverAvatarVersionProvider.notifier).bump(_server.id);
      showAppToast(context, '重新登录成功');
    } catch (e) {
      if (mounted) showAppToast(context, '重新登录失败：${friendlyEmbyError(e)}');
    }
  }

  Future<void> _changePassword() async {
    final input = await _promptPassword();
    if (input == null || !mounted) return;
    try {
      await _service.changePassword(
        currentPassword: input.current,
        newPassword: input.newPassword,
      );
      if (mounted) showAppToast(context, '密码修改成功');
    } catch (e) {
      if (mounted) showAppToast(context, '修改密码失败：${friendlyEmbyError(e)}');
    }
  }

  Future<void> _uploadAvatar() async {
    // 631：鸿蒙此前被硬编码拦截（image_picker 无鸿蒙实现），现统一走
    // GalleryPicker（鸿蒙内部用 file_picker_ohos 的原生相册选择器）。
    final picked = await GalleryPicker.pickImage(maxWidth: 512, maxHeight: 512);
    if (picked == null || !mounted) return;
    try {
      final bytes = await picked.readAsBytes();
      final isPng = picked.isPng;
      if (_isFnos) {
        // 751 P5：飞牛头像本地保存/本地显示（官方无头像上传接口）。
        await LocalAvatarStore.save(
          _server.id,
          bytes,
          ext: isPng ? 'png' : 'jpg',
        );
      } else {
        await _service.uploadUserImage(
          bytes,
          contentType: isPng ? 'image/png' : 'image/jpeg',
        );
      }
      if (!mounted) return;
      ref.read(serverAvatarVersionProvider.notifier).bump(_server.id);
      showAppToast(context, '头像已更新');
    } catch (e) {
      if (mounted) showAppToast(context, '上传头像失败：${friendlyEmbyError(e)}');
    }
  }

  Future<void> _toggleStrm(bool value) async {
    setState(() => _strmDirectPlay = value);
    try {
      await ref
          .read(serverRouteServiceProvider)
          .setStrmDirectPlay(_server, value);
    } catch (e) {
      if (!mounted) return;
      setState(() => _strmDirectPlay = !value);
      showAppToast(context, '设置失败：$e');
    }
  }

  /// 824：多线程加速开关（关 = 完全走原直连路径，零额外连接）。
  Future<void> _toggleMultiConn(bool value) async {
    setState(() => _multiConnEnabled = value);
    try {
      await ref
          .read(serverRouteServiceProvider)
          .setMultiConnection(_server, enabled: value);
    } catch (e) {
      if (!mounted) return;
      setState(() => _multiConnEnabled = !value);
      showAppToast(context, '设置失败：$e');
    }
  }

  /// 824：块大小（128 保守 / 256 提速优先）。
  Future<void> _pickBlockSize() async {
    final options = <int>[128, 256];
    final picked = await showModalBottomSheet<int>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final mb in options)
              ListTile(
                title: Text('$mb MB'),
                subtitle: Text(mb == 256
                    ? '大块更容易让 CDN 逐步爬速（默认）'
                    : '块更小，请求更分散，风控风险更低'),
                trailing: mb == _multiConnBlockMb
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(ctx, mb),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _multiConnBlockMb = picked);
    try {
      await ref
          .read(serverRouteServiceProvider)
          .setMultiConnection(_server, blockMb: picked);
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, '设置失败：$e');
    }
  }

  Future<_ReloginInput?> _promptRelogin() async {
    final userCtrl = TextEditingController(text: _server.username);
    final pwCtrl = TextEditingController();
    return showDialog<_ReloginInput>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重新登录'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: userCtrl,
              decoration: const InputDecoration(labelText: '用户名'),
            ),
            _PasswordTextField(controller: pwCtrl, label: '密码'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(
              _ReloginInput(userCtrl.text.trim(), pwCtrl.text),
            ),
            child: const Text('登录'),
          ),
        ],
      ),
    );
  }

  Future<_PasswordInput?> _promptPassword() async {
    final curCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? error;
    return showDialog<_PasswordInput>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('修改密码'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PasswordTextField(controller: curCtrl, label: '当前密码'),
              _PasswordTextField(controller: newCtrl, label: '新密码'),
              _PasswordTextField(controller: confirmCtrl, label: '确认新密码'),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error!,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                if (newCtrl.text.isEmpty) {
                  setDialogState(() => error = '新密码不能为空');
                  return;
                }
                if (newCtrl.text != confirmCtrl.text) {
                  setDialogState(() => error = '两次输入的新密码不一致');
                  return;
                }
                Navigator.of(ctx)
                    .pop(_PasswordInput(curCtrl.text, newCtrl.text));
              },
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final server = _server;
    final avatarUrl = serverAvatarUrl(
      server,
      version: ref.watch(serverAvatarVersionProvider)[server.id],
    );
    return SheetBottomSafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        // 824：内容增加后 Column 溢出（多线程加速组），改可滚动。
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            Row(
              children: [
                ServerAvatar(
                  label: server.label,
                  size: 48,
                  imageUrl: avatarUrl,
                  imageHeaders: avatarUrl == null
                      ? null
                      : {'X-Emby-Token': server.accessToken!},
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _server.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: HimiText.primary(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _server.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: HimiText.t54(context),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('serviceSettingsClose'),
                  icon: Icon(Icons.close, color: HimiText.secondary(context)),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _ActionTile(
                  key: const ValueKey('serviceRelogin'),
                  icon: Icons.login,
                  label: '重新登录',
                  onTap: _relogin,
                ),
                // 751 P5：飞牛无修改密码接口（官方客户端同样没有）→ 隐藏。
                if (!_isFnos)
                  _ActionTile(
                    key: const ValueKey('serviceChangePassword'),
                    icon: Icons.lock_outline,
                    label: '修改密码',
                    onTap: _changePassword,
                  ),
                _ActionTile(
                  key: const ValueKey('serviceUploadAvatar'),
                  icon: Icons.image_outlined,
                  label: '上传头像',
                  onTap: _uploadAvatar,
                ),
              ],
            ),
            const SizedBox(height: 16),
            GlassContainer(
              borderRadius: BorderRadius.circular(UiTokens.radiusMd),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              // 700：玻璃面白纱（卡片浮起）在 ListTile 之下——ListTile 需
              // 自带透明 Material（水花画在它自己的层上，不被白纱盖住）。
              child: Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                  key: const ValueKey('serviceStrmDirectPlay'),
                  value: _strmDirectPlay,
                  onChanged: _toggleStrm,
                  title: Text(
                    'STRM 直链播放',
                    style: TextStyle(color: HimiText.primary(context), fontSize: 15),
                  ),
                  subtitle: Text(
                    '开启后使用服务器返回的直链地址作为播放地址，服务器不兼容时可能导致无法播放。',
                    style: TextStyle(color: HimiText.t54(context), fontSize: 12),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            // 824：多线程加速（仅对限速网盘服有效；默认关 = 完全走直连）。
            GlassContainer(
              borderRadius: BorderRadius.circular(UiTokens.radiusMd),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    SwitchListTile(
                      key: const ValueKey('serviceMultiConn'),
                      value: _multiConnEnabled,
                      onChanged: _toggleMultiConn,
                      title: Text(
                        '多线程加速',
                        style: TextStyle(
                            color: HimiText.primary(context), fontSize: 15),
                      ),
                      subtitle: Text(
                        '针对限速的网盘服：后台用多条长连接分段拉流以避开单连接限速。'
                        '会占用更多连接，可能触发服务器风控；关闭则完全走直连。',
                        style: TextStyle(
                            color: HimiText.t54(context), fontSize: 12),
                      ),
                    ),
                    if (_multiConnEnabled)
                      ListTile(
                        key: const ValueKey('serviceMultiConnBlock'),
                        leading: const Icon(Icons.layers_outlined),
                        title: Text(
                          '分块大小',
                          style: TextStyle(
                              color: HimiText.primary(context), fontSize: 15),
                        ),
                        subtitle: Text(
                          '$_multiConnBlockMb MB',
                          style: TextStyle(
                              color: HimiText.t54(context), fontSize: 12),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _pickBlockSize,
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReloginInput {
  const _ReloginInput(this.username, this.password);
  final String username;
  final String password;
}

class _PasswordInput {
  const _PasswordInput(this.current, this.newPassword);
  final String current;
  final String newPassword;
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(UiTokens.radiusMd),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: HimiColors.of(context).inputFill,
                  borderRadius: BorderRadius.circular(UiTokens.radiusMd),
                ),
                child: Icon(icon, color: HimiText.secondary(context), size: 22),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                style: TextStyle(color: HimiText.primary(context), fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 695：密码输入框（小眼睛显示/隐藏切换），重新登录/修改密码共用。
/// 样式对齐 TMDB 设置的 API Key 框（visibility / visibility_off）。
class _PasswordTextField extends StatefulWidget {
  const _PasswordTextField({required this.controller, required this.label});

  final TextEditingController controller;
  final String label;

  @override
  State<_PasswordTextField> createState() => _PasswordTextFieldState();
}

class _PasswordTextFieldState extends State<_PasswordTextField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      obscureText: _obscure,
      decoration: InputDecoration(
        labelText: widget.label,
        suffixIcon: IconButton(
          icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
          onPressed: () => setState(() => _obscure = !_obscure),
        ),
      ),
    );
  }
}
