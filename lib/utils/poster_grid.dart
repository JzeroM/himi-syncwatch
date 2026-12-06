int posterGridColumns({
  required double width,
  required bool tvMode,
  int? columns,
}) {
  final int target;
  if (columns != null) {
    target = columns;
  } else if (tvMode) {
    target = (width / 120).floor();
  } else if (width > 600) {
    // 703e B1：卡片紧凑化 -15%（对标 SenPlayer）——列更密、格更小。
    target = (width / 153).floor();
  } else {
    target = (width / 78).floor();
  }

  final maxFit = (width / 80).floor();
  final upper = tvMode ? 14 : (width > 600 ? 12 : 6);
  final cap = maxFit > upper ? upper : maxFit;
  return target.clamp(1, cap < 1 ? 1 : cap);
}
