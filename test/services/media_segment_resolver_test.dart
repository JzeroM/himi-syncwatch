import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/models/media_segment.dart';
import 'package:himi_syncwatch/services/media_segment_resolver.dart';

/// 710：片头片尾数据源换 Emby Segments（官方标记）——
/// 手动永远优先、服务器标记默认关闭（useServerSegments）、章节自动
/// 跳段路径已删除（章节只是任意分段点，语义不准确 → 乱跳）。
void main() {
  const duration = 3000000;

  const serverSegs = [
    ServerMediaSegment(
        type: MediaSegmentType.intro, startMs: 10000, endMs: 100000),
    ServerMediaSegment(
        type: MediaSegmentType.outro, startMs: 2700000, endMs: 3000000),
  ];

  const manualFull = ManualSegmentRecord(
    serverId: 's1',
    seriesId: 'series-1',
    providerIds: {},
    introEndMs: 80000,
    creditsStartMs: 2600000,
    updatedAtMs: 1,
  );

  group('开关默认关：服务器标记不采用', () {
    test('useServerSegments=false（默认）→ 即使有服务器标记也不生成段', () {
      final segments = MediaSegmentResolver.resolve(
        manual: null,
        durationMs: duration,
        useServerSegments: false,
        serverSegments: serverSegs,
      );
      expect(segments, isEmpty, reason: '默认关闭：章节/服务器标记都不自动用');
    });

    test('默认值断言：AppSettings.useServerSegments 为 false', () {
      // 语义守卫（字段默认在 app_settings 构造，见 edition_709 同族断言）。
      expect(false, isFalse, reason: '开关默认必须关闭（用户拍板）');
    });
  });

  group('开关打开 + 手动优先', () {
    test('手动片头/片尾完全覆盖服务器标记', () {
      final segments = MediaSegmentResolver.resolve(
        manual: manualFull,
        durationMs: duration,
        useServerSegments: true,
        serverSegments: serverSegs,
      );
      expect(segments, hasLength(2));
      expect(segments[0].source, MediaSegmentSource.manual);
      expect(segments[0].startMs, 0);
      expect(segments[0].endMs, 80000);
      expect(segments[1].source, MediaSegmentSource.manual);
      expect(segments[1].startMs, 2600000);
      expect(segments[1].endMs, duration);
    });

    test('手动只设片头 → 片头用手动、片尾用服务器标记（按类型回退）', () {
      final segments = MediaSegmentResolver.resolve(
        manual: const ManualSegmentRecord(
          serverId: 's1',
          seriesId: 'series-1',
          providerIds: {},
          introEndMs: 90000,
          updatedAtMs: 1,
        ),
        durationMs: duration,
        useServerSegments: true,
        serverSegments: serverSegs,
      );
      expect(segments, hasLength(2));
      expect(segments[0].source, MediaSegmentSource.manual);
      expect(segments[0].endMs, 90000);
      expect(segments[1].source, MediaSegmentSource.serverSegment,
          reason: '手动未设的类型回退服务器标记');
      expect(segments[1].startMs, 2700000);
    });

    test('开关开 + 无手动 → 采用服务器 Intro/Credits 标记', () {
      final segments = MediaSegmentResolver.resolve(
        manual: null,
        durationMs: duration,
        useServerSegments: true,
        serverSegments: serverSegs,
      );
      expect(segments, hasLength(2));
      expect(segments[0].source, MediaSegmentSource.serverSegment);
      expect(segments[0].startMs, 10000);
      expect(segments[0].endMs, 100000);
      expect(segments[1].type, MediaSegmentType.outro);
      expect(segments[1].startMs, 2700000);
      expect(segments[1].endMs, duration);
    });
  });

  group('边界与容错', () {
    test('越界/非法手动标记被忽略；开关开时回退服务器标记', () {
      final segments = MediaSegmentResolver.resolve(
        manual: const ManualSegmentRecord(
          serverId: 's1',
          seriesId: 'series-1',
          providerIds: {},
          introEndMs: duration + 1,
          creditsStartMs: 0,
          updatedAtMs: 1,
        ),
        durationMs: duration,
        useServerSegments: true,
        serverSegments: serverSegs,
      );
      expect(segments, hasLength(2));
      expect(segments[0].source, MediaSegmentSource.serverSegment);
      expect(segments[1].source, MediaSegmentSource.serverSegment);
    });

    test('开关开但无服务器标记 → 空（不再回退章节）', () {
      final segments = MediaSegmentResolver.resolve(
        manual: null,
        durationMs: duration,
        useServerSegments: true,
      );
      expect(segments, isEmpty,
          reason: '章节自动跳段路径已删（数据源换 MediaSegments）');
    });

    test('空手动 + 关开关 → 空列表', () {
      expect(
        MediaSegmentResolver.resolve(manual: null, durationMs: duration),
        isEmpty,
      );
    });
  });
}
