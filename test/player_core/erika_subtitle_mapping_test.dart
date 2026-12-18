import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/player_core/adapters/erika_subtitle_mapping.dart';

/// 766：Erika 字幕三件套（缩放/位置/延迟）属性映射单测。
///
/// player_screen 写键 → Erika API 的唯一翻译点；键名与单位（延迟=秒浮点）
/// 与 MDK 保持一致，改坏任何一档 = iOS 字幕滑杆静默失效（661 前车之鉴）。
void main() {
  group('subtitle.scale / sub-scale → setSubtitleScale', () {
    test('倍率解析', () {
      expect(erikaSubtitlePatchFor('subtitle.scale', '1.50')?.scale, 1.5);
      // 兼容别名（旧调用方）。
      expect(erikaSubtitlePatchFor('sub-scale', '0.80')?.scale, 0.8);
    });

    test('非法值丢弃', () {
      expect(erikaSubtitlePatchFor('subtitle.scale', 'abc'), isNull);
      expect(erikaSubtitlePatchFor('subtitle.scale', ''), isNull);
      expect(erikaSubtitlePatchFor('subtitle.scale', 'NaN'), isNull);
      expect(erikaSubtitlePatchFor('subtitle.scale', 'Infinity'), isNull);
    });

    test('只带 scale 字段', () {
      final p = erikaSubtitlePatchFor('subtitle.scale', '2.00')!;
      expect(p.marginY, isNull);
      expect(p.delayMs, isNull);
    });
  });

  group('subtitle.margin.y → setSubtitleStyle(marginVertical)', () {
    test('px 解析', () {
      expect(erikaSubtitlePatchFor('subtitle.margin.y', '54')?.marginY, 54);
      expect(erikaSubtitlePatchFor('subtitle.margin.y', '0')?.marginY, 0);
    });

    test('非法值丢弃', () {
      expect(erikaSubtitlePatchFor('subtitle.margin.y', '12.5'), isNull);
      expect(erikaSubtitlePatchFor('subtitle.margin.y', ''), isNull);
    });

    test('只带 marginY 字段', () {
      final p = erikaSubtitlePatchFor('subtitle.margin.y', '30')!;
      expect(p.scale, isNull);
      expect(p.delayMs, isNull);
    });
  });

  group('subtitle.delay（秒）→ setSubtitleDelay（毫秒）', () {
    test('秒转毫秒精确（正=晚显示，与面板一致）', () {
      expect(erikaSubtitlePatchFor('subtitle.delay', '1.200')?.delayMs, 1200);
      expect(erikaSubtitlePatchFor('subtitle.delay', '-0.500')?.delayMs, -500);
      expect(erikaSubtitlePatchFor('subtitle.delay', '0.000')?.delayMs, 0);
    });

    test('三位小数（toStringAsFixed(3)）无损往返', () {
      // 面板范围 ±5000ms / 步进 100ms → 秒字符串 3 位小数必须还原成 100ms 倍数。
      for (var ms = -5000; ms <= 5000; ms += 100) {
        final seconds = (ms / 1000.0).toStringAsFixed(3);
        expect(erikaSubtitlePatchFor('subtitle.delay', seconds)?.delayMs, ms,
            reason: 'ms=$ms 往返丢失');
      }
    });

    test('非法值丢弃', () {
      expect(erikaSubtitlePatchFor('subtitle.delay', 'abc'), isNull);
      expect(erikaSubtitlePatchFor('subtitle.delay', 'NaN'), isNull);
      expect(erikaSubtitlePatchFor('subtitle.delay', 'Infinity'), isNull);
    });
  });

  group('未识别键', () {
    test('引擎无关的其它键不映射（防止误吞）', () {
      expect(erikaSubtitlePatchFor('sub-pos', '50'), isNull);
      expect(erikaSubtitlePatchFor('sub-delay', '1.0'), isNull);
      expect(erikaSubtitlePatchFor('hwdec', 'auto'), isNull);
      expect(erikaSubtitlePatchFor('subtitle.font.size', '12'), isNull);
    });
  });

  group('相等性（合并/差分下发用）', () {
    test('同值相等', () {
      expect(
        erikaSubtitlePatchFor('subtitle.scale', '1.5'),
        erikaSubtitlePatchFor('sub-scale', '1.5'),
      );
    });

    test('异值不等', () {
      expect(
        erikaSubtitlePatchFor('subtitle.margin.y', '1'),
        isNot(erikaSubtitlePatchFor('subtitle.margin.y', '2')),
      );
    });
  });
}
