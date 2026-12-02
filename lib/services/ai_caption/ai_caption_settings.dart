/// 700：AI 翻译字幕设置模型（配色方案 + BYOK 翻译接口 + 目标语言）。
///
/// 设计参考 simul-subtitle（MIT）：字幕配色是「译文/原文/草稿/耗时/背景」
/// 五色一体的预设方案（id 持久化，勿改名）；目标语言支持自填（纯提示词
/// 字段，无语言包依赖）；BYOK = OpenAI 兼容接口多配置。
library;

import 'dart:convert';

/// 字幕配色方案（译文/原文/草稿/耗时/背景 五色一体）。
///
/// 色值取自 simul-subtitle 同名方案（MIT）；[zh] 译文色、[ja] 原文色、
/// [draft] 草稿色、[stats] 耗时色、[bg] 背景色、[shadow] 文字描边/阴影。
class AiCaptionPalette {
  const AiCaptionPalette(
    this.id,
    this.label,
    this.zh,
    this.ja,
    this.draft,
    this.stats,
    this.bg, {
    this.shadow = true,
  });

  final String id;
  final String label;
  final int zh;
  final int ja;
  final int draft;
  final int stats;
  final int bg;
  final bool shadow;

  /// 7 套预设（第一套为默认）。
  static const List<AiCaptionPalette> presets = [
    AiCaptionPalette('ink', '墨色', 0xFFFFFFFF, 0xCCDCDCE4, 0xFFB9B9C1,
        0xFFA5B4FC, 0xFF1A1A1E),
    AiCaptionPalette('white', '经典白', 0xFFFFFFFF, 0xCCDCD8F0, 0xFFB9B5C9,
        0xFFB4ACFA, 0xFF100E1A),
    AiCaptionPalette('yellow', '影院黄', 0xFFFFE066, 0xCCFFF3C4, 0xFFCFC48F,
        0xFFFFC94D, 0xFF000000),
    AiCaptionPalette('mint', '薄荷绿', 0xFFA7F3D0, 0xCCD1FAE5, 0xFF8CBBA6,
        0xFF6EE7B7, 0xFF0B1F1A),
    AiCaptionPalette('sky', '天空蓝', 0xFFBAE6FD, 0xCCE0F2FE, 0xFF93B4C9,
        0xFF7DD3FC, 0xFF0B1726),
    AiCaptionPalette('sakura', '樱花粉', 0xFFFBCFE8, 0xCCFCE7F3, 0xFFC9A3B8,
        0xFFF9A8D4, 0xFF24101C),
    AiCaptionPalette('paper', '白底黑字', 0xFF16151C, 0xCC3D3B48, 0xFF6E6C7A,
        0xFF5B4BD6, 0xFFFFFFFF,
        shadow: false),
  ];

  /// 按 id 取方案，未知 id 回落默认（[presets] 第一套）。
  static AiCaptionPalette byId(String? id) =>
      presets.firstWhere((p) => p.id == id, orElse: () => presets.first);
}

