import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/models/emby_server_config.dart';
import 'package:himi_syncwatch/providers/emby_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/providers/trakt_provider.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';
import 'package:himi_syncwatch/widgets/app_toast.dart';
import 'package:himi_syncwatch/widgets/trakt/trakt_sync_status_panel.dart';
import 'package:himi_syncwatch/widgets/tv/tv_confirm_dialog.dart';
import 'package:url_launcher/url_launcher.dart';

class TraktSettingsScreen extends ConsumerStatefulWidget {
  const TraktSettingsScreen({super.key});

  @override
  ConsumerState<TraktSettingsScreen> createState() =>
      _TraktSettingsScreenState();
}

class _TraktSettingsScreenState extends ConsumerState<TraktSettingsScreen> {
  Timer? _deviceTimer;

  @override
  void dispose() {
    _deviceTimer?.cancel();
    super.dispose();
  }

  void _stopDeviceTimer() {
    _deviceTimer?.cancel();
    _deviceTimer = null;
  }

  Future<void> _browserLogin() async {
    if (ref.read(traktProvider).connecting) return;
    final notifier = ref.read(traktProvider.notifier);
    final uri = await notifier.beginPkce();
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!mounted) return;
    if (!ok) {
      showAppToast(context, '无法打开浏览器');
    }
  }

  Future<void> _openQrLogin() async {
    _stopDeviceTimer();
    await ref.read(traktProvider.notifier).cancelDeviceFlow();
    if (!mounted) return;
    await context.push<void>('/settings/general/trakt/qr');
  }

  Future<void> _deviceLogin() async {
    if (ref.read(traktProvider).connecting) return;
    _stopDeviceTimer();
    final notifier = ref.read(traktProvider.notifier);
    final code = await notifier.startDeviceFlow();
    if (!mounted || code == null) return;
    final interval = Duration(seconds: code.interval <= 0 ? 5 : code.interval);
    _deviceTimer = Timer.periodic(interval, (_) {
      if (!mounted) return;
      final current = ref.read(traktProvider).deviceCode;
      if (current == null) {
        _stopDeviceTimer();
        return;
      }
      unawaited(notifier.pollDeviceFlow());
    });
  }

  Future<void> _openVerification(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!mounted || ok) return;
    showAppToast(context, '无法打开浏览器');
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    showAppToast(context, '设备码已复制');
  }

  Future<void> _disconnect() async {
    final confirmed = await showTvConfirmDialog(
      context: context,
      title: '断开 Trakt？',
      message: '将撤销本机授权并清除本机 Trakt 登录凭据，不影响 Trakt 上已有的观看记录。',
      confirmLabel: '断开',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await ref.read(traktProvider.notifier).disconnect();
    if (!mounted) return;
    showAppToast(context, '已断开 Trakt');
  }

  List<EmbyServerConfig> _servers() {
    final map = <String, EmbyServerConfig>{};
    final current = ref.watch(embyConfigProvider);
    if (current != null) map[current.id] = current;
    for (final server in ref.watch(embyServerListProvider)) {
      map[server.id] = server;
    }
    return map.values.where((e) => e.isAuthenticated).toList();
  }

  void _setServerEnabled(String id, bool enabled) {
    final settings = ref.read(settingsProvider);
    final disabled = settings.traktDisabledServerIdSet;
    if (enabled) {
      disabled.remove(id);
    } else {
      disabled.add(id);
    }
    ref.read(settingsProvider.notifier).update(
          traktDisabledServerIds: disabled.join(','),
        );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<TraktAppState>(traktProvider, (previous, next) {
      if (next.error != null && next.error != previous?.error) {
        showAppToast(context, next.error!);
      }
      if (previous?.deviceCode != null && next.deviceCode == null) {
        _stopDeviceTimer();
      }
    });

    final trakt = ref.watch(traktProvider);
    final settings = ref.watch(settingsProvider);
    final servers = _servers();
    final sync = trakt.syncState;

    return SettingsSubPage(
      pageKey: const ValueKey('traktSettingsPage'),
      title: 'Trakt 同步',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Text(
            '以 Trakt 为中转，在多个媒体服务器之间同步电影与单集的已看状态和播放进度。'
            '已看取并集；全部未看时才取最长进度。自动同步在应用启动或回到前台时执行，'
            '间隔可在下方设置。',
            style: TextStyle(
              fontSize: 12,
              color: HimiText.t54(context),
              height: 1.5,
            ),
          ),
        ),
        const Divider(height: 1),
        if (!trakt.configured)
          const SettingsRow(
            icon: Icons.warning_amber_outlined,
            iconColor: Colors.orangeAccent,
            title: '当前构建未配置 Trakt Client ID',
            subtitle: '请使用注入了 TRAKT_CLIENT_ID 的正式构建',
          ),
        if (!trakt.connected) ...[
          if (settings.tvMode && trakt.configured) ...[
            settingsNavRow(
              key: const ValueKey('traktQrLogin'),
              context: context,
              tvMode: settings.tvMode,
              icon: Icons.qr_code_outlined,
              title: '扫码配置',
              subtitle: '手机扫码后输入设备码，电视端自动完成 Trakt 授权',
              onTap: _openQrLogin,
            ),
            const Divider(height: 1),
          ],
          if ((Platform.isAndroid || Platform.isIOS) && !settings.tvMode)
            settingsNavRow(
              key: const ValueKey('traktBrowserLogin'),
              context: context,
              tvMode: settings.tvMode,
              icon: Icons.open_in_browser_outlined,
              title: '浏览器登录',
              subtitle: '使用 Trakt 安全授权页，PKCE 校验后返回 HIMI',
              enabled: trakt.configured && !trakt.connecting,
              onTap: _browserLogin,
            ),
          if ((Platform.isAndroid || Platform.isIOS) && !settings.tvMode)
            const Divider(height: 1),
          settingsNavRow(
            key: const ValueKey('traktDeviceLogin'),
            context: context,
            tvMode: settings.tvMode,
            icon: Icons.tv_outlined,
            title: '设备码登录',
            subtitle: 'TV / Windows 推荐：在任意设备输入短码完成授权',
            enabled: trakt.configured && !trakt.connecting,
            onTap: _deviceLogin,
          ),
          if (trakt.connecting) ...[
            const Divider(height: 1),
            const SettingsRow(
              icon: Icons.sync_outlined,
              title: '正在连接 Trakt…',
              trailing: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ],
          if (trakt.deviceCode != null) ...[
            const Divider(height: 1),
            SettingsRow(
              icon: Icons.pin_outlined,
              title: '在浏览器中输入设备码',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    trakt.deviceCode!.userCode,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 4,
                      color: HimiText.primary(context),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy, size: 20),
                    onPressed: () => _copyCode(trakt.deviceCode!.userCode),
                  ),
                ],
              ),
            ),
            settingsNavRow(
              context: context,
              tvMode: settings.tvMode,
              icon: Icons.open_in_browser_outlined,
              title: '打开授权页面',
              subtitle: trakt.deviceCode!.verificationUrl,
              onTap: () =>
                  _openVerification(trakt.deviceCode!.verificationUrl),
            ),
            settingsNavRow(
              context: context,
              tvMode: settings.tvMode,
              icon: Icons.close_outlined,
              iconColor: Colors.red.shade300,
              title: '取消设备授权',
              trailing: Icon(
                Icons.chevron_right,
                size: 18,
                color: Colors.red.shade300,
              ),
              onTap: () =>
                  ref.read(traktProvider.notifier).cancelDeviceFlow(),
            ),
          ],
          if (!trakt.connecting && trakt.deviceCode == null)
            Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: Text(
                '提示：Trakt 免费账号同时只能连接一个第三方客户端。'
                '如授权后无法同步，请先在 Trakt 设置中断开其他客户端。',
                style: TextStyle(
                  fontSize: 11,
                  color: HimiText.t38(context),
                  height: 1.5,
                ),
              ),
            ),
        ],
        if (trakt.connected) ...[
          SettingsRow(
            icon: Icons.account_circle_outlined,
            title: trakt.account == null
                ? 'Trakt 已连接'
                : '@${trakt.account!.username}',
            subtitle: trakt.account?.name.isNotEmpty == true
                ? trakt.account!.name
                : 'Trakt 账号',
          ),
          const Divider(height: 1),
          TraktSyncStatusPanel(
            syncState: sync,
            live: trakt.liveSync,
            syncing: trakt.syncing,
            onSync: () => ref.read(traktProvider.notifier).syncNow(),
          ),
          const Divider(height: 1),
          settingsSwitchRow(
            tvMode: settings.tvMode,
            icon: Icons.sync_outlined,
            title: '自动同步',
            subtitle: '启动或回到前台时，按设定间隔自动执行',
            value: settings.traktAutoSync,
            onChanged: (value) => ref.read(settingsProvider.notifier).update(
                  traktAutoSync: value,
                ),
          ),
          if (settings.traktAutoSync) ...[
            const Divider(height: 1),
            settingOptionTile(
              context: context,
              tvMode: settings.tvMode,
              icon: Icons.schedule_outlined,
              title: '自动同步间隔',
              subtitle: '10–60 分钟，步进 10 分钟',
              labels: const {
                '10': '10 分钟',
                '20': '20 分钟',
                '30': '30 分钟',
                '40': '40 分钟',
                '50': '50 分钟',
                '60': '60 分钟',
              },
              value: '${settings.traktSyncIntervalMinutes}',
              onSelected: (value) => ref.read(settingsProvider.notifier).update(
                    traktSyncIntervalMinutes: int.parse(value),
                  ),
            ),
          ],
          const Divider(height: 1),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text(
              '参与的服务器',
              style: TextStyle(fontSize: 12, color: HimiText.t54(context)),
            ),
          ),
          if (servers.isEmpty)
            const SettingsRow(
              icon: Icons.dns_outlined,
              title: '暂无已认证服务器',
              subtitle: '请先在服务器页登录 Emby',
            )
          else
            for (final server in servers) ...[
              settingsSwitchRow(
                key: ValueKey('traktServer_${server.id}'),
                tvMode: settings.tvMode,
                icon: Icons.dns_outlined,
                title: server.serverName,
                subtitle: server.effectiveUrl,
                value: settings.isTraktServerEnabled(server.id),
                onChanged: (value) => _setServerEnabled(server.id, value),
              ),
              const Divider(height: 1),
            ],
          settingsNavRow(
            key: const ValueKey('traktDisconnect'),
            context: context,
            tvMode: settings.tvMode,
            icon: Icons.logout_outlined,
            iconColor: Colors.red.shade300,
            title: '断开 Trakt',
            trailing: Icon(
              Icons.chevron_right,
              size: 18,
              color: Colors.red.shade300,
            ),
            onTap: _disconnect,
          ),
        ],
      ],
    );
  }
}
