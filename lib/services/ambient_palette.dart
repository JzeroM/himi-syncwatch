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
library;

import 'package:flutter/material.dart';

/// 带色默认底（规格 4：深灰蓝，取不到色兜底——不是纯黑）。
const Color kAmbientBase = Color(0xFF14171C);

/// 卡片浮起白纱（规格 3）：叠在非弹层玻璃面上，6% 白纱在任意底上
/// 净提亮明度约 +4~6%，卡片从画布上浮起（GlassContainer 统一施加）。
const Color kCardLiftVeil = Color(0x0FFFFFFF);

/// 全页画布色（规格 1）：明度钳 0.13~0.17、饱和钳 0.15~0.25
/// （只留色调不留鲜艳感，且饱和过低时补一点色感）。
Color ambientTint(Color source) {
  final hsl = HSLColor.fromColor(source);
  return hsl
      .withLightness(hsl.lightness.clamp(0.13, 0.17))
      .withSaturation(hsl.saturation.clamp(0.15, 0.25))
      .toColor();
}

/// 顶部加强区色（规格 2）：同色相/同饱和，明度提到 0.22（20~24% 中值）。
Color ambientBoost(Color tint) {
  final hsl = HSLColor.fromColor(tint);
  return hsl.withLightness(0.22).toColor();
}

/// 卡片浮起色（规格 3）：画布明度 +0.05（4~6% 中值）——给需要实色
/// 卡面的场景用（玻璃面走 [kCardLiftVeil] 白纱）。
Color ambientCardColor(Color tint) {
  final hsl = HSLColor.fromColor(tint);
  return hsl.withLightness((hsl.lightness + 0.05).clamp(0.0, 1.0)).toColor();
}

/// 背景渐变（规格 2）：顶部加强色 → 35% 处回到全页画布色 → 以下
/// 保持画布色（回到色调，不是回到黑色）。
Gradient ambientGradient(Color tint) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [ambientBoost(tint), tint, tint],
      stops: const [0.0, 0.35, 1.0],
    );
