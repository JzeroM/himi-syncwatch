import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/emby_image.dart';

/// 820 回归：图片渐进加载的「小图 URL」变换。
///
/// 【为什么必须有】真机上「没有先出模糊小图」，根因是这里出过两个 bug，
/// 而当时的守卫测试只断言源码里**出现某个字符串**，所以两条都没抓到：
/// 1. `RegExp('[?&]maxWidth=\d+')` 写成普通字符串 → `\d` 变字面 `d`
///    → 匹配不到 → replaceFirst 原样返回 → 小图与大图**同一 URL**（等于没做）；
/// 2. 连分隔符一起替换 → 拼出 `.../PrimarymaxWidth=56` 的坏 URL。
///
/// 本测试直接跑**真实函数**断言输出 URL，而不是查源码文本。
void main() {
  const base = 'https://s.test/emby/Items/1/Images/Primary';

  group('820 progressiveThumbUrl', () {
    test('maxWidth 被缩到 1/5，且保留 ? 分隔符', () {
      expect(
        progressiveThumbUrl('$base?maxWidth=280&quality=85'),
        '$base?maxWidth=56&quality=85',
      );
    });

    test('maxWidth 位于 & 之后时保留 & 分隔符', () {
      final r = progressiveThumbUrl('$base?tag=abc&maxWidth=540');
      expect(r, contains('&maxWidth=108'));
      expect(r, isNot(contains('PrimarymaxWidth')));
    });

    test('小写 maxwidth 同样生效', () {
      final r = progressiveThumbUrl('$base?maxwidth=100');
      expect(r, contains('maxWidth=40'), reason: '100/5=20 夹到下限 40');
    });

    test('结果必须与原 URL 不同（否则等于没做渐进）', () {
      const u = '$base?maxWidth=280';
      expect(progressiveThumbUrl(u), isNot(u));
    });

    test('无尺寸参数的 URL 不做渐进（返回 null，走原单图流程）', () {
      expect(progressiveThumbUrl('$base?tag=x'), isNull);
      expect(progressiveThumbUrl('https://other.cdn/poster.jpg'), isNull);
    });

    test('enabled=false 时不改造（调用方显式关闭）', () {
      expect(
        progressiveThumbUrl('$base?maxWidth=280', enabled: false),
        isNull,
      );
    });

    test('宽度夹紧在 40~120（过大反而失去秒出意义）', () {
      expect(progressiveThumbUrl('$base?maxWidth=2000'), contains('maxWidth=120'));
      expect(progressiveThumbUrl('$base?maxWidth=50'), contains('maxWidth=40'));
    });

    test('生成的是合法 URL 形态（query 分隔符未丢）', () {
      final r = progressiveThumbUrl('$base?maxWidth=280')!;
      expect(r.startsWith('$base?'), isTrue,
          reason: '丢失 ? 会得到 .../PrimarymaxWidth=56 这类坏 URL');
    });
  });
}
