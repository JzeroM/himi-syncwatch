import 'package:himi_syncwatch/models/media_segment.dart';

/// 将手动标记与**服务器官方片头片尾标记**（Emby Segments API）合并为
/// 可跳过片段。
///
/// 709 换数据源：此前用章节 marker（`introstart/creditsstart` 等）当
/// 片头片尾——语义不准确（章节本质是任意分段点），真机出现「开头/近
/// 结尾乱跳」。同类软件（Emby/Jellyfin/Infuse 官方客户端）读的都是
/// `GET /Items/{id}/Segments`（Type=Intro/Credits），本 resolver 对齐。
///
/// 优先级（用户拍板）：
/// 1. **手动标记永远优先**（按类型覆盖：手动片头覆盖 Intro、手动片尾
///    覆盖 Credits）；
/// 2. 手动未设置的类型，仅当 `useServerSegments`（默认关）打开时才采用
///    服务器标记；
/// 3. 章节自动跳段路径**已删除**（章节只留给手动跳章语义）。
class MediaSegmentResolver {
  MediaSegmentResolver._();

  static List<MediaSegment> resolve({
    required ManualSegmentRecord? manual,
    required int durationMs,
    bool useServerSegments = false,
    List<ServerMediaSegment> serverSegments = const [],
  }) {
    final segments = <MediaSegment>[];

    // ── 片头 ──
    final manualIntro = manual?.introEndMs;
    if (manualIntro != null &&
        manualIntro > 0 &&
        (durationMs <= 0 || manualIntro < durationMs)) {
      final segment = MediaSegment(
        type: MediaSegmentType.intro,
        startMs: 0,
        endMs: manualIntro,
        source: MediaSegmentSource.manual,
      );
      if (segment.isValid(durationMs)) {
        segments.add(_clamp(segment, durationMs));
      }
    } else if (useServerSegments) {
      // 手动未设 + 开关开 → 服务器 Intro 标记（可能多段，全取）。
      for (final s in serverSegments) {
        if (s.type != MediaSegmentType.intro) continue;
        final segment = MediaSegment(
          type: MediaSegmentType.intro,
          startMs: s.startMs,
          endMs: s.endMs,
          source: MediaSegmentSource.serverSegment,
        );
        if (segment.isValid(durationMs)) {
          segments.add(_clamp(segment, durationMs));
        }
      }
    }

    // ── 片尾 ──
    final manualCredits = manual?.creditsStartMs;
    if (manualCredits != null &&
        manualCredits > 0 &&
        durationMs > 0 &&
        manualCredits < durationMs) {
      final segment = MediaSegment(
        type: MediaSegmentType.outro,
        startMs: manualCredits,
        endMs: durationMs,
        source: MediaSegmentSource.manual,
      );
      if (segment.isValid(durationMs)) {
        segments.add(segment);
      }
    } else if (useServerSegments) {
      for (final s in serverSegments) {
        if (s.type != MediaSegmentType.outro) continue;
        final segment = MediaSegment(
          type: MediaSegmentType.outro,
          startMs: s.startMs,
          endMs: s.endMs,
          source: MediaSegmentSource.serverSegment,
        );
        if (segment.isValid(durationMs)) {
          segments.add(_clamp(segment, durationMs));
        }
      }
    }

    segments.sort((a, b) => a.startMs.compareTo(b.startMs));
    return segments;
  }

  static MediaSegment _clamp(MediaSegment segment, int durationMs) {
    if (durationMs <= 0) return segment;
    return segment.clampTo(durationMs);
  }
}
