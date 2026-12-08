import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;

/// 桌面形态（Windows/macOS/Linux）。
bool get isDesktopPlatform =>
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.linux;

/// 海报网格列数（纯函数）。
///
/// [desktop] 708 桌面大卡：宽度 ÷200（1200 宽≈6 列、1920 宽≈9 列），
/// 手机/TV 保持 ÷153/÷120 现状。
int posterGridColumns({
  required double width,
  required bool tvMode,
  int? columns,
  bool desktop = false,
}) {
  final int target;
  if (columns != null) {
    target = columns;
  } else if (tvMode) {
    target = (width / 120).floor();
  } else if (width > 600) {
    // 703e B1：卡片紧凑化 -15%（对标 SenPlayer）——列更密、格更小。
    // 708：桌面改大卡（÷200），封面看得清。
    target = (width / (desktop ? 200 : 153)).floor();
  } else {
    target = (width / 78).floor();
  }

  final maxFit = (width / 80).floor();
  final upper = tvMode ? 14 : (width > 600 ? (desktop ? 10 : 12) : 6);
  final cap = maxFit > upper ? upper : maxFit;
  return target.clamp(1, cap < 1 ? 1 : cap);
}
