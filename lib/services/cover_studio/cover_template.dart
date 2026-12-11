/// 媒体库封面工作室 · 模板模型与内置模板。
///
/// 设计参数译制自 [HappyQuQu/library-cover-studio](https://github.com/HappyQuQu/library-cover-studio)
/// 的七套默认模板（MIT License，见 `NOTICE.md`）；代码为 Flutter 自写实现，
/// 不含原项目源码。
///
/// 画布坐标系固定 **1920×1080**，图位用绝对坐标；标题支持
/// `{{primary_title}}`（库名）/ `{{secondary_title}}`（如「N 部作品」）语义。
library;

import 'dart:math';
import 'dart:ui';

/// 图位素材来源（竖版海报 / 横版背景图；横图缺失由采样层回退海报）。
enum CoverSlotSource { poster, backdrop }

/// 图位投影。
class CoverShadow {
  const CoverShadow({
    this.color = const Color(0x33000000),
    this.blur = 18,
    this.dx = 0,
    this.dy = 14,
  });

  final Color color;
  final double blur;
  final double dx;
  final double dy;
}

/// 单个图位（图片占位）。
class CoverSlot {
  const CoverSlot({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.imageIndex = 0,
    this.radius = 18,
    this.rotationDeg = 0,
    this.opacity = 1,
    this.blurSigma = 0,
    this.clipPolygon,
    this.shadow,
    this.source = CoverSlotSource.poster,
  });

  final double x;
  final double y;
  final double width;
  final double height;

  /// 绑定第几张素材图（按 [CoverSlot.imageIndex] 从采样列表取，
  /// 越界循环回绕）。
  final int imageIndex;

  final double radius;
  final double rotationDeg;
  final double opacity;

  /// >0 = 柔化图层（柔雾背景拼贴用）。
  final double blurSigma;

  /// 自定义斜切多边形（画布绝对坐标）；null = 圆角矩形。
  final List<Offset>? clipPolygon;

  final CoverShadow? shadow;
  final CoverSlotSource source;
}

/// 标题文字规格（一行主标题 + 一行副标题）。
class CoverTitleSpec {
  const CoverTitleSpec({
    required this.primaryX,
    required this.primaryY,
    required this.primarySize,
    required this.secondaryX,
    required this.secondaryY,
    required this.secondarySize,
    this.centered = false,
    this.primaryColor = const Color(0xFFFFFFFF),
    this.secondaryColor = const Color(0xCCFFFFFF),
  });

  final double primaryX;
  final double primaryY;
  final double primarySize;
  final double secondaryX;
  final double secondaryY;
  final double secondarySize;

  /// true = 以 x 为中心对齐（居中标题）。
  final bool centered;

  final Color primaryColor;
  final Color secondaryColor;
}

/// 一组背景配色（底色 + 柔雾椭圆色）。
class CoverPalette {
  const CoverPalette({required this.base, required this.mesh});

  final Color base;
  final List<Color> mesh;
}

/// 封面模板（内置 4 套，译制参数）。
class CoverTemplate {
  const CoverTemplate({
    required this.id,
    required this.name,
    required this.slots,
    required this.title,
    required this.palettes,
    this.scrimColor,
    this.minImages = 1,
  });

  final String id;
  final String name;
  final List<CoverSlot> slots;
  final CoverTitleSpec title;

  /// 随机背景配色池（按 seed 取一；「跟随主题」时由渲染层覆盖 mesh 色）。
  final List<CoverPalette> palettes;

  /// 全幅压暗罩（柔雾居中标题用）。
  final Color? scrimColor;

  /// 模板最少素材数（不足时素材循环回绕，不报错）。
  final int minImages;

  /// 内置 4 套（设计参数译制自 MIT 模板「圆角叠卡/直列海报墙/斜切大图/
  /// 柔雾居中标题」）。
  static const List<CoverTemplate> builtin = [
    stackedCards,
    posterWall,
    diagonalHero,
    centeredTitle,
  ];

