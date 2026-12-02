import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:himi_syncwatch/providers/ai_caption_provider.dart';
import 'package:himi_syncwatch/providers/settings_provider.dart';
import 'package:himi_syncwatch/screens/settings/settings_common.dart';
import 'package:himi_syncwatch/services/ai_caption/ai_caption_settings.dart';
import 'package:himi_syncwatch/services/ai_caption/ai_translator.dart';
import 'package:himi_syncwatch/widgets/app_toast.dart';

/// 700：AI 翻译字幕设置页——翻译接口（BYOK 多配置 + 测试连接）、
/// 目标语言（预设 + 自填）、视频原声语言。
///
/// - 默认预填 **B 站 Index 免费接口**（Key 留空 + 必填 User-Agent 头，
///   零门槛体验）；BYOK 是 OpenAI 兼容接口多配置。
/// - 目标语言是**纯提示词字段**：自填语言（粤语/繁体中文/法语…）零成本
///   生效，无语言包依赖。
/// - 总开关在播放器字幕面板（「AI 实时翻译」行）；本页管接口与语言。
class AiCaptionSettingsScreen extends ConsumerStatefulWidget {
  const AiCaptionSettingsScreen({super.key});

  @override
  ConsumerState<AiCaptionSettingsScreen> createState() =>
      _AiCaptionSettingsScreenState();
}

