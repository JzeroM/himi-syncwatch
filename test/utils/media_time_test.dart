import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/utils/media_time.dart';

void main() {
  group('formatWatchTime（703e A3 时间徽章）', () {
    test('不足 1 小时 mm:ss', () {
      expect(formatWatchTime(0), '00:00');
      expect(formatWatchTime(5000), '00:05');
      expect(formatWatchTime(175000), '02:55');
      expect(formatWatchTime(21 * 60000 + 17000), '21:17');
    });

    test('≥1 小时 h:mm:ss', () {
      expect(formatWatchTime(3600000), '1:00:00');
      expect(formatWatchTime(3600000 + 2 * 60000 + 3000), '1:02:03');
    });

    test('负值/异常按 0 处理', () {
      expect(formatWatchTime(-1), '00:00');
    });
  });
}