  /// 圆角叠卡：左侧主副标题，右侧圆角主海报 + 两张半透明旋转叠卡。
  static const CoverTemplate stackedCards = CoverTemplate(
    id: 'stacked-cards',
    name: '圆角叠卡',
    minImages: 1,
    slots: [
      CoverSlot(
        x: 1085,
        y: 165,
        width: 560,
        height: 750,
        rotationDeg: -12,
        opacity: 0.22,
        radius: 28,
        shadow: CoverShadow(blur: 16, dy: 12),
      ),
      CoverSlot(
        x: 1275,
        y: 165,
        width: 560,
        height: 750,
        rotationDeg: 12,
        opacity: 0.18,
        radius: 28,
        shadow: CoverShadow(blur: 16, dy: 12),
      ),
      CoverSlot(
        x: 1120,
        y: 130,
        width: 620,
        height: 830,
        radius: 28,
        shadow: CoverShadow(blur: 26, dy: 18),
      ),
    ],
    title: CoverTitleSpec(
      primaryX: 140,
      primaryY: 395,
      primarySize: 96,
      secondaryX: 146,
      secondaryY: 545,
      secondarySize: 44,
    ),
    palettes: [
      CoverPalette(base: Color(0xFF2A1B33), mesh: [Color(0xAA69336D), Color(0x88C54EB6)]),
      CoverPalette(base: Color(0xFF152238), mesh: [Color(0xAA2E5AAC), Color(0x8838B6C5)]),
      CoverPalette(base: Color(0xFF302112), mesh: [Color(0xAAA0642D), Color(0x88D8A657)]),
    ],
  );

  /// 直列海报墙：六张竖版海报一字排开，标题居上。
  static const CoverTemplate posterWall = CoverTemplate(
    id: 'poster-wall',
    name: '直列海报墙',
    minImages: 3,
    slots: [
      CoverSlot(x: 90, y: 330, width: 260, height: 390, imageIndex: 0, radius: 16, shadow: CoverShadow()),
      CoverSlot(x: 380, y: 330, width: 260, height: 390, imageIndex: 1, radius: 16, shadow: CoverShadow()),
      CoverSlot(x: 670, y: 330, width: 260, height: 390, imageIndex: 2, radius: 16, shadow: CoverShadow()),
      CoverSlot(x: 960, y: 330, width: 260, height: 390, imageIndex: 3, radius: 16, shadow: CoverShadow()),
      CoverSlot(x: 1250, y: 330, width: 260, height: 390, imageIndex: 4, radius: 16, shadow: CoverShadow()),
      CoverSlot(x: 1540, y: 330, width: 260, height: 390, imageIndex: 5, radius: 16, shadow: CoverShadow()),
    ],
    title: CoverTitleSpec(
      primaryX: 90,
      primaryY: 118,
      primarySize: 88,
      secondaryX: 96,
      secondaryY: 232,
      secondarySize: 40,
    ),
    palettes: [
      CoverPalette(base: Color(0xFF101C2E), mesh: [Color(0x99274B7A), Color(0x883E7CB8)]),
      CoverPalette(base: Color(0xFF241420), mesh: [Color(0x997A2748), Color(0x88B83E6E)]),
      CoverPalette(base: Color(0xFF122418), mesh: [Color(0x99277A4A), Color(0x883EB877)]),
    ],
  );

