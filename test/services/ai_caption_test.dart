import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/providers/ai_caption_provider.dart';
import 'package:himi_syncwatch/services/ai_caption/ai_caption_router.dart';
import 'package:himi_syncwatch/services/player/native/native_player_command.dart';
import 'package:himi_syncwatch/services/player/native/native_player_state.dart';
import 'package:himi_syncwatch/services/ai_caption/ai_caption_settings.dart';
import 'package:himi_syncwatch/services/ai_caption/merged_subtitle_builder.dart';

void main() {
  group('① 自动路由（未选择字幕=无字幕→听译）', () {
    AiCaptionRouteInput in_({
      bool enabled = true,
      bool visible = false,
      bool hasTrack = false,
      bool isTarget = false,
    }) =>
        AiCaptionRouteInput(
          enabled: enabled,
          subtitleVisible: visible,
          hasSubtitleTrack: hasTrack,
          subtitleIsTargetLang: isTarget,
        );

    test('开关关 → 无需翻译（AI 字幕整体停）', () {
      expect(routeAiCaption(in_(enabled: false, visible: true)),
          AiCaptionMode.noTranslationNeeded);
    });

    test('字幕显示中且非目标语言 → 字幕轨翻译', () {
      expect(routeAiCaption(in_(visible: true, isTarget: false)),
          AiCaptionMode.subtitleTranslation);
    });

    test('字幕显示中即目标语言 → 无需翻译', () {
      expect(routeAiCaption(in_(visible: true, isTarget: true)),
          AiCaptionMode.noTranslationNeeded);
    });

    test('未选择字幕（有轨但没显示）= 无字幕 → 听译（用户拍板语义）', () {
      expect(routeAiCaption(in_(visible: false, hasTrack: true)),
          AiCaptionMode.asrListening);
    });

    test('无字幕轨 → 听译', () {
      expect(routeAiCaption(in_(visible: false, hasTrack: false)),
          AiCaptionMode.asrListening);
    });
  });

  group('② 配色方案（simul 同款 7 套，五色一体）', () {
    test('预设 7 套且 id 稳定（勿改名——持久化）', () {
      expect(AiCaptionPalette.presets.length, 7);
      expect(AiCaptionPalette.presets.first.id, 'ink');
      expect(AiCaptionPalette.presets.map((p) => p.id),
          containsAll(['ink', 'white', 'yellow', 'mint', 'sky', 'sakura', 'paper']));
    });

    test('未知 id 回落默认；paper 无阴影', () {
      expect(AiCaptionPalette.byId('nope').id, 'ink');
      expect(AiCaptionPalette.byId('paper').shadow, isFalse);
    });

    test('设置默认关 + 序列化往返', () {
      const s = AiCaptionSettings();
      expect(s.enabled, isFalse);
      expect(s.paletteId, 'ink');
      final back = AiCaptionSettings.decode(s.encode());
      expect(back.paletteId, 'ink');
      expect(back.enabled, isFalse);
    });
  });

  group('③ 目标语言（预设 + 自填）', () {
    test('自填语言往返（custom: 前缀语义）', () {
      const l = AiTargetLanguage.custom('粤语');
      expect(l.stored, 'custom:粤语');
      expect(AiTargetLanguage.parse('custom:粤语').label, '粤语');
      expect(AiTargetLanguage.parse('custom:粤语').isCustom, isTrue);
    });

    test('预设解析 + 空值回落中文', () {
      expect(AiTargetLanguage.parse('日语').label, '日语');
      expect(AiTargetLanguage.parse('').label, '中文');
    });
  });

  group('④ BYOK（默认 B 站 Index 免费接口）', () {
    test('无历史配置 → 预填 B 站 Index（Key 空 + UA 必填头）', () {
      final s = AiCaptionSettings.fromJson(const {});
      expect(s.profiles.length, 1);
      final p = s.activeProfile!;
      expect(p.baseUrl, contains('index-translate.bilibili.com'));
      expect(p.model, 'Index-Translate-35B-A3B');
      expect(p.apiKey, isEmpty);
      expect(p.headers['User-Agent'], 'Index-Translate-Client/1.0');
    });

    test('无 Key 免费接口也算可用（usable / translationReady）', () {
      final s = AiCaptionSettings.fromJson(const {})
          .copyWith(enabled: true);
      expect(s.activeProfile!.usable, isTrue);
      expect(s.translationReady, isTrue);
    });

    test('序列化往返含 headers', () {
      final s = AiCaptionSettings.fromJson(const {});
      final back = AiCaptionSettings.decode(s.encode());
      expect(back.activeProfile!.headers['User-Agent'],
          'Index-Translate-Client/1.0');
    });
  });

  group('⑤ 链路 A 合并字幕（译文在上、原文锚定）', () {
    const srt = '''
1
00:00:01,000 --> 00:00:04,000
こんにちは

2
00:00:05,500 --> 00:00:08,000
ありがとう
''';

    test('SRT 解析 cue 时间轴', () {
      final cues = parseSubtitleCues(srt);
      expect(cues.length, 2);
      expect(cues[0].startMs, 1000);
      expect(cues[0].endMs, 4000);
      expect(cues[0].text, 'こんにちは');
      expect(cues[1].startMs, 5500);
    });

    test('ASS 解析（Dialogue 时间轴 + 样式剥离）', () {
      const ass = '''
[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:01.50,0:00:03.00,Default,,0,0,0,,{\\\\an2}你好{\\\\r}
''';
      final cues = parseSubtitleCues(ass);
      expect(cues.length, 1);
      expect(cues[0].startMs, 1500);
      expect(cues[0].text, '你好');
    });

    test(r'合并输出：译文在上原文在下（单事件 \N 双行，底对齐锚定）', () {
      final cues = parseSubtitleCues(srt);
      final out = buildMergedAss(
        cues: cues,
        translations: const ['你好', '谢谢'],
        palette: AiCaptionPalette.presets.first,
      );
      // 单事件双行：译文行在 \N 之前（上方），原文在后（下方=锚定位）。
      // 用 raw string：ASS 字面量是反斜杠+N/反斜杠+r，普通串会把 \r 吃成回车。
      expect(out, contains(r'你好\N{\rOrig}こんにちは'));
      expect(out, contains(r'谢谢\N{\rOrig}ありがとう'));
      expect(out, contains('Dialogue: 0,0:00:01.00,0:00:04.00'));
      // 译文着色走 palette（ink 的译文色 = 白 → BBGGRR=FFFFFF）。
      expect(out, contains('\\c&HFFFFFF&'));
    });

    test('译文缺失回退原文（LLM 失败句照常显示）', () {
      final cues = parseSubtitleCues(srt);
      final out = buildMergedAss(
        cues: cues,
        translations: const [''],
        palette: AiCaptionPalette.presets.first,
      );
      expect(out, contains('こんにちは'));
      expect(out, isNot(contains('\\Nこんにちは')));
    });

    test('影院黄配色走 BBGGRR 色序（ARGB→BGR 转换钉子）', () {
      final cues = parseSubtitleCues(srt);
      final out = buildMergedAss(
        cues: cues,
        translations: const ['你好'],
        palette: AiCaptionPalette.byId('yellow'),
      );
      // 0xFFFFE066 → R=FF G=E0 B=66 → BBGGRR=66E0FF。
      expect(out, contains('\\c&H66E0FF&'));
    });
  });

  group('⑥ 落点钉子（字幕面板开关 + 设置页）', () {
    test('字幕面板有「AI 实时翻译」开关', () {
      final panel = File('lib/screens/player/widgets/subtitle_style_panel.dart')
          .readAsStringSync();
      expect(panel, contains('AI 实时翻译'));
    });

    test('翻译客户端：自定义头注入 + 空 Key 兼容', () {
      final t = File('lib/services/ai_caption/ai_translator.dart')
          .readAsStringSync();
      expect(t, contains('profile.headers'));
      expect(t, contains('profile.apiKey.isNotEmpty'));
    });

    test('设置页 + 路由 + 播放器设置入口已挂', () {
      expect(
          File('lib/screens/settings/ai_caption_settings_screen.dart')
              .existsSync(),
          isTrue);
      final router = File('lib/core/router.dart').readAsStringSync();
      expect(router, contains("'ai-caption'"));
      expect(router, contains('AiCaptionSettingsScreen'));
      final player = File('lib/screens/settings/player_settings_screen.dart')
          .readAsStringSync();
      expect(player, contains('/settings/player/ai-caption'));
      expect(player, contains('AI 翻译字幕'));
    });

    test('设置页含 BYOK 三件套（多配置/测试连接/自填语言）', () {
      final s = File('lib/screens/settings/ai_caption_settings_screen.dart')
          .readAsStringSync();
      expect(s, contains('测试连接'));
      expect(s, contains('添加翻译接口'));
      expect(s, contains('自填'));
    });

    test('原生状态 + 命令通道已挂（四壳同构基座）', () {
      final st = File('lib/services/player/native/native_player_state.dart')
          .readAsStringSync();
      expect(st, contains('aiTranslateEnabled'));
      expect(st, contains('aiCaptionPaletteId'));
      expect(st, contains('aiCaptionStatus'));
      final cmd = File('lib/services/player/native/native_player_command.dart')
          .readAsStringSync();
      expect(cmd, contains('toggleAiTranslate'));
      expect(cmd, contains('setAiCaptionPalette'));
      // 699 教训：extras → state 拷贝别漏（漏拷贝面板恒显默认值）。
      final adapter = File('lib/services/player/mpv_player_adapter.dart')
          .readAsStringSync();
      expect(adapter, contains('aiTranslateEnabled: _nativeUiExtras.aiTranslateEnabled'));
    });

    test('链路 A 运行时已串联（路由→取源→翻译→合并→装载）', () {
      final ps = File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(ps, contains('_applyAiCaption'));
      expect(ps, contains('routeAiCaption'));
      expect(ps, contains('translateBatch'));
      expect(ps, contains('buildMergedAss'));
      expect(ps, contains('_teardownAiCaption'));
      expect(ps, contains('ToggleAiTranslate'));
      expect(ps, contains('SetAiCaptionPalette'));
    });

    test('真机回归三连：路由引擎真值 / Android 面板签名 / QML 色值', () {
      final ps = File('lib/screens/player/player_screen.dart').readAsStringSync();
      // Bug B：路由取引擎真值（sid 自动选轨回填补账，防「听译引擎接入中」恒显）。
      expect(ps, contains('_syncSubtitleFromEngine'));
      expect(ps, contains("readProperty('sid')"));
      expect(ps, contains('engineSubOn'));
      // Bug D：双序号候选取源 + 静默分支补日志。
      expect(ps, contains('候选为空'));
      expect(ps, contains('无法确定 MediaSourceId'));
      // PGS 兜底（用户拍板）：图形字幕转听译。
      expect(ps, contains('_activeSubtitleIsBitmap'));
      expect(ps, contains('图形字幕'));
      // Bug A：Android 面板重建签名含 AI 三件套（漏了就点击不刷新）。
      final kt = File(
              'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/NativePlayerScreenView.kt')
          .readAsStringSync();
      expect(kt, contains('lastState.aiTranslateEnabled}|'));
      expect(kt, contains('lastState.aiCaptionPaletteId'));
      // Bug C：QML 色值用大写单例 Theme.mutedText（小写 theme 无此属性，
      // 会报 Unable to assign [undefined] to QColor）。
      final qml = File('native/windows_qt_player/src/qml/DisplayAdjustPanel.qml')
          .readAsStringSync();
      expect(qml, isNot(contains('theme.mutedText')));
      expect(qml, contains('Theme.mutedText'));
    });

    test('QML / Kotlin 壳：开关行 + 命令 + 配色表与 Dart presets 同值', () {
      final qml = File('native/windows_qt_player/src/qml/DisplayAdjustPanel.qml')
          .readAsStringSync();
      final overlay =
          File('native/windows_qt_player/src/qml/Overlay.qml').readAsStringSync();
      final kt = File(
              'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/NativePlayerScreenView.kt')
          .readAsStringSync();
      final host = File(
              'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/AndroidNativePlayerHost.kt')
          .readAsStringSync();
      // 开关行 + 命令通道
      expect(qml, contains('AI 实时翻译'));
      expect(qml, contains('aiToggle'));
      expect(qml, contains('aiPalette'));
      expect(overlay, contains('"toggleAiTranslate"'));
      expect(overlay, contains('"setAiCaptionPalette"'));
      expect(kt, contains('onToggleAiTranslate'));
      expect(kt, contains('onSetAiCaptionPalette'));
      expect(host, contains('"toggleAiTranslate"'));
      // 配色表：7 套 id 与关键色值跨语言一致（id 持久化勿改名）
      for (final pal in AiCaptionPalette.presets) {
        expect(qml, contains('"${pal.id}"'), reason: 'QML 缺 ${pal.id}');
        expect(kt, contains('"${pal.id}"'), reason: 'Kotlin 缺 ${pal.id}');
      }
      expect(qml, contains('#FF1A1A1E')); // ink 背景色
      expect(kt, contains('0xFF1A1A1E'));
    });
  });

  group('⑦ 设置持久化 Provider（secure storage 同 agora 模式）', () {
    test('全新安装预填 B 站 Index + 开关/配色持久化', () async {
      final notifier = AiCaptionSettingsNotifier(storage: _MemStorage());
      expect(notifier.snapshot.profiles.length, 1);
      expect(notifier.snapshot.enabled, isFalse);
      await notifier.setEnabled(true);
      await notifier.setPalette('yellow');
      expect(notifier.snapshot.enabled, isTrue);
      expect(notifier.snapshot.paletteId, 'yellow');
      // 落盘后重载（新实例 load）保持状态。
      final storage = _MemStorage();
      final a = AiCaptionSettingsNotifier(storage: storage);
      await a.setEnabled(true);
      final b = AiCaptionSettingsNotifier(storage: storage);
      await b.load();
      expect(b.snapshot.enabled, isTrue);
      expect(b.snapshot.paletteId, 'ink');
    });

    test('回归：无平台通道（单测）下 load/save 不冒泡 MissingPluginException', () async {
      // 真 FlutterSecureStorage（无 mock）——曾把 4 个播放器生命周期/
      // 焦点测试炸挂（initState 里的 load() 未捕获平台通道异常）。
      final n = AiCaptionSettingsNotifier();
      await n.load();
      await n.setEnabled(true);
      await n.clear();
      expect(n.snapshot.enabled, isFalse);
    });
  });

  group('⑧ 原生状态序列化（aiTranslateEnabled 往返 + 默认值）', () {
    test('fromJson/toJson 往返，未含字段回落默认', () {
      const st = NativePlayerState(
        aiTranslateEnabled: true,
        aiCaptionPaletteId: 'yellow',
        aiCaptionStatus: '字幕轨翻译 · 就绪',
      );
      final json = st.toJson();
      expect(json['aiTranslateEnabled'], isTrue);
      expect(json['aiCaptionPaletteId'], 'yellow');
      expect(json['aiCaptionStatus'], '字幕轨翻译 · 就绪');
      final back = NativePlayerState.fromJson(
          Map<Object?, Object?>.from(json));
      expect(back.aiTranslateEnabled, isTrue);
      expect(back.aiCaptionPaletteId, 'yellow');
      // 旧壳（无字段的 JSON）→ 回落默认。
      final legacy = NativePlayerState.fromJson(const {});
      expect(legacy.aiTranslateEnabled, isFalse);
      expect(legacy.aiCaptionPaletteId, 'ink');
      expect(legacy.aiCaptionStatus, isEmpty);
    });

    test('命令解析：toggleAiTranslate（带/不带 enabled）+ setAiCaptionPalette', () {
      final t1 = NativePlayerCommand.fromMap(const {'type': 'toggleAiTranslate'});
      expect(t1, isA<ToggleAiTranslate>());
      expect((t1! as ToggleAiTranslate).enabled, isNull);
      final t2 = NativePlayerCommand.fromMap(
          const {'type': 'toggleAiTranslate', 'enabled': true});
      expect((t2! as ToggleAiTranslate).enabled, isTrue);
      final p = NativePlayerCommand.fromMap(
          const {'type': 'setAiCaptionPalette', 'paletteId': 'sky'});
      expect((p! as SetAiCaptionPalette).paletteId, 'sky');
    });
  });
}

/// 内存版 FlutterSecureStorage（单测不走平台通道）。
class _MemStorage extends FlutterSecureStorage {
  final Map<String, String> _mem = {};

  @override
  Future<String?> read({String? key, IOSOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, MacOsOptions? mOptions, WindowsOptions? wOptions}) async =>
      _mem[key];

  @override
  Future<void> write({String? key, String? value, IOSOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, MacOsOptions? mOptions, WindowsOptions? wOptions}) async {
    if (key != null && value != null) _mem[key] = value;
  }

  @override
  Future<void> delete({String? key, IOSOptions? iOptions, AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, MacOsOptions? mOptions, WindowsOptions? wOptions}) async {
    _mem.remove(key);
  }
}
