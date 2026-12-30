import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/providers/palette_provider.dart';
import 'package:himi_syncwatch/widgets/artwork_ambient_background.dart';

void main() {
  group('ambientTint（规格 1：画布——明度钳 0.13~0.17、饱和钳 0.15~0.25）', () {
    test('高亮高饱和色 → 明度钳上限 0.17、饱和钳上限 0.25、色相不变', () {
      final src = HSLColor.fromAHSL(1, 200, 0.8, 0.9).toColor();
      final out = HSLColor.fromColor(ambientTint(src));
      // RGB 8-bit 量化回算 HSL 有 ±0.02 级误差。
      expect(out.lightness, moreOrLessEquals(0.17, epsilon: 0.02));
      expect(out.saturation, moreOrLessEquals(0.25, epsilon: 0.02));
      expect(out.hue, moreOrLessEquals(200, epsilon: 1));
    });

    test('低亮低饱和色 → 明度抬到下限 0.13、饱和抬到下限 0.15；带内原样', () {
      final dark = HSLColor.fromAHSL(1, 350, 0.05, 0.02).toColor();
      final outDark = HSLColor.fromColor(ambientTint(dark));
      expect(outDark.lightness, moreOrLessEquals(0.13, epsilon: 0.02));
      expect(outDark.saturation, moreOrLessEquals(0.15, epsilon: 0.02));

      final mid = HSLColor.fromAHSL(1, 120, 0.2, 0.15).toColor();
      final outMid = HSLColor.fromColor(ambientTint(mid));
      expect(outMid.lightness, moreOrLessEquals(0.15, epsilon: 0.02));
      expect(outMid.saturation, moreOrLessEquals(0.2, epsilon: 0.02));
    });
  });

  group('ambientBoost / ambientCardColor（规格 2/3）', () {
    test('加强区 = 同色相明度 0.22（20~24% 中值）', () {
      final boost =
          HSLColor.fromColor(ambientBoost(const Color(0xFF336699)));
      final src = HSLColor.fromColor(const Color(0xFF336699));
      expect(boost.lightness, moreOrLessEquals(0.22, epsilon: 0.02));
      expect(boost.hue, moreOrLessEquals(src.hue, epsilon: 1));
    });

    test('卡片浮起色 = 画布明度 +0.05（4~6% 中值）', () {
      final card = HSLColor.fromColor(
          ambientCardColor(const Color(0xFF2B2530)));
      final base = HSLColor.fromColor(const Color(0xFF2B2530));
      expect(card.lightness - base.lightness,
          moreOrLessEquals(0.05, epsilon: 0.02));
    });
  });

  group('ambientGradient（702 a′：对角三停靠，底部微光非纯平）', () {
    test('stop 固定 [0, 0.45, 1]，末段微光色（明度 +0.05/色相 +12°）', () {
      const tint = Color(0xFF336699);
      final g = ambientGradient(tint) as LinearGradient;
      expect(g.stops, const [0.0, 0.45, 1.0]);
      expect(g.begin, Alignment.topLeft);
      expect(g.end, Alignment.bottomRight);
      expect(g.colors[0], ambientBoost(tint));
      expect(g.colors[1], tint);
      expect(g.colors[2], ambientGlow(tint));
      expect(g.colors[2], isNot(tint), reason: '底部不再纯平——折射有内容可扭');
    });

    test('ambientGlow：明度 +0.05、色相 +12°（低频光学摆动）', () {
      const tint = Color(0xFF336699);
      final base = HSLColor.fromColor(tint);
      final glow = HSLColor.fromColor(ambientGlow(tint));
      expect(glow.lightness - base.lightness,
          moreOrLessEquals(0.05, epsilon: 0.001));
      // 8-bit RGBA 量化：回读色相有 ~0.3° 精度损失。
      expect((glow.hue - base.hue) % 360, moreOrLessEquals(12, epsilon: 0.5));
    });

    test('默认底是带色深灰蓝 #14171C（规格 4：不用纯黑）', () {
      expect(kAmbientBase, const Color(0xFF14171C));
      expect(kAmbientBase, isNot(const Color(0xFF000000)));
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
          theme: ThemeData(brightness: Brightness.dark),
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

    testWidgets('无色源 → 默认画布（加强区提亮 + 底部微光，非纯黑）', (tester) async {
      await pump(tester, f: fetcher());
      await tester.pumpAndSettle();
      final g = decoOf(tester).gradient! as LinearGradient;
      expect(g.colors[0], ambientBoost(kAmbientBase), reason: '顶部加强区');
      expect(g.colors[1], kAmbientBase);
      expect(g.colors[2], ambientGlow(kAmbientBase), reason: '底部微光（a′）');
    });

    testWidgets('取色成功 → 画布渐变（顶部加强色）；按 id 缓存（同图只算一次）',
        (tester) async {
      final container = await pump(tester, f: fetcher());
      container.read(ambientArtworkProvider.notifier).state =
          (id: 'a', url: 'http://n/a');
      await tester.pumpAndSettle();
      final g = decoOf(tester).gradient! as LinearGradient;
      final tint = ambientTint(artColor);
      expect(g.colors[0], ambientBoost(tint));
      expect(g.colors[1], tint);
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

    testWidgets('取色失败 → 带色默认底兜底（不报错不留白不用纯黑）', (tester) async {
      final container = await pump(tester, f: fetcher(color: null));
      container.read(ambientArtworkProvider.notifier).state =
          (id: 'x', url: 'http://n/x');
      await tester.pumpAndSettle();
      final g = decoOf(tester).gradient! as LinearGradient;
      expect(g.colors[1], kAmbientBase);
      expect(g.colors[2], ambientGlow(kAmbientBase), reason: '底部微光（a′）');
    });

    testWidgets('AnimatedContainer 800ms 过渡（与轮播叠化同节奏）', (tester) async {
      final container = await pump(tester, f: fetcher());
      container.read(ambientArtworkProvider.notifier).state =
          (id: 'a', url: 'http://n/a');
      await tester.pumpAndSettle();
      final anim = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
      expect(anim.duration, const Duration(milliseconds: 800));
      expect(anim.curve, Curves.easeInOutCubic);
    });
  });
}