/// 一条 BYOK 翻译接口配置（OpenAI 兼容）。
class AiTranslationProfile {
  const AiTranslationProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.reasoningDisabled = false,
    this.headers = const {},
  });

  /// 【默认配置】B 站 Index 免费翻译接口（simul-subtitle 文档同款；
  /// 无服务保障可能限流/停用，适合零门槛体验）。
  ///
  /// API Key 留空；**必须带 User-Agent 头**（否则被公网防火墙拦截）。
  /// Index-Translate-35B-A3B 是纯翻译模型，不执行「生成术语」。
  static AiTranslationProfile bilibiliIndex(String id) =>
      AiTranslationProfile(
        id: id,
        name: 'B 站 Index（免费）',
        baseUrl: 'https://index-translate.bilibili.com/v1',
        model: 'Index-Translate-35B-A3B',
        apiKey: '',
        headers: const {'User-Agent': 'Index-Translate-Client/1.0'},
      );

  final String id;
  final String name;

  /// OpenAI 兼容 base（如 https://api.deepseek.com/v1）。
  final String baseUrl;
  final String model;
  final String apiKey;

  /// 已探测并关闭思考模式（首次连接自动探测落盘）。
  final bool reasoningDisabled;

  /// 自定义请求头（如 B 站 Index 必填 User-Agent）。
  final Map<String, String> headers;

  static String newId() =>
      'p${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  /// 配置可用（B 站 Index 这类无 Key 免费接口：Key 允许为空）。
  bool get usable => baseUrl.isNotEmpty && model.isNotEmpty;

  AiTranslationProfile copyWith({
    String? name,
    String? baseUrl,
    String? model,
    String? apiKey,
    bool? reasoningDisabled,
    Map<String, String>? headers,
  }) =>
      AiTranslationProfile(
        id: id,
        name: name ?? this.name,
        baseUrl: baseUrl ?? this.baseUrl,
        model: model ?? this.model,
        apiKey: apiKey ?? this.apiKey,
        reasoningDisabled: reasoningDisabled ?? this.reasoningDisabled,
        headers: headers ?? this.headers,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'model': model,
        'apiKey': apiKey,
        'reasoningDisabled': reasoningDisabled,
        'headers': headers,
      };

  static AiTranslationProfile? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) return null;
    final rawHeaders = json['headers'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        if (k is String && v is String) headers[k] = v;
      });
    }
    return AiTranslationProfile(
      id: id,
      name: (json['name'] ?? '') as String,
      baseUrl: (json['baseUrl'] ?? '') as String,
      model: (json['model'] ?? '') as String,
      apiKey: (json['apiKey'] ?? '') as String,
      reasoningDisabled: json['reasoningDisabled'] == true,
      headers: headers,
    );
  }
}

/// 目标语言：预设或自填（simul 同款 `custom:<name>` 语义）。
class AiTargetLanguage {
  const AiTargetLanguage.preset(this.label) : isCustom = false;

  /// 自填语言（粤语/繁体中文/法语…），翻译提示词直接用 [label]。
  const AiTargetLanguage.custom(this.label) : isCustom = true;

  final String label;
  final bool isCustom;

  static const presets = <AiTargetLanguage>[
    AiTargetLanguage.preset('中文'),
    AiTargetLanguage.preset('英语'),
    AiTargetLanguage.preset('日语'),
    AiTargetLanguage.preset('韩语'),
  ];

  /// 持久化串：预设=原串；自填=`custom:<名>`。
  String get stored => isCustom ? 'custom:$label' : label;

  static AiTargetLanguage parse(String? stored) {
    final s = (stored ?? '').trim();
    if (s.isEmpty) return presets.first;
    if (s.startsWith('custom:')) {
      final name = s.substring('custom:'.length).trim();
      return name.isEmpty
          ? presets.first
          : AiTargetLanguage.custom(name);
    }
    for (final p in presets) {
      if (p.label == s) return p;
    }
    // 旧值/未知预设按自填处理（用户自定义语言不丢）。
    return AiTargetLanguage.custom(s);
  }

  @override
  bool operator ==(Object other) =>
      other is AiTargetLanguage && other.label == label;

  @override
  int get hashCode => label.hashCode;
}

/// AI 翻译字幕整体设置（配色 + BYOK + 目标语言 + 术语表）。
class AiCaptionSettings {
  const AiCaptionSettings({
    this.enabled = false,
    this.paletteId = 'ink',
    this.sourceLang = 'ja',
    this.targetLang,
    this.profiles = const [],
    this.activeProfileId,
    // 注：默认构造不塞 profiles（jsonDecode 首存时预填）；
    this.terms = const [],
    this.bgAlpha = 0.72,
  });

  /// 「AI 实时翻译」总开关（字幕面板行；默认关）。
  final bool enabled;

  /// 字幕配色方案 id（[AiCaptionPalette.presets]）。
  final String paletteId;

  /// 视频原声语言：ja / en（翻译提示词用；ASR 侧同一语义）。
  final String sourceLang;

  /// 目标语言（null=默认「中文」）。
  final AiTargetLanguage? targetLang;

  /// BYOK 多配置。
  final List<AiTranslationProfile> profiles;

