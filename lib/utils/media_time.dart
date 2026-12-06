/// 703e A3：媒体时间格式化（继续观看卡时间徽章等）。
///
/// 通用规则：不足 1 小时 `mm:ss`；≥1 小时 `h:mm:ss`。
String formatWatchTime(int ms) {
  final total = ms < 0 ? 0 : ms ~/ 1000;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}