  /// 斜切大图：右侧斜切主图，左下三张小图一排，标题居左上。
  static const CoverTemplate diagonalHero = CoverTemplate(
    id: 'diagonal-hero',
    name: '斜切大图',
    minImages: 2,
    slots: [
      CoverSlot(
        x: 545,
        y: 0,
        width: 1375,
        height: 1080,
        imageIndex: 0,
        clipPolygon: [
          Offset(760, 0),
          Offset(1920, 0),
          Offset(1920, 1080),
          Offset(545, 1080),
        ],
      ),
      CoverSlot(x: 80, y: 640, width: 215, height: 322, imageIndex: 1, radius: 14, shadow: CoverShadow()),
      CoverSlot(x: 315, y: 640, width: 215, height: 322, imageIndex: 2, radius: 14, shadow: CoverShadow()),
      CoverSlot(x: 550, y: 640, width: 215, height: 322, imageIndex: 3, radius: 14, shadow: CoverShadow()),
    ],
    title: CoverTitleSpec(
      primaryX: 90,
      primaryY: 150,
      primarySize: 88,
      secondaryX: 96,
      secondaryY: 268,
      secondarySize: 42,
    ),
    palettes: [
      CoverPalette(base: Color(0xFF1A1420), mesh: [Color(0x884B277A), Color(0x77B83EA0)]),
      CoverPalette(base: Color(0xFF101E24), mesh: [Color(0x8827687A), Color(0x773EA8B8)]),
    ],
    scrimColor: Color(0x22000000),
  );

  /// 柔雾居中标题：海报柔化拼贴铺底 + 压暗罩 + 居中标题 + 一排清晰小图。
  static const CoverTemplate centeredTitle = CoverTemplate(
    id: 'centered-title',
    name: '柔雾居中标题',
    slots: [
      CoverSlot(x: -80, y: -60, width: 700, height: 700, imageIndex: 0, blurSigma: 46),
      CoverSlot(x: 660, y: -100, width: 700, height: 700, imageIndex: 1, blurSigma: 46),
      CoverSlot(x: 1300, y: -60, width: 700, height: 700, imageIndex: 2, blurSigma: 46),
      CoverSlot(x: 320, y: 480, width: 700, height: 700, imageIndex: 3, blurSigma: 46),
      CoverSlot(x: 1020, y: 480, width: 700, height: 700, imageIndex: 0, blurSigma: 46),
      CoverSlot(x: 585, y: 615, width: 230, height: 345, imageIndex: 1, radius: 16, shadow: CoverShadow()),
      CoverSlot(x: 845, y: 615, width: 230, height: 345, imageIndex: 2, radius: 16, shadow: CoverShadow()),
      CoverSlot(x: 1105, y: 615, width: 230, height: 345, imageIndex: 3, radius: 16, shadow: CoverShadow()),
    ],
    title: CoverTitleSpec(
      primaryX: 960,
      primaryY: 330,
      primarySize: 104,
      secondaryX: 960,
      secondaryY: 480,
      secondarySize: 44,
      centered: true,
    ),
    palettes: [
      CoverPalette(base: Color(0xFF1C1520), mesh: [Color(0x6669336D), Color(0x553E7CB8)]),
      CoverPalette(base: Color(0xFF141C26), mesh: [Color(0x6627687A), Color(0x557A4A27)]),
    ],
    scrimColor: Color(0x70000000),
    minImages: 4,
  );

  /// 按 seed 取背景配色。
  CoverPalette paletteFor(int seed) =>
      palettes[seed.abs() % palettes.length];

  /// 754 P4：模板实际引用的素材图位数（按需加载依据；越界循环回绕）。
  int get imageSlotCount {
    var maxIndex = 0;
    for (final s in slots) {
      if (s.imageIndex > maxIndex) maxIndex = s.imageIndex;
    }
    return maxIndex + 1;
  }

  /// 「跟随主题」配色：底色压暗的主色 + 两档同色相 mesh。
  static CoverPalette paletteFromAccent(Color accent) => CoverPalette(
        base: Color.fromARGB(
          255,
          (accent.r * 255 * 0.22).round(),
          (accent.g * 255 * 0.22).round(),
          (accent.b * 255 * 0.26).round(),
        ),
        mesh: [
          accent.withValues(alpha: 0.55),
          accent.withValues(alpha: 0.32),
        ],
      );

  /// 随机背景 seed（「换一批」联动换色）。
  static int newSeed([Random? random]) =>
      (random ?? Random()).nextInt(1 << 31);
}
