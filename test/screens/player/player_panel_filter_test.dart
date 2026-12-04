import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/screens/player/player_screen.dart';

void main() {
  group('选集面板只显示当前季（700 拍板：飞牛/Emby 通用）', () {
    final episodes = [
      const EpisodeInfo(id: 's1e1', name: 'S1E1', season: 1, number: 1),
      const EpisodeInfo(id: 's1e2', name: 'S1E2', season: 1, number: 2),
      const EpisodeInfo(id: 's2e1', name: 'S2E1', season: 2, number: 1),
      const EpisodeInfo(id: 's2e2', name: 'S2E2', season: 2, number: 2),
    ];

    test('当前集在第一季 → 只留第一季下标', () {
      expect(PlayerScreen.panelEpisodeIndexes(episodes, 0), [0, 1]);
      expect(PlayerScreen.panelEpisodeIndexes(episodes, 1), [0, 1]);
    });

    test('当前集在第二季 → 只留第二季下标（切换后面板随季重建）', () {
      expect(PlayerScreen.panelEpisodeIndexes(episodes, 2), [2, 3]);
      expect(PlayerScreen.panelEpisodeIndexes(episodes, 3), [2, 3]);
    });

    test('未开播（无当前集）→ 全量', () {
      expect(PlayerScreen.panelEpisodeIndexes(episodes, -1), [0, 1, 2, 3]);
      expect(PlayerScreen.panelEpisodeIndexes(episodes, 99), [0, 1, 2, 3]);
      expect(PlayerScreen.panelEpisodeIndexes(const [], -1), isEmpty);
    });

    test('单季剧集 → 恒全量（过滤无损）', () {
      final oneSeason = episodes.sublist(0, 2);
      expect(PlayerScreen.panelEpisodeIndexes(oneSeason, 0), [0, 1]);
    });
  });
}
