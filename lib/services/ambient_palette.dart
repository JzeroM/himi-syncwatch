/// 700（背景修正）：沉浸式氛围背景的**纯色数学**（无 Flutter 组件依赖，
/// 单测直测；渲染层见 `widgets/artwork_ambient_background.dart`）。
///
/// 规格（用户拍板修正版）：
/// 1. **全页画布** = 图主色压暗：HSL 明度 13~17%、饱和 15~25%，
///    整个页面（含底部 Tab 区）统一铺这个色，它就是画布；
/// 2. **顶部加强区** = 屏高 0~35% 明度提到约 20~24%，向下渐变回
///    全页画布色——是回到色调，不是回到黑色；
/// 3. **卡片浮起** = 比底色亮（明度 +4~6%），从底色上浮；
/// 4. 取不到色 → 带色默认底（深灰蓝），不用纯黑。
/// 5.（702 a′）渐变改 example 同构**对角三停靠**：顶部加强色 → 45% 画布色
///    → 右下微光色（明度 +0.05 / 色相 +12°）。明暗与色相全程低频摆动，
///    导航水滴的玻璃折射有内容可扭（原「底部 65% 纯平」是折射隐形根因）。
///
/// 795：新增**亮色系**档（`brightness: Brightness.light`）——极浅低饱和
/// 海报氛围（画布明度 0.92~0.95、饱和 0.04~0.10），顶部加强区略深
/// （0.87），保证深色文字在任意海报氛围上都有足够对比度。
library;

import 'package:flutter/material.dart';

/// 带色默认底（规格 4：深灰蓝，取不到色兜底——不是纯黑）。
const Color kAmbientBase = Color(0xFF14171C);

/// 795：亮色系默认底（浅灰蓝）。
const Color kAmbientBaseLight = Color(0xFFC6D8F0);

/// 卡片浮起白纱（规格 3）：叠在非弹层玻璃面上，6% 白纱在任意底上
/// 净提亮明度约 +4~6%，卡片从画布上浮起（GlassContainer 统一施加）。
const Color kCardLiftVeil = Color(0x0FFFFFFF);

/// 全页画布色（规格 1）：明度钳 0.13~0.17、饱和钳 0.15~0.25
/// （只留色调不留鲜艳感，且饱和过低时补一点色感）。
///
/// 795：`brightness == light` 时改为浅色档（明度 0.92~0.95、饱和 0.04~0.10）。
Color ambientTint(Color source, {Brightness brightness = Brightness.dark}) {
  final hsl = HSLColor.fromColor(source);
  if (brightness == Brightness.light) {
    // 798：再推一档色度（亮色背景不再偏白）：保留源图色相，
    // 明度 0.78~0.82、饱和 0.40~0.58，文字对比度由深色文字档兜底。
    return hsl
        .withLightness(hsl.lightness.clamp(0.78, 0.82))
        .withSaturation(hsl.saturation.clamp(0.40, 0.58))
        .toColor();
  }
  return hsl
      .withLightness(hsl.lightness.clamp(0.13, 0.17))
      .withSaturation(hsl.saturation.clamp(0.15, 0.25))
      .toColor();
}

/// 顶部加强区色（规格 2）：同色相/同饱和，明度提到 0.22（20~24% 中值）。
Color ambientBoost(Color tint, {Brightness brightness = Brightness.dark}) {
  final hsl = HSLColor.fromColor(tint);
  if (brightness == Brightness.light) {
    // 亮色：顶部加强区更带色（明度 0.73；饱和钳 0.32~0.48 护文字对比）。
    return hsl
        .withLightness(0.73)
        .withSaturation(hsl.saturation.clamp(0.32, 0.48))
        .toColor();
  }
  return hsl.withLightness(0.22).toColor();
}

/// 卡片浮起色（规格 3）：画布明度 +0.05（4~6% 中值）——给需要实色
/// 卡面的场景用（玻璃面走 [kCardLiftVeil] 白纱）。
Color ambientCardColor(Color tint, {Brightness brightness = Brightness.dark}) {
  final hsl = HSLColor.fromColor(tint);
  if (brightness == Brightness.light) {
    return hsl.withLightness((hsl.lightness - 0.04).clamp(0.0, 1.0)).toColor();
  }
  return hsl.withLightness((hsl.lightness + 0.05).clamp(0.0, 1.0)).toColor();
}

/// 底部微光色（702 a′）：明度 +0.05、色相 +12°——给底部导航区的玻璃
/// 折射/放大留低频光学变化（example 暗版渐变同构：明暗与色相全程摆动）。
Color ambientGlow(Color tint, {Brightness brightness = Brightness.dark}) {
  final hsl = HSLColor.fromColor(tint);
  if (brightness == Brightness.light) {
    return hsl
        .withLightness((hsl.lightness + 0.035).clamp(0.0, 0.93))
        .withHue((hsl.hue + 12) % 360)
        .toColor();
  }
  return hsl
      .withLightness((hsl.lightness + 0.05).clamp(0.0, 1.0))
      .withHue((hsl.hue + 12) % 360)
      .toColor();
}

/// 背景渐变（702 a′，example 同构对角三停靠）：顶部加强色（规格 2 保留）
/// → 45% 处回全页画布色 → 右下微光色。回到色调不是黑色；底部不再纯平，
/// 玻璃折射（导航水滴）有明暗/色相可扭。
Gradient ambientGradient(
  Color tint, {
  Brightness brightness = Brightness.dark,
}) =>
    LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        ambientBoost(tint, brightness: brightness),
        tint,
        ambientGlow(tint, brightness: brightness),
      ],
      stops: const [0.0, 0.45, 1.0],
    );
