import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/models/app_settings.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_caches.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_match_memory.dart';
import 'package:himi_syncwatch/services/danmaku/danmaku_server.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';
import 'package:himi_syncwatch/widgets/glass/glass_config.dart';
import 'package:himi_syncwatch/widgets/glass/glass_container.dart';
import 'package:himi_syncwatch/widgets/glass/glass_controls.dart';
import 'package:himi_syncwatch/widgets/tv/tv_app_bar_icon_button.dart';

/// 弹幕配置页：默认开关 / 弹幕源 / 行数 / 屏蔽 / 样式。
///
/// 速度 / 大小 / 透明度属播放页「显示调节」面板（播放中实时调），
/// 不在此页。恢复默认会把本页所有弹幕设置归位。
class DanmakuConfigScreen extends ConsumerStatefulWidget {
  const DanmakuConfigScreen({super.key});

  @override
  ConsumerState<DanmakuConfigScreen> createState() =>
      _DanmakuConfigScreenState();
}

class _DanmakuConfigScreenState extends ConsumerState<DanmakuConfigScreen> {
  late final TextEditingController _blockWords;

  /// 694 M3：已保存的弹幕绑定（匹配记忆管理列表）。
  List<DanmakuMatchEntry> _matchEntries = const [];

  @override
  void initState() {
    super.initState();
    final s = ref.read(settingsProvider);
    _blockWords = TextEditingController(text: s.danmakuBlockWords);
    _loadMatchEntries();
  }

  Future<void> _loadMatchEntries() async {
    final entries = await DanmakuCaches.matchMemory.all();
    if (mounted) setState(() => _matchEntries = entries);
  }

  @override
  void dispose() {
    _blockWords.dispose();
    super.dispose();
  }

  void _update({
    bool? danmakuDefaultOn,
    String? danmakuApiUrl,
    int? danmakuScrollRows,
    int? danmakuTopRows,
    int? danmakuBottomRows,
    bool? danmakuBlockTop,
    bool? danmakuBlockBottom,
    String? danmakuBlockWords,
    double? danmakuSpeed,
    double? danmakuFontSize,
    double? danmakuOpacity,
    String? danmakuServersJson,
    String? danmakuColorMode,
    int? danmakuCustomColor,
    double? danmakuOutlineWidth,
    int? danmakuOutlineColor,
  }) {
    ref.read(settingsProvider.notifier).update(
          danmakuDefaultOn: danmakuDefaultOn,
          danmakuApiUrl: danmakuApiUrl,
          danmakuScrollRows: danmakuScrollRows,
          danmakuTopRows: danmakuTopRows,
          danmakuBottomRows: danmakuBottomRows,
          danmakuBlockTop: danmakuBlockTop,
          danmakuBlockBottom: danmakuBlockBottom,
          danmakuBlockWords: danmakuBlockWords,
          danmakuSpeed: danmakuSpeed,
          danmakuFontSize: danmakuFontSize,
          danmakuOpacity: danmakuOpacity,
          danmakuServersJson: danmakuServersJson,
          danmakuColorMode: danmakuColorMode,
          danmakuCustomColor: danmakuCustomColor,
          danmakuOutlineWidth: danmakuOutlineWidth,
          danmakuOutlineColor: danmakuOutlineColor,
        );
  }

  /// 写回服务器列表（同时把「优先级最高且启用」同步到老字段，兼容旧逻辑）。
  void _applyServers(List<DanmakuServer> servers) {
    final reindexed = <DanmakuServer>[
      for (var i = 0; i < servers.length; i++) servers[i].copyWith(priority: i),
    ];
    final active = reindexed.where((e) => e.enabled).toList();
    _update(
      danmakuServersJson: AppSettings.encodeDanmakuServers(reindexed),
      danmakuApiUrl: active.isEmpty ? '' : active.first.baseUrl,
    );
  }

