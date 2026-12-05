import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/himi_text.dart';
import 'package:himi_syncwatch/screens/player/player_screen.dart';

void main() {
  group('① B#5 起播/缓冲文案（loadingLabel）', () {
    test('未起播 → 起播中；已起播缓冲中 → 缓冲中；已起播非缓冲 → 无文案', () {
      expect(PlayerScreen.loadingLabel(startedOnce: false, buffering: false),
          '起播中…');
      expect(PlayerScreen.loadingLabel(startedOnce: false, buffering: true),
          '起播中…',
          reason: '首帧未出即便 buffering 也算起播');
      expect(PlayerScreen.loadingLabel(startedOnce: true, buffering: true),
          '缓冲中…');
      expect(PlayerScreen.loadingLabel(startedOnce: true, buffering: false),
          isNull);
    });
  });

  group('② B#4 临近片尾预取（shouldPrefetchNextEpisode）', () {
    test('距时长 ≤30s 且有下一集 → 预取', () {
      // 30 分钟片，位置在尾部 20s 处（距时长 20s ≤ 30s）。
      expect(
          PlayerScreen.shouldPrefetchNextEpisode(
              positionMs: 30 * 60 * 1000 - 20 * 1000,
              durationMs: 30 * 60 * 1000,
              hasNextEpisode: true),
          isTrue);
    });

    test('距时长 >30s → 不预取（提前太久没意义）', () {
      // 30 分钟片，位置在 29 分钟处（距时长 60s > 30s）。
      expect(
          PlayerScreen.shouldPrefetchNextEpisode(
              positionMs: 29 * 60 * 1000,
              durationMs: 30 * 60 * 1000,
              hasNextEpisode: true),
          isFalse);
    });

    test('无下一集 / 时长未知 → 不预取', () {
      expect(
          PlayerScreen.shouldPrefetchNextEpisode(
              positionMs: 29 * 60 * 1000,
              durationMs: 30 * 60 * 1000,
              hasNextEpisode: false),
          isFalse);
      expect(
          PlayerScreen.shouldPrefetchNextEpisode(
              positionMs: 1000, durationMs: 0, hasNextEpisode: true),
          isFalse);
    });

    test('已过片尾（positionMs ≥ durationMs）→ 不重复预取', () {
      expect(
          PlayerScreen.shouldPrefetchNextEpisode(
              positionMs: 30 * 60 * 1000,
              durationMs: 30 * 60 * 1000,
              hasNextEpisode: true),
          isFalse);
    });
  });

  group('③ A#2/C#6/B#4 源码钉桩', () {
    test('A#2 诊断 timer 按需启动（showSyncDebug 门控）', () {
      final s = File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(s, contains('if (ref.read(settingsProvider).showSyncDebug)'),
          reason: '诊断 timer 仅调试面板开启时启动');
    });

    test('C#6 请求竞态守卫：category 加载带 generation token', () {
      final s = File('lib/screens/category/category_screen.dart').readAsStringSync();
      expect(s, contains('_loadGen'), reason: '请求代号字段');
      expect(s, contains('gen != _loadGen'), reason: '旧响应代号不匹配则丢弃');
    });

    test('C#7 图片取色失败退避重试', () {
      final s = File('lib/services/poster_palette.dart').readAsStringSync();
      expect(s, contains('_loadImageWithRetry'), reason: '带一次退避重试的图加载');
    });

    test('A#3 弹幕屏蔽过滤结果缓存（消除逐帧重复 build）', () {
      final s =
          File('lib/services/player/mpv_player_adapter.dart').readAsStringSync();
      expect(s, contains('_filteredComments'), reason: '过滤结果缓存');
      expect(s, contains('_dmFilteredSig'), reason: '按 filterSig+generation 失效');
    });
  });

  group('④ D#8 字体封顶缩放（HimiText.clampCardScale）', () {
    test('系统缩放 ≤1.15 原样跟随；>1.15 封顶', () {
      final normal = TextScaler.linear(1.0);
      expect(HimiText.clampCardScale(normal).scale(1.0),
          moreOrLessEquals(1.0, epsilon: 0.01));
      final big = TextScaler.linear(1.8);
      expect(HimiText.clampCardScale(big).scale(1.0),
          moreOrLessEquals(1.15, epsilon: 0.01),
          reason: '大字体下封顶 1.15，不撑破定高卡片');
    });

    test('海报卡定高文本区套 withClampedTextScaling（源码钉桩）', () {
      final s = File('lib/widgets/poster_card.dart').readAsStringSync();
      expect(s, contains('MediaQuery.withClampedTextScaling'),
          reason: '海报卡文本区封顶缩放');
      expect(s, contains('maxScaleFactor: 1.15'));
    });
  });

  group('⑤ D#9 TV 焦点边缘预滚 + A#1 apply 系列节流（源码钉桩）', () {
    test('D#9 焦点落位后边缘预滚（平滑 animateTo，非 jumpTo）', () {
      final s =
          File('lib/widgets/tv/tv_directional_scroll.dart').readAsStringSync();
      expect(s, contains('_preScrollHeadroom'), reason: '焦点边缘预滚');
      expect(s, contains('pos.animateTo'), reason: '平滑滚动减少跳动');
    });

    test('A#1 apply 系列每 4 拍节流', () {
      final s = File('lib/screens/player/player_screen.dart').readAsStringSync();
      expect(s, contains('_posTickCount'), reason: '位置节拍计数');
      expect(s, contains('_posTickCount++ % 4 == 0'),
          reason: 'apply 系列 4 倍降频');
    });
  });
}
