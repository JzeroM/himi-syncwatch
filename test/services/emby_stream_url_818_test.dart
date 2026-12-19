import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/emby_service.dart';

/// 818：公益服（予初 yuchu.tv 等）强制要求 `/Videos/{id}/stream` 带
/// `MediaSourceId`，缺失返回 `400 {"error":"MediaSourceId is required"}`
/// → mpv 打不开 → 一直转圈后退出播放器。
///
/// 修复：`getStreamUrl` 有 id 时必带；`resolvePlayTarget` 无 id 时先解析
/// 该 item 的首个媒体源 id 再拼。本测试锁定 URL 拼装形状。
void main() {
  EmbyService newService({String serverUrl = 'https://yuchu.tv'}) {
    final s = EmbyService()
      ..configure(
        serverUrl: serverUrl,
        accessToken: 'tok',
        userId: 'user-1',
        serverId: 'srv-1',
      );
    return s;
  }

  group('818 getStreamUrl：MediaSourceId 拼装', () {
    test('有 mediaSourceId → static + MediaSourceId（普通播放）', () {
      final url =
          newService().getStreamUrl('478731', mediaSourceId: 'ms-abc');
      expect(url, contains('/Videos/478731/stream?'));
      expect(url, contains('static=true'));
      expect(url, contains('MediaSourceId=ms-abc'));
      // 必须是最后一个参数，不能出现尾随 '&'。
      expect(url.endsWith('MediaSourceId=ms-abc'), isTrue);
    });

    test('有 mediaSourceId + 字幕流 → 三个参数齐全', () {
      final url = newService().getStreamUrl(
        '478731',
        mediaSourceId: 'ms-1',
        subtitleStreamIndex: 3,
      );
      expect(url, contains('SubtitleStreamIndex=3'));
      expect(url, contains('SubtitleMethod=HlsEmbed'));
      expect(url, contains('MediaSourceId=ms-1'));
      expect(url, isNot(contains('static=true')),
          reason: '带字幕转码路径不带 static');
    });

    test('空字符串 mediaSourceId 视为缺失（不会拼出 MediaSourceId=）', () {
      final url = newService().getStreamUrl('478731', mediaSourceId: '');
      expect(url, isNot(contains('MediaSourceId=')));
    });
  });

  group('818 真实场景 URL 形状', () {
    test('带 id 的最终 URL 与服务器要求一致（予初实测可用）', () {
      final url = newService()
          .getStreamUrl('478731', mediaSourceId: 'dd5408a0343c4b7fafad6c285c3f9e35');
      // 实测该组合返回 302 → 206 video/x-matroska；缺它则 400。
      expect(
        url,
        'https://yuchu.tv/Videos/478731/stream?static=true'
        '&MediaSourceId=dd5408a0343c4b7fafad6c285c3f9e35',
      );
    });

    test('反代线路：取流走 mediaUrl（主线路），仍带 MediaSourceId', () {
      final s = EmbyService()
        ..configure(
          serverUrl: 'https://proxy.example',
          mediaUrl: 'https://yuchu.tv',
          accessToken: 'tok',
          userId: 'user-1',
          serverId: 'srv-1',
        );
      final url = s.getStreamUrl('478731', mediaSourceId: 'ms-1');
      expect(url, startsWith('https://yuchu.tv/Videos/'));
      expect(url, contains('MediaSourceId=ms-1'));
    });
  });
}
