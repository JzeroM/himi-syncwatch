import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/providers/palette_provider.dart';
import 'package:himi_syncwatch/widgets/artwork_ambient_background.dart';

void main() {
  group('ambientTint（规格：明度钳 0.10~0.18、饱和 ×0.6）', () {
    test('高亮色 → 明度钳上限 0.18、饱和 ×0.6、色相不变', () {
      final src = HSLColor.fromAHSL(1, 200, 0.8, 0.9).toColor();
      final out = HSLColor.fromColor(ambientTint(src));
      // RGB 8-bit 量化回算 HSL 有 ±0.01 级误差。
      expect(out.lightness, moreOrLessEquals(0.18, epsilon: 0.02));
      expect(out.saturation, moreOrLessEquals(0.48, epsilon: 0.02));
      expect(out.hue, moreOrLessEquals(200, epsilon: 1));
    });

    test('低亮色 → 明度抬到下限 0.10；中间值原样', () {
      final dark = HSLColor.fromAHSL(1, 350, 0.5, 0.02).toColor();
      final outDark = HSLColor.fromColor(ambientTint(dark));
      expect(outDark.lightness, moreOrLessEquals(0.10, epsilon: 0.02));

      final mid = HSLColor.fromAHSL(1, 120, 0.4, 0.15).toColor();
      final outMid = HSLColor.fromColor(ambientTint(mid));
      expect(outMid.lightness, moreOrLessEquals(0.15, epsilon: 0.02));
      expect(outMid.saturation, moreOrLessEquals(0.24, epsilon: 0.02));
    });
  });

  group('ambientGradient（规格：45% 处融进底色，下半屏纯底）', () {
    test('stop 固定 [0, 0.45, 1]，后两段同为纯底', () {
      final g = ambientGradient(const Color(0xFF336699)) as LinearGradient;
      expect(g.stops, const [0.0, 0.45, 1.0]);
      expect(g.colors[0], const Color(0xFF336699));
      expect(g.colors[1], kAmbientBase);
      expect(g.colors[2], kAmbientBase);
    });
  });

  group('ArtworkAmbientBackground（取色/缓存/兜底）', () {
    const artColor = Color(0xFF336699);
    late int fetchCount;

    AmbientColorFetcher fetcher({Color? color = artColor}) {
      return (String url, {Map<String, String>? headers}) async {
        fetchCount++;
        return color;
      };
    }

    Future<ProviderContainer> pump(WidgetTester tester,
        {required AmbientColorFetcher f}) async {
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: ArtworkAmbientBackground(fetchColor: f)),
        ),
      ));
      return ProviderScope.containerOf(
          tester.element(find.byType(ArtworkAmbientBackground)));
    }

    BoxDecoration decoOf(WidgetTester tester) {
      final box = tester.widget<AnimatedContainer>(
          find.byType(AnimatedContainer));
      return box.decoration! as BoxDecoration;
    }

    setUp(() {
      ArtworkAmbientBackground.debugClearCache();
      fetchCount = 0;
    });

    testWidgets('无色源 → 纯底渐变（三色同值 = 视觉平色）', (tester) async {
      await pump(tester, f: fetcher());
      await tester.pumpAndSettle();
      final g = decoOf(tester).gradient! as LinearGradient;
      expect(g.colors.toSet(), {kAmbientBase});
    });

    testWidgets('取色成功 → 处理色渐变；按 id 缓存（同图只算一次）',
        (tester) async {
      final container = await pump(tester, f: fetcher());
      container.read(ambientArtworkProvider.notifier).state =
          (id: 'a', url: 'http://n/a');
      await tester.pumpAndSettle();
      final g = decoOf(tester).gradient! as LinearGradient;
      expect(g.colors.first, ambientTint(artColor));
      expect(fetchCount, 1);

      // 换色源再换回：缓存命中不再取色
      container.read(ambientArtworkProvider.notifier).state =
          (id: 'b', url: 'http://n/b');
      await tester.pumpAndSettle();
      container.read(ambientArtworkProvider.notifier).state =
          (id: 'a', url: 'http://n/a');
      await tester.pumpAndSettle();
      expect(fetchCount, 2, reason: 'b 取一次、a 命中缓存');
    });

    testWidgets('取色失败 → 纯底兜底（不报错不留白）', (tester) async {
      final container = await pump(tester, f: fetcher(color: null));
      container.read(ambientArtworkProvider.notifier).state =
          (id: 'x', url: 'http://n/x');
      await tester.pumpAndSettle();
      final g = decoOf(tester).gradient! as LinearGradient;
      expect(g.colors.toSet(), {kAmbientBase});
    });

    testWidgets('AnimatedContainer 400ms 过渡（不硬切）', (tester) async {
      final container = await pump(tester, f: fetcher());
      container.read(ambientArtworkProvider.notifier).state =
          (id: 'a', url: 'http://n/a');
      await tester.pumpAndSettle();
      final anim = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
      expect(anim.duration, const Duration(milliseconds: 400));
      expect(anim.curve, Curves.easeInOut);
    });
  });
}
