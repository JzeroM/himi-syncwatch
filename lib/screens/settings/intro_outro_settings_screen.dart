import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';
import 'package:himi_syncwatch/core/himi_text.dart';

/// 片头片尾配置子页：总开关、自动跳过与操作说明。
///
/// 701：行统一走 `SettingsRow` 规格（图标 + 标题 + 短副标题 + 右控件），
/// 长说明收进行尾「ⓘ」；分组加图标 + 呼吸间距。
class IntroOutroSettingsScreen extends ConsumerWidget {
  const IntroOutroSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return SettingsSubPage(
      pageKey: const ValueKey('introOutroSettingsPage'),
      title: '片头片尾配置',
      children: [
        SettingsGroupCard(
          icon: Icons.skip_next_outlined,
          title: '跳过设置',
          children: [
            settingsSwitchRow(
              key: const ValueKey('skipIntroOutroSwitch'),
              tvMode: settings.tvMode,
              icon: Icons.skip_next_outlined,
              title: '跳过片头片尾',
              subtitle: '显示片头/片尾跳过提示，支持长按手动标记',
              value: settings.skipIntroOutroEnabled,
              onChanged: (v) => notifier.update(skipIntroOutroEnabled: v),
            ),
            settingsSwitchRow(
              key: const ValueKey('autoSkipIntroOutroSwitch'),
              tvMode: settings.tvMode,
              icon: Icons.fast_forward_outlined,
              title: '自动跳过',
              subtitle: '检测到片头/片尾后直接跳过；需同时开启跳过片头片尾',
              value: settings.autoSkipIntroOutroEnabled,
              onChanged: (v) => notifier.update(autoSkipIntroOutroEnabled: v),
            ),
            settingsSwitchRow(
              key: const ValueKey('useServerSegmentsSwitch'),
              tvMode: settings.tvMode,
              icon: Icons.dns_outlined,
              title: '读取服务器片头片尾标记',
              subtitle:
                  '使用 Emby 官方标记（需服务器支持）；手动设置始终优先。默认关闭',
              value: settings.useServerSegments,
              onChanged: (v) => notifier.update(useServerSegments: v),
            ),
          ],
        ),
        SettingsGroupCard(
          icon: Icons.menu_book_outlined,
          title: '使用说明',
          children: [
            Padding(
              key: const ValueKey('introOutroUsageSection'),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '手动设置片头片尾：手机长按视频左侧 1/3 设置片头结束点，'
                    '长按右侧 1/3 设置片尾开始点；TV 长按进度条打开标记面板来设置；'
                    'Windows 播放器在画面任意位置鼠标右击，弹出菜单把当前进度设为片头结束或片尾开始。\n'
                    '范围限制：片头结束点不能超过总时长的 10%，片尾开始点不能低于总时长的 70%。',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.6,
                      color: HimiText.t62(context),
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    '自动跳过开启后，检测到片头/片尾直接执行跳过，'
                    '不再等待手动确认。',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.6,
                      color: HimiText.t62(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