  /// 新增 / 编辑弹幕源（同一个对话框，[existing] 非空即编辑）。
  Future<void> _editServer([DanmakuServer? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final urlCtrl = TextEditingController(text: existing?.baseUrl ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? '添加弹幕源' : '编辑弹幕源'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('danmakuServerNameField'),
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: '名称'),
            ),
            TextField(
              key: const ValueKey('danmakuServerUrlField'),
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: '地址',
                hintText: 'http://192.168.1.10:9321/TOKEN',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('danmakuServerAddConfirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(existing == null ? '添加' : '保存'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      final url = urlCtrl.text.trim();
      if (url.isEmpty) return;
      final name = nameCtrl.text.trim().isEmpty ? url : nameCtrl.text.trim();
      final current = ref.read(settingsProvider).danmakuServers;
      if (existing == null) {
        _applyServers([
          ...current,
          DanmakuServer(
            id: 'srv-${DateTime.now().microsecondsSinceEpoch}',
            name: name,
            baseUrl: url,
          ),
        ]);
      } else {
        _applyServers([
          for (final srv in current)
            srv.id == existing.id
                ? srv.copyWith(name: name, baseUrl: url)
                : srv,
        ]);
      }
    }
    nameCtrl.dispose();
    urlCtrl.dispose();
  }

  void _resetDefaults() {
    _update(
      danmakuDefaultOn: true,
      danmakuApiUrl: '',
      danmakuScrollRows: 30,
      danmakuTopRows: 4,
      danmakuBottomRows: 4,
      danmakuBlockTop: false,
      danmakuBlockBottom: false,
      danmakuBlockWords: '',
      danmakuSpeed: 0.7,
      danmakuFontSize: 0.5,
      danmakuOpacity: 0.8,
      danmakuColorMode: 'color',
      danmakuCustomColor: 0xFFFFFFFF,
      danmakuOutlineWidth: 1.0,
      danmakuOutlineColor: 0xFF000000,
      danmakuServersJson: '',
    );
    _blockWords.clear();
  }

  /// 扫码配置：打开二维码页（mode=danmaku），手机提交后落库；返回时同步
  /// 本地输入框（手机端改了地址）。
  Future<void> _openQrConfig() async {
    await context.push<void>('/settings/player/danmaku/qr');
    if (!mounted) return;
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);

    return SettingsPageBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: const Text('弹幕配置'),
          backgroundColor: Colors.transparent,
          elevation: 0,
          flexibleSpace: const GlassBackdrop(),
          leading: const TvBackButton(),
        ),
        body: ListView(
          padding: EdgeInsets.only(
            top: GlassConfig.topInsetOf(context),
            bottom: GlassConfig.bottomReserveOf(context),
          ),
          children: [
            SettingsGroupCard(
              icon: Icons.subtitles_outlined,
              title: '弹幕开关',
              children: [
                settingsSwitchRow(
                  key: const ValueKey('danmakuDefaultOnSwitch'),
                  tvMode: s.tvMode,
                  icon: Icons.subtitles_outlined,
                  title: '弹幕默认打开',
                  subtitle: '进播放页自动开启；未配置 API 地址时不生效',
                  value: s.danmakuDefaultOn,
                  onChanged: (v) => _update(danmakuDefaultOn: v),
                ),
              ],
            ),
            SettingsGroupCard(
              icon: Icons.dns_outlined,
              title: '弹幕源（从上到下按优先级）',
              children: [
                // TV 无输入法：保留扫码入口（手机扫码写入第一个弹幕源）。
                if (s.tvMode)
                  settingsNavRow(
                    key: const ValueKey('danmakuQrConfigEntry'),
                    context: context,
                    tvMode: s.tvMode,
                    icon: Icons.qr_code_outlined,
                    title: '扫码添加弹幕源',
                    subtitle: '手机扫码填地址，提交后写入第一个弹幕源',
                    onTap: _openQrConfig,
                  ),
                for (var i = 0; i < s.danmakuServers.length; i++)
                  SettingsRow(
                    key: ValueKey('danmakuServer-${s.danmakuServers[i].id}'),
                    dense: true,
                    icon: Icons.dns_outlined,
                    title: s.danmakuServers[i].name,
                    subtitle: s.danmakuServers[i].baseUrl,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: s.danmakuServers[i].enabled,
                          onChanged: (v) {
                            final list = [...s.danmakuServers];
                            list[i] = list[i].copyWith(enabled: v ?? false);
                            _applyServers(list);
                          },
                        ),
                        IconButton(
                          key: ValueKey(
                              'danmakuServerEdit-${s.danmakuServers[i].id}'),
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          onPressed: () => _editServer(s.danmakuServers[i]),
                        ),
                        IconButton(
                          key: ValueKey(
                              'danmakuServerDelete-${s.danmakuServers[i].id}'),
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () {
                            final list = [...s.danmakuServers]..removeAt(i);
                            _applyServers(list);
                          },
                        ),
                      ],
                    ),
                  ),
                if (s.danmakuServers.isEmpty)
                  SettingsRow(
                    dense: true,
                    icon: Icons.dns_outlined,
                    title: '还没有弹幕源，点下面「添加弹幕源」',
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const ValueKey('danmakuServerAdd'),
                    onPressed: () => _editServer(),
                    icon: const Icon(Icons.add),
                    label: const Text('添加弹幕源'),
                  ),
                ),
              ],
            ),
            SettingsGroupCard(
              icon: Icons.view_headline_outlined,
              title: '行数（滚动按屏高自动铺满，此值为上限）',
              children: [
                _rowsSlider(
                  label: '滚动上限',
                  icon: Icons.unfold_more_outlined,
                  valueKey: 'danmakuScrollRows',
                  value: s.danmakuScrollRows,
                  onChanged: (v) => _update(danmakuScrollRows: v),
                ),
                _rowsSlider(
                  label: '顶部行数',
                  icon: Icons.vertical_align_top_outlined,
                  valueKey: 'danmakuTopRows',
                  value: s.danmakuTopRows,
                  onChanged: (v) => _update(danmakuTopRows: v),
                ),
                _rowsSlider(
                  label: '底部行数',
                  icon: Icons.vertical_align_bottom_outlined,
                  valueKey: 'danmakuBottomRows',
                  value: s.danmakuBottomRows,
                  onChanged: (v) => _update(danmakuBottomRows: v),
                ),
              ],
            ),
            SettingsGroupCard(
              icon: Icons.block_outlined,
              title: '屏蔽',
              children: [
                settingsSwitchRow(
                  key: const ValueKey('danmakuBlockTopSwitch'),
                  tvMode: s.tvMode,
                  icon: Icons.block_outlined,
                  title: '屏蔽顶部弹幕',
                  value: s.danmakuBlockTop,
                  onChanged: (v) => _update(danmakuBlockTop: v),
                ),
                settingsSwitchRow(
                  key: const ValueKey('danmakuBlockBottomSwitch'),
                  tvMode: s.tvMode,
                  icon: Icons.block_outlined,
                  title: '屏蔽底部弹幕',
                  value: s.danmakuBlockBottom,
                  onChanged: (v) => _update(danmakuBlockBottom: v),
                ),
                if (!s.tvMode)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: TextField(
                      key: const ValueKey('danmakuBlockWordsField'),
                      controller: _blockWords,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: '屏蔽关键词',
                        hintText: '剧透, 广告',
                        helperText: '英文逗号分隔，命中的弹幕整条不显示',
                      ),
                      onChanged: (v) => _update(danmakuBlockWords: v),
                    ),
                  ),
              ],
            ),
            SettingsGroupCard(
              icon: Icons.color_lens_outlined,
              title: '样式',
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: SegmentedButton<String>(
                    key: const ValueKey('danmakuColorMode'),
                    segments: const [
                      ButtonSegment(value: 'color', label: Text('源色')),
                      ButtonSegment(value: 'white', label: Text('白色')),
                      ButtonSegment(value: 'custom', label: Text('自定义')),
                    ],
                    selected: {s.danmakuColorMode},
                    onSelectionChanged: (v) =>
                        _update(danmakuColorMode: v.first),
                  ),
                ),
                if (s.danmakuColorMode == 'custom')
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final c in const [
                          0xFFFFFFFF,
                          0xFFFFD54F,
                          0xFF81C784,
                          0xFF64B5F6,
                          0xFFBA68C8,
                          0xFFFF8A65,
                          0xFF4DD0E1,
                          0xFFE57373,
                        ])
                          InkWell(
                            key: ValueKey('danmakuColor-$c'),
                            onTap: () => _update(danmakuCustomColor: c),
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: Color(c),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: s.danmakuCustomColor == c
                                      ? Theme.of(context).colorScheme.primary
                                      : HimiText.t24(context),
                                  width: s.danmakuCustomColor == c ? 3 : 1,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                // 描边宽度是小数（0~4），步进独立于行数滑杆。
                SettingsRow(
                  icon: Icons.line_weight_outlined,
                  title: '描边宽度',
                  trailing: SizedBox(
                    width: 190,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Expanded(
                          child: GlassSlider(
                            key: const ValueKey('danmakuOutlineWidthSlider'),
                            min: AppSettings.danmakuOutlineWidthMin,
                            max: AppSettings.danmakuOutlineWidthMax,
                            divisions: 8,
                            value: s.danmakuOutlineWidth.clamp(
                              AppSettings.danmakuOutlineWidthMin,
                              AppSettings.danmakuOutlineWidthMax,
                            ),
                            onChanged: (v) => _update(danmakuOutlineWidth: v),
                          ),
                        ),
                        SizedBox(
                          width: 32,
                          child: Text(
                            s.danmakuOutlineWidth.toStringAsFixed(1),
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 12,
                              color: HimiText.secondary(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            // ── 694 M3：已保存的弹幕绑定（匹配记忆管理）──
            SettingsGroupCard(
              icon: Icons.push_pin_outlined,
              title: '已保存的弹幕绑定',
              children: [
                if (_matchEntries.isEmpty)
                  SettingsRow(
                    dense: true,
                    icon: Icons.push_pin_outlined,
                    title: '暂无绑定记录（自动/手动匹配成功后自动保存）',
                  ),
                for (final entry in _matchEntries)
                  SettingsRow(
                    key: ValueKey('danmakuMatch-${entry.key}'),
                    dense: true,
                    icon: Icons.push_pin_outlined,
                    title: entry.record.animeTitle.isNotEmpty
                        ? '${entry.record.animeTitle}'
                            '${entry.record.episodeTitle.isNotEmpty ? ' · ${entry.record.episodeTitle}' : ''}'
                        : 'episodeId ${entry.record.episodeId}',
                    subtitle:
                        '${entry.record.source == DanmakuMatchSource.manual ? '手动绑定' : '自动匹配'}'
                        ' · ${DateTime.fromMillisecondsSinceEpoch(entry.record.savedAtMs).toString().substring(0, 16)}',
                    trailing: IconButton(
                      key: ValueKey('danmakuMatchDelete-${entry.key}'),
                      icon: Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: HimiText.t54(context),
                      ),
                      onPressed: () async {
                        await DanmakuCaches.matchMemory
                            .remove(itemKey: entry.key, nameKey: entry.key);
                        await _loadMatchEntries();
                      },
                    ),
                  ),
                if (_matchEntries.isNotEmpty)
                  Center(
                    child: TextButton(
                      key: const ValueKey('danmakuClearMatches'),
                      onPressed: () async {
                        await DanmakuCaches.matchMemory.clear();
                        await _loadMatchEntries();
                      },
                      child: const Text('全部清除'),
                    ),
                  ),
              ],
            ),
            Center(
              child: TextButton(
                key: const ValueKey('danmakuResetDefaults'),
                onPressed: _resetDefaults,
                child: const Text('恢复默认'),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// 整数滑杆行（行数）：统一行规格 + [GlassSlider]（标签 + 滑杆 + 随动值）。
  Widget _rowsSlider({
    required String label,
    required String valueKey,
    required int value,
    required ValueChanged<int> onChanged,
    IconData? icon,
    double? min,
    double? max,
    int? divisions,
  }) {
    final lo = min ?? AppSettings.danmakuRowsMin.toDouble();
    final hi = max ?? AppSettings.danmakuRowsMax.toDouble();
    final steps = divisions ?? (hi - lo).round();
    return SettingsRow(
      icon: icon,
      title: label,
      trailing: SizedBox(
        width: 190,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: GlassSlider(
                key: ValueKey('${valueKey}Slider'),
                min: lo,
                max: hi,
                divisions: steps == 0 ? null : steps,
                value: value.clamp(lo.round(), hi.round()).toDouble(),
                onChanged: (v) => onChanged(v.round()),
              ),
            ),
            SizedBox(
              width: 32,
              child: Text(
                '$value',
                key: ValueKey(valueKey),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12,
                  color: HimiText.secondary(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
