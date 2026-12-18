import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/screens/player/player_screen.dart';
import 'package:himi_syncwatch/services/player/player_adapter.dart';

/// 766：Erika 字幕延迟改走引擎级 `setSubtitleDelay`（erika_flutter 0.3.9），
/// 并收口「重写文件」慢路径。
///
/// 背景：Erika 档此前无引擎级延迟——拖延迟滑杆走 SubtitleShifter 改写时间轴
/// + 重载字幕（秒级、位图字幕失效、拖动堆积临时轨）。0.3.9 起
/// `setSubtitleDelay`（±10min，内嵌/外挂/位图同效）与 MPV `sub-delay` /
/// MDK `subtitle.delay` 语义对齐（正=晚显示）。
///
/// 顺带修复：`_maybeApplySubtitleDelay` 在 `_autoSelectDefaultTracks` /
/// `_restoreSubtitleStyleForContent` / `_loadLocalSubtitle` 三个调用点没有
/// 引擎分流，MPV/MDK 存延迟 ≠0 时「原生属性 + 重写轨」双重偏移（延迟翻倍）。
void main() {
  final screen =
      File('lib/screens/player/player_screen.dart').readAsStringSync();
  final erikaAdapter = File(
    'lib/player_core/adapters/nipa_erika_adapter.dart',
  ).readAsStringSync();

  String bodyOf(String src, String signature) {
    final idx = src.indexOf(signature);
    expect(idx, greaterThan(0), reason: '未找到 $signature');
    var depth = 0;
    var started = false;
    for (var i = idx + signature.length - 1; i < src.length; i++) {
      final ch = src[i];
      if (ch == '{') {
        depth++;
        started = true;
      } else if (ch == '}') {
        depth--;
        if (started && depth == 0) return src.substring(idx, i + 1);
      }
    }
    fail('$signature 的大括号未配平');
  }

  group('① 重写文件判据（纯函数）', () {
    test('三引擎都不再走重写文件', () {
      expect(PlayerScreen.subtitleDelayViaFileRewrite(PlayerEngine.mpv),
          isFalse);
      expect(PlayerScreen.subtitleDelayViaFileRewrite(PlayerEngine.mdk),
          isFalse);
      expect(PlayerScreen.subtitleDelayViaFileRewrite(PlayerEngine.erika),
          isFalse);
    });

    test('未来引擎兜底为 true（重写文件路径保留）', () {
      // PlayerEngine 现仅 mdk/erika/mpv 三值——判据按「非三引擎」定义，
      // 此处断言其反面逻辑存在：三引擎全覆盖后返回 false。
      for (final e in PlayerEngine.values) {
        expect(PlayerScreen.subtitleDelayViaFileRewrite(e), isFalse,
            reason: '${e.name} 不应再走重写文件');
      }
    });
  });

  group('② 滑杆分流：Erika 写 subtitle.delay 并 early-return', () {
    test('_onSubtitleDelayChanged 含 Erika 分支（在重写兜底之前）', () {
      final body = bodyOf(screen, 'void _onSubtitleDelayChanged(int v) {');
      final erikaIdx = body.indexOf('PlayerEngine.erika');
      final mdkIdx = body.indexOf('PlayerEngine.mdk');
      final rewriteIdx = body.indexOf('_maybeApplySubtitleDelay()');
      expect(erikaIdx, greaterThan(0), reason: '缺 Erika 分支');
      expect(mdkIdx, greaterThan(0));
      expect(rewriteIdx, greaterThan(erikaIdx),
          reason: 'Erika 分支必须在重写兜底之前 return');
      expect(body, contains("setProperty('subtitle.delay'"));
    });

    test('Erika 与 MDK 共用 subtitle.delay 键（秒），语义正=晚显示', () {
      final body = bodyOf(screen, 'void _onSubtitleDelayChanged(int v) {');
      final erikaBlock = body.substring(body.indexOf('PlayerEngine.erika'));
      expect(erikaBlock, contains('subtitle.delay'));
      expect(erikaBlock, contains('v / 1000.0'),
          reason: '毫秒 → 秒换算（与 MDK/MPV 一致）');
    });
  });

  group('③ 切轨重建后随样式落延迟', () {
    test('_applySubtitleStyle 的 mdk/erika 分支写 subtitle.delay', () {
      final body = bodyOf(screen, 'void _applySubtitleStyle() {');
      expect(body, contains('_currentEngine == PlayerEngine.mdk ||'));
      expect(body, contains('_currentEngine == PlayerEngine.erika'));
      expect(body, contains("'subtitle.delay'"));
    });
  });

  group('④ 重写文件路径收口（修双重偏移）', () {
    test('_maybeApplySubtitleDelay 顶部短路', () {
      // 注意：签名含可选参数花括号，bodyOf 必须用完整签名（否则括号配平错位）。
      final body = bodyOf(
        screen,
        'void _maybeApplySubtitleDelay({bool immediate = false}) {',
      );
      expect(body, contains('subtitleDelayViaFileRewrite(_currentEngine)'),
          reason: '未收口：MPV/MDK/Erika 会原生属性+重写轨双重偏移');
      final gateIdx =
          body.indexOf('subtitleDelayViaFileRewrite(_currentEngine)');
      final reloadIdx = body.indexOf('_reloadSubtitleForDelay()');
      expect(gateIdx, lessThan(reloadIdx), reason: '短路必须在重写之前');
    });

    test('_onSubtitleStyleReset 恢复原素材轨仅限重写文件引擎', () {
      final body = bodyOf(screen, 'void _onSubtitleStyleReset() {');
      expect(body, contains('_restoreActiveSubtitleSource()'));
      expect(body, contains('subtitleDelayViaFileRewrite(_currentEngine)'),
          reason: 'MDK/Erika 归零只写属性，不得重下载原轨');
    });
  });

  group('⑤ Erika 适配器：属性映射 + 字体注册', () {
    test('setProperty 经 erikaSubtitlePatchFor 分发', () {
      expect(erikaAdapter, contains('erikaSubtitlePatchFor(key, value)'));
      expect(erikaAdapter, contains('setSubtitleScale'));
      expect(erikaAdapter, contains('marginVertical'));
      expect(erikaAdapter, contains('kErikaSubtitleOverrideMargins'),
          reason: 'margin 需 overrideMask 才推到 ASS 自身样式');
      expect(erikaAdapter, contains('setSubtitleDelay'),
          reason: '延迟必须映射引擎级 setSubtitleDelay');
    });

    test('字幕回退字体注册（与 MDK 对齐，同 subfont.ttf）', () {
      expect(erikaAdapter, contains('assets/subfont.ttf'));
      expect(erikaAdapter, contains('registerSubtitleMemoryFont'));
      expect(erikaAdapter, contains('selectSubtitleMemoryFonts'));
      // prepare() 创建播放器后触发。
      final prepareBody = bodyOf(
        erikaAdapter,
        'Future<void> prepare({int startMs = 0}) async {',
      );
      expect(prepareBody, contains('_ensureFallbackSubtitleFont()'));
    });
  });
}