class _AiCaptionSettingsScreenState
    extends ConsumerState<AiCaptionSettingsScreen> {
  bool _testing = false;

  Future<void> _testConnection() async {
    if (_testing) return;
    setState(() => _testing = true);
    try {
      final s = ref.read(aiCaptionProvider);
      final t = AiTranslator(s);
      await t.testConnection();
      t.dispose();
      if (!mounted) return;
      showAppToast(context, '连接成功');
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, '连接失败：$e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _editProfile({AiTranslationProfile? existing}) async {
    final saved = await showDialog<AiTranslationProfile>(
      context: context,
      builder: (_) => _ProfileEditorDialog(existing: existing),
    );
    if (saved == null) return;
    final s = ref.read(aiCaptionProvider);
    final profiles = [...s.profiles];
    final idx = profiles.indexWhere((p) => p.id == saved.id);
    if (idx >= 0) {
      profiles[idx] = saved;
    } else {
      profiles.add(saved);
    }
    await ref.read(aiCaptionProvider.notifier).save(s.copyWith(
          profiles: profiles,
          // 新增的配置直接切为当前。
          activeProfileId: idx >= 0 ? s.activeProfileId : saved.id,
        ));
    if (mounted) showAppToast(context, '已保存翻译接口配置');
  }

  Future<void> _deleteProfile(AiTranslationProfile p) async {
    final s = ref.read(aiCaptionProvider);
    final profiles = [...s.profiles]..removeWhere((e) => e.id == p.id);
    final activeId = s.activeProfileId == p.id
        ? (profiles.isNotEmpty ? profiles.first.id : null)
        : s.activeProfileId;
    await ref
        .read(aiCaptionProvider.notifier)
        .save(s.copyWith(profiles: profiles, activeProfileId: activeId));
    if (mounted) showAppToast(context, '已删除「${p.name}」');
  }

  Future<void> _pickCustomLanguage() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('自填目标语言'),
        content: TextField(
          key: const ValueKey('aiTargetLangCustomField'),
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '如：粤语 / 繁体中文 / 法语',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) return;
    await ref.read(aiCaptionProvider.notifier).save(
          ref
              .read(aiCaptionProvider)
              .copyWith(targetLang: AiTargetLanguage.custom(name)),
        );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(aiCaptionProvider);
    final tvMode = ref.watch(settingsProvider.select((v) => v.tvMode));
    final active = s.activeProfile;

    return SettingsSubPage(
      pageKey: const ValueKey('aiCaptionSettingsPage'),
      title: 'AI 翻译字幕',
      children: [
        SettingsGroupCard(
          title: '翻译目标',
          children: [
            settingOptionTile(
              context: context,
              tvMode: tvMode,
              title: '视频原声语言',
              subtitle: '翻译与听译的源语言（一期支持日语/英语）',
              labels: const {'ja': '日语', 'en': '英语'},
              value: s.sourceLang,
              onSelected: (v) =>
                  ref.read(aiCaptionProvider.notifier).save(s.copyWith(
                        sourceLang: v,
                        targetLang: v == s.effectiveTarget.label
                            ? null
                            : s.targetLang,
                      )),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('目标语言', style: TextStyle(fontSize: 14)),
                  const SizedBox(height: 8),
                  Wrap(
                    key: const ValueKey('aiTargetLangWrap'),
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final lang in {
                        ...AiTargetLanguage.presets,
                        if (s.effectiveTarget.isCustom) s.effectiveTarget,
                      })
                        ChoiceChip(
                          key: ValueKey('aiTargetLang_${lang.label}'),
                          label: Text(lang.label),
                          selected: lang == s.effectiveTarget,
                          onSelected: (_) => ref
                              .read(aiCaptionProvider.notifier)
                              .save(s.copyWith(targetLang: lang)),
                        ),
                      ActionChip(
                        key: const ValueKey('aiTargetLangCustom'),
                        label: const Text('自填…'),
                        onPressed: _pickCustomLanguage,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '自填语言是纯提示词字段：粤语/繁体中文/法语等任意语言零成本生效',
                    style: TextStyle(
                        fontSize: 12, color: Colors.white.withValues(alpha: .54)),
                  ),
                ],
              ),
            ),
          ],
        ),
        SettingsGroupCard(
          title: '翻译接口',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                'OpenAI 兼容接口（/chat/completions）。默认 B 站 Index 免费接口'
                '（无服务保障，可能限流/停用）；也可以填任意自备 Key 的服务。',
                style: TextStyle(
                    fontSize: 12, color: Colors.white.withValues(alpha: .54)),
              ),
            ),
            for (final p in s.profiles)
              settingsTvWrapRow(
                tvMode: tvMode,
                onTap: () => ref
                    .read(aiCaptionProvider.notifier)
                    .save(s.copyWith(activeProfileId: p.id)),
                child: ListTile(
                  key: ValueKey('aiProfile_${p.id}'),
                  leading: Icon(
                    p.id == active?.id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(p.name.isEmpty ? p.baseUrl : p.name),
                  subtitle: Text(
                    '${p.model.isEmpty ? '（未填模型）' : p.model}'
                    '${p.apiKey.isEmpty ? ' · 无 Key' : ' · 已填 Key'}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: ValueKey('aiProfileEdit_${p.id}'),
                        icon: const Icon(Icons.edit, size: 18),
                        tooltip: '编辑',
                        onPressed: () => _editProfile(existing: p),
                      ),
                      if (s.profiles.length > 1)
                        IconButton(
                          key: ValueKey('aiProfileDelete_${p.id}'),
                          icon: const Icon(Icons.delete_outline, size: 18),
                          tooltip: '删除',
                          onPressed: () => _deleteProfile(p),
                        ),
                    ],
                  ),
                  onTap: () => ref
                      .read(aiCaptionProvider.notifier)
                      .save(s.copyWith(activeProfileId: p.id)),
                ),
              ),
            settingsTvWrapRow(
              tvMode: tvMode,
              onTap: () => _editProfile(),
              child: ListTile(
                key: const ValueKey('aiProfileAdd'),
                leading: const Icon(Icons.add),
                title: const Text('添加翻译接口'),
                onTap: () => _editProfile(),
              ),
            ),
            settingsTvWrapRow(
              tvMode: tvMode,
              onTap: _testConnection,
              child: ListTile(
                key: const ValueKey('aiProfileTest'),
                leading: _testing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_tethering),
                title: const Text('测试连接'),
                subtitle: Text(active == null
                    ? '先添加并选中一个翻译接口'
                    : '用「${active.name.isEmpty ? active.baseUrl : active.name}」发一条测试翻译'),
                onTap: _testing ? null : _testConnection,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 翻译接口编辑弹窗（名称/服务地址/模型/API Key/自定义请求头/思考模式）。
///
/// 自定义请求头每行一对「名称: 值」（B 站 Index 的 User-Agent 在此填写）。
class _ProfileEditorDialog extends StatefulWidget {
  const _ProfileEditorDialog({this.existing});

  final AiTranslationProfile? existing;

  @override
  State<_ProfileEditorDialog> createState() => _ProfileEditorDialogState();
}

class _ProfileEditorDialogState extends State<_ProfileEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _baseUrl;
  late final TextEditingController _model;
  late final TextEditingController _apiKey;
  late final TextEditingController _headers;
  late bool _reasoningDisabled;
  bool _obscureKey = true;

  @override
  void initState() {
    super.initState();
    final p = widget.existing;
    _name = TextEditingController(text: p?.name ?? '');
    _baseUrl = TextEditingController(text: p?.baseUrl ?? '');
    _model = TextEditingController(text: p?.model ?? '');
    _apiKey = TextEditingController(text: p?.apiKey ?? '');
    _headers = TextEditingController(
      text: (p?.headers ?? const {})
          .entries
          .map((e) => '${e.key}: ${e.value}')
          .join('\n'),
    );
    _reasoningDisabled = p?.reasoningDisabled ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _baseUrl.dispose();
    _model.dispose();
    _apiKey.dispose();
    _headers.dispose();
    super.dispose();
  }

  void _submit() {
    final baseUrl = _baseUrl.text.trim();
    final model = _model.text.trim();
    if (baseUrl.isEmpty || model.isEmpty) {
      showAppToast(context, '服务地址与模型 ID 不能为空');
      return;
    }
    final headers = <String, String>{};
    for (final line in _headers.text.split('\n')) {
      final t = line.trim();
      if (t.isEmpty) continue;
      final i = t.indexOf(RegExp(r'[:=]'));
      if (i <= 0) continue;
      final k = t.substring(0, i).trim();
      final v = t.substring(i + 1).trim();
      // 保留头（Authorization/Content-Type 等）由客户端管理，忽略覆盖。
      if (k.isEmpty || v.isEmpty) continue;
      if (const {
        'Authorization',
        'Content-Type',
        'Host',
        'Content-Length',
      }.contains(k)) {
        continue;
      }
      headers[k] = v;
    }
    Navigator.of(context).pop(AiTranslationProfile(
      id: widget.existing?.id ?? AiTranslationProfile.newId(),
      name: _name.text.trim(),
      baseUrl: baseUrl,
      model: model,
      apiKey: _apiKey.text.trim(),
      reasoningDisabled: _reasoningDisabled,
      headers: headers,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '添加翻译接口' : '编辑翻译接口'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('aiProfileNameField'),
                controller: _name,
                decoration: const InputDecoration(labelText: '名称（可留空）'),
              ),
              TextField(
                key: const ValueKey('aiProfileBaseUrlField'),
                controller: _baseUrl,
                decoration: const InputDecoration(
                  labelText: '服务地址',
                  hintText: 'https://index-translate.bilibili.com/v1',
                ),
              ),
              TextField(
                key: const ValueKey('aiProfileModelField'),
                controller: _model,
                decoration: const InputDecoration(
                  labelText: '模型 ID',
                  hintText: 'Index-Translate-35B-A3B',
                ),
              ),
              TextField(
                key: const ValueKey('aiProfileKeyField'),
                controller: _apiKey,
                obscureText: _obscureKey,
                decoration: InputDecoration(
                  labelText: 'API Key（B 站 Index 留空）',
                  suffixIcon: IconButton(
                    icon: Icon(
                        _obscureKey ? Icons.visibility : Icons.visibility_off),
                    onPressed: () => setState(() => _obscureKey = !_obscureKey),
                  ),
                ),
              ),
              TextField(
                key: const ValueKey('aiProfileHeadersField'),
                controller: _headers,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '自定义请求头（每行一对「名称: 值」）',
                  hintText: 'User-Agent: Index-Translate-Client/1.0',
                ),
              ),
              SwitchListTile(
                key: const ValueKey('aiProfileReasoningSwitch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('关闭思考模式'),
                subtitle: const Text('推理模型出译文更快（reasoning_effort=none）'),
                value: _reasoningDisabled,
                onChanged: (v) => setState(() => _reasoningDisabled = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          key: const ValueKey('aiProfileSave'),
          onPressed: _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