  /// 当前生效配置 id（null=用第一条）。
  final String? activeProfileId;

  /// 术语表：原文 → 译文（固定译名，逐句注入提示词）。
  final List<AiCaptionTerm> terms;

  /// 背景浓淡 0..1（翻译行/听译字幕背景）。
  final double bgAlpha;

  AiTargetLanguage get effectiveTarget =>
      targetLang ?? AiTargetLanguage.presets.first;

  AiTranslationProfile? get activeProfile {
    if (profiles.isEmpty) return null;
    for (final p in profiles) {
      if (p.id == activeProfileId) return p;
    }
    return profiles.first;
  }

  /// 翻译可用 = 总开关开 + 有可用配置（Key 允许空——B 站 Index 无 Key）。
  bool get translationReady {
    if (!enabled) return false;
    final p = activeProfile;
    return p != null && p.usable;
  }

  AiCaptionSettings copyWith({
    bool? enabled,
    String? paletteId,
    String? sourceLang,
    AiTargetLanguage? targetLang,
    List<AiTranslationProfile>? profiles,
    String? activeProfileId,
    List<AiCaptionTerm>? terms,
    double? bgAlpha,
  }) =>
      AiCaptionSettings(
        enabled: enabled ?? this.enabled,
        paletteId: paletteId ?? this.paletteId,
        sourceLang: sourceLang ?? this.sourceLang,
        targetLang: targetLang ?? this.targetLang,
        profiles: profiles ?? this.profiles,
        activeProfileId: activeProfileId ?? this.activeProfileId,
        terms: terms ?? this.terms,
        bgAlpha: bgAlpha ?? this.bgAlpha,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'paletteId': paletteId,
        'sourceLang': sourceLang,
        'targetLang': targetLang?.stored,
        'profiles': profiles.map((p) => p.toJson()).toList(),
        'activeProfileId': activeProfileId,
        'terms': terms.map((t) => t.toJson()).toList(),
        'bgAlpha': bgAlpha,
      };

  static AiCaptionSettings fromJson(Map<String, dynamic> json) {
    final rawProfiles = json['profiles'];
    final profiles = <AiTranslationProfile>[];
    if (rawProfiles is List) {
      for (final e in rawProfiles) {
        if (e is Map) {
          final p = AiTranslationProfile.fromJson(
              Map<String, dynamic>.from(e));
          if (p != null) profiles.add(p);
        }
      }
    }
    final rawTerms = json['terms'];
    final terms = <AiCaptionTerm>[];
    if (rawTerms is List) {
      for (final e in rawTerms) {
        if (e is Map) {
          terms.add(AiCaptionTerm.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    // 无历史配置 → 预填默认（B 站 Index 免费接口，零门槛体验）。
    if (profiles.isEmpty && json['profiles'] == null) {
      profiles.add(AiTranslationProfile.bilibiliIndex('bili-index'));
    }
    return AiCaptionSettings(
      enabled: json['enabled'] == true,
      paletteId: (json['paletteId'] as String?) ?? 'ink',
      sourceLang: (json['sourceLang'] as String?) ?? 'ja',
      targetLang: json['targetLang'] is String
          ? AiTargetLanguage.parse(json['targetLang'] as String)
          : null,
      profiles: profiles,
      activeProfileId: json['activeProfileId'] as String?,
      terms: terms,
      bgAlpha: ((json['bgAlpha'] as num?) ?? 0.72).toDouble().clamp(0, 1),
    );
  }

  /// 测试用 JSON 编解码往返。
  String encode() => jsonEncode(toJson());

  static AiCaptionSettings decode(String raw) => fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map));
}

/// 术语表条目（固定译名）。
class AiCaptionTerm {
  const AiCaptionTerm({required this.source, required this.target});

  /// 原文（如「博丽灵梦」/「东方Project」）。
  final String source;

  /// 译文（固定译名）。
  final String target;

  Map<String, dynamic> toJson() => {'source': source, 'target': target};

  static AiCaptionTerm fromJson(Map<String, dynamic> json) => AiCaptionTerm(
        source: (json['source'] ?? '') as String,
        target: (json['target'] ?? '') as String,
      );
}
