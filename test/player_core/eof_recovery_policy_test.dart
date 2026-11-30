import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/player/playback_recovery.dart';

/// 699：EOF 恢复策略（假 EOF 流中断自动恢复）单测。
///
/// 真机回归（himi_logs_20261130_164811，16:37:44）：网络流中途报 EOF →
/// 旧「时长未知一律忽略」守卫吞掉事件 → 画面永久定格，只能重新播放。
/// 策略目标：真播完 → 自动下一集；假 EOF → 自动重载恢复；恢复不了时
/// **绝不误切集**（时长已知判中断）或按播完处理（时长未知无法区分）。
void main() {
  group('① 真/假 EOF 分流', () {
    test('位置贴近尾部（10s 内）→ 真播完 finish', () {
      final p = EofRecoveryPolicy();
      expect(p.onEof(positionMs: 1195000, durationMs: 1200000),
          EofAction.finish);
    });

    test('位置远离尾部 → 假 EOF recover', () {
      final p = EofRecoveryPolicy();
      expect(p.onEof(positionMs: 438599, durationMs: 1200000),
          EofAction.recover);
    });

    test('时长未知（转码/直播流）→ 无法判真播完，先 recover', () {
      final p = EofRecoveryPolicy();
      expect(p.onEof(positionMs: 438599, durationMs: 0), EofAction.recover);
    });

    test('真机场景还原：438599ms 处假 EOF → recover（旧行为是吞掉定格）', () {
      final p = EofRecoveryPolicy();
      expect(p.onEof(positionMs: 438599, durationMs: 0), EofAction.recover);
    });

    test('tolerance 常量：距尾 10s 内算真播完', () {
      expect(EofRecoveryPolicy.realEndToleranceMs, 10000);
    });
  });

  group('② 快败链（重载后很快又 EOF → 放弃）', () {
    test('恢复后位置推进不足又 EOF：累计快败', () {
      final p = EofRecoveryPolicy();
      expect(p.onEof(positionMs: 438000, durationMs: 1200000),
          EofAction.recover); // 快败 0
      expect(p.onEof(positionMs: 439000, durationMs: 1200000),
          EofAction.recover); // 快败 1（推进 1s < 30s）
    });

    test('快败超限 + 时长已知 → interrupt（绝不误切集）', () {
      final p = EofRecoveryPolicy();
      p.onEof(positionMs: 438000, durationMs: 1200000); // recover
      p.onEof(positionMs: 439000, durationMs: 1200000); // recover
      expect(p.onEof(positionMs: 439500, durationMs: 1200000),
          EofAction.interrupt);
    });

    test('快败超限 + 时长未知 → finish（真播完与硬断无法区分，按播完处理）', () {
      final p = EofRecoveryPolicy();
      p.onEof(positionMs: 600000, durationMs: 0); // recover（真播完第一次）
      p.onEof(positionMs: 601000, durationMs: 0); // recover（重载又播完）
      expect(p.onEof(positionMs: 601500, durationMs: 0), EofAction.finish);
    });

    test('恢复成功（推进 ≥30s）后再次中断 = 新链，重新 recover', () {
      final p = EofRecoveryPolicy();
      p.onEof(positionMs: 438000, durationMs: 1200000); // recover
      p.onEof(positionMs: 439000, durationMs: 1200000); // recover（快败 1）
      // 重载成功播放 60s 后在别处再断：推进 901s-439s ≥ 30s → 新链
      expect(p.onEof(positionMs: 901000, durationMs: 1200000),
          EofAction.recover);
    });

    test('中场掉线永不累积：两次中断相隔远大于阈值 → 都 recover', () {
      final p = EofRecoveryPolicy();
      expect(p.onEof(positionMs: 100000, durationMs: 1200000),
          EofAction.recover);
      expect(p.onEof(positionMs: 700000, durationMs: 1200000),
          EofAction.recover);
    });
  });

  group('③ noteProgress（播放 tick 健康推进）', () {
    test('推进 ≥30s → 重置快败链（覆盖「手动回拖后播了一段又同点断」）', () {
      final p = EofRecoveryPolicy();
      p.onEof(positionMs: 438000, durationMs: 1200000); // recover
      p.onEof(positionMs: 439000, durationMs: 1200000); // 快败 1
      // 用户手动回拖到 378s 播放，推进 61s 后又在 439s 断
      p.noteProgress(439000); // 439000-439000=0 <30s 不重置
      p.noteProgress(400000); // 锚点仍在 439000，负值不重置（回拖）
      p.noteProgress(470000); // 470000-439000=31s ≥30s → 重置
      expect(p.onEof(positionMs: 470000, durationMs: 1200000),
          EofAction.recover);
    });

    test('无链时 noteProgress 不误触发', () {
      final p = EofRecoveryPolicy();
      p.noteProgress(500000);
      expect(p.onEof(positionMs: 100000, durationMs: 1200000),
          EofAction.recover);
    });

    test('推进不足 30s 不重置', () {
      final p = EofRecoveryPolicy();
      p.onEof(positionMs: 438000, durationMs: 1200000);
      p.onEof(positionMs: 439000, durationMs: 1200000); // 快败 1
      p.noteProgress(460000); // 21s < 30s
      expect(p.onEof(positionMs: 460000, durationMs: 1200000),
          EofAction.interrupt); // 快败 2 → 超限
    });
  });

  group('④ reset（换媒/手动重播清链）', () {
    test('reset 后快败链清零', () {
      final p = EofRecoveryPolicy();
      p.onEof(positionMs: 438000, durationMs: 1200000);
      p.onEof(positionMs: 439000, durationMs: 1200000); // 快败 1
      p.reset();
      expect(p.onEof(positionMs: 439500, durationMs: 1200000),
          EofAction.recover);
    });
  });
}
