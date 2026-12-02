import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'ai_caption_settings.dart';

/// 700：BYOK LLM 翻译客户端（OpenAI 兼容 /chat/completions）。
///
/// 设计参考 simul-subtitle（MIT）：提示词带场景/术语表、流式输出；
/// 句级译文缓存（同句复用）+ 批量整集翻译（链路 A）。目标语言是纯提示词
/// 字段——自填语言（粤语/法语…）零成本生效。
class AiTranslator {
  AiTranslator(this.settings, {http.Client? client})
      : _client = client ?? http.Client();

  final AiCaptionSettings settings;
  final http.Client _client;

  /// 逐句缓存：原文（trim 后）→ 译文。会话内有效。
  final Map<String, String> _cache = {};

  /// 正在飞的同句请求（并发去重）。
  final Map<String, Future<String>> _inflight = {};

  /// 翻译一行（带缓存/去重）。失败抛 [AiTranslateException]。
  Future<String> translateLine(String source) {
    final key = source.trim();
    if (key.isEmpty) return Future.value('');
    final cached = _cache[key];
    if (cached != null) return Future.value(cached);
    final flying = _inflight[key];
    if (flying != null) return flying;
    final future = _request([key]).then((r) {
      final out = r.isNotEmpty ? r.first : '';
      if (out.isNotEmpty) _cache[key] = out;
      return out;
    });
    _inflight[key] = future;
    return future.whenComplete(() => _inflight.remove(key));
  }

  /// 批量翻译（链路 A 整集）：按 [batchSize] 分批，顺序执行；每句查缓存。
  /// [onProgress] 回报 (已完成, 总数)。
  Future<List<String>> translateBatch(
    List<String> sources, {
    int batchSize = 12,
    void Function(int done, int total)? onProgress,
  }) async {
    final out = List<String>.filled(sources.length, '');
    final pending = <int>[];
    for (var i = 0; i < sources.length; i++) {
      final key = sources[i].trim();
      if (key.isEmpty) continue;
      final cached = _cache[key];
      if (cached != null) {
        out[i] = cached;
      } else {
        pending.add(i);
      }
    }
    onProgress?.call(sources.length - pending.length, sources.length);
    for (var start = 0; start < pending.length; start += batchSize) {
      final end =
          start + batchSize > pending.length ? pending.length : start + batchSize;
      final idxs = pending.sublist(start, end);
      final texts = [for (final i in idxs) sources[i].trim()];
      try {
        final results = await _request(texts);
        for (var k = 0; k < idxs.length && k < results.length; k++) {
          out[idxs[k]] = results[k];
          _cache[results[k].isNotEmpty ? texts[k] : ''] = results[k];
        }
      } catch (_) {
        // 单批失败不拖垮整集：该批留空（显示原文），继续下一批。
      }
      onProgress?.call(end, sources.length);
    }
    return out;
  }

  /// 会话内已缓存句数（诊断用）。
  int get cachedCount => _cache.length;

  /// 批量请求：输入 N 句 → 输出 N 行译文（一一对应，乱序/多行容错）。
  Future<List<String>> _request(List<String> texts) async {
    final profile = settings.activeProfile;
    if (profile == null || !profile.usable) {
      throw const AiTranslateException('未配置翻译接口');
    }
    final prompt = _buildPrompt(texts);
    final uri = Uri.parse(
        '${profile.baseUrl.replaceAll(RegExp(r'/+\$'), '')}/chat/completions');
    final body = <String, dynamic>{
      'model': profile.model,
      'messages': [
        {'role': 'user', 'content': prompt},
      ],
      'temperature': 0.2,
      'stream': false,
    };
    // 思考模式已探测关闭：OpenAI 兼容里 reasoning_effort=none / enable_thinking=false。
    if (profile.reasoningDisabled) {
      body['reasoning_effort'] = 'none';
      body['enable_thinking'] = false;
    }
    // 自定义头优先（B 站 Index 必填 User-Agent）；Key 可为空（免费接口）
    // ——仅在非空时带 Authorization。
    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (profile.apiKey.isNotEmpty)
        'Authorization': 'Bearer ${profile.apiKey}',
      ...profile.headers,
    };
    final resp = await _client
        .post(uri, headers: headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 60));
    if (resp.statusCode != 200) {
      throw AiTranslateException('翻译接口返回 ${resp.statusCode}');
    }
    final content = _extractContent(resp.body) ?? '';
    return _parseLines(content, texts.length);
  }

  /// 提示词：目标语言 + 术语表 + 逐行对应约束（simul 同款思路）。
  String _buildPrompt(List<String> texts) {
    final lang = settings.effectiveTarget.label;
    final buf = StringBuffer('把下面的字幕逐行翻译成$lang。');
    if (settings.terms.isNotEmpty) {
      buf.write('固定译名（必须遵守）：');
      for (final t in settings.terms) {
        if (t.source.trim().isEmpty) continue;
        buf.write('「${t.source.trim()}」→「${t.target.trim()}」；');
      }
    }
    buf.write('\n每行一条，只输出译文，行数与输入一致，不要编号、不要解释。\n');
    for (var i = 0; i < texts.length; i++) {
      buf.write('${i + 1}. ${texts[i]}\n');
    }
    return buf.toString();
  }

  static String? _extractContent(String body) {
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      final choices = json['choices'];
      if (choices is List && choices.isNotEmpty) {
        final msg = (choices.first as Map)['message'];
        final content = msg is Map ? msg['content'] : null;
        if (content is String) return content;
      }
    } catch (_) {}
    return null;
  }

  /// 解析逐行输出：剥编号/引号，行数对齐输入（缺行补空，多行忽略）。
  static List<String> _parseLines(String content, int count) {
    final lines = content
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .map((l) => l.replaceFirst(RegExp(r'^\s*\d+\s*[\.\)、:：]\s*'), '').trim())
        .map((l) {
      if (l.length >= 2 &&
          ((l.startsWith('"') && l.endsWith('"')) ||
              (l.startsWith('「') && l.endsWith('」')))) {
        return l.substring(1, l.length - 1).trim();
      }
      return l;
    }).toList();
    final out = List<String>.filled(count, '');
    for (var i = 0; i < count && i < lines.length; i++) {
      out[i] = lines[i];
    }
    // 模型把多行合一行/少行时：多余输入按整包补空（显示原文兜底）。
    return out;
  }

  /// 测试连接（BYOK 页「测试连接」按钮）。
  Future<void> testConnection() async {
    final saved = settings.profiles;
    final p = settings.activeProfile;
    if (p == null) throw const AiTranslateException('未配置翻译接口');
    final check = AiCaptionSettings(profiles: saved);
    final t = AiTranslator(check, client: _client);
    final out = await t._request(['你好']);
    if (out.isEmpty || out.first.trim().isEmpty) {
      throw const AiTranslateException('接口返回空译文');
    }
  }

  void dispose() {
    _client.close();
  }
}

class AiTranslateException implements Exception {
  const AiTranslateException(this.message);

  final String message;

  @override
  String toString() => 'AiTranslateException: $message';
}
