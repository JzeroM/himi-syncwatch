import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 699：mpv HTTP(S) 流掉线自动重连配置守卫（源码固化）。
///
/// 【真机回归】网络流中途被掐线/转码停止 → ffmpeg 直接报 EOF →
/// `keep-open` 定格最后一帧 →「视频卡住不动，重新播放才可以」。
/// `stream-lavf-o=reconnect=1,reconnect_streamed=1,reconnect_delay_max=5`
/// 让 ffmpeg 静默重连掉线的 HTTP 连接，不再暴露成 EOF。
///
/// **不得开 `reconnect_at_eof`**：真播完的 EOF 会被无限重连。
void main() {
  const expected = 'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5';

  String read(String p) => File(p).readAsStringSync();

  group('mpv stream-lavf-o 自动重连', () {
    test('Qt 播放窗（mpv_window.cpp）配置重连', () {
      final src = read('native/windows_qt_player/src/mpv_window.cpp');
      expect(src, contains('stream-lavf-o'));
      expect(src, contains(expected));
    });

    test('安卓 himi_mpv_android 创建期 options 配置重连', () {
      final src = read('plugins/himi_mpv_android/lib/himi_mpv_android.dart');
      expect(src, contains('stream-lavf-o'));
      expect(src, contains(expected));
    });

    test('Windows himi_mpv_windows 两个 options map 都配置重连', () {
      final src = read('plugins/himi_mpv_windows/lib/himi_mpv_windows.dart');
      final count = 'stream-lavf-o'.allMatches(src).length;
      expect(count, greaterThanOrEqualTo(2),
          reason: 'buildWindowsMpvOptions 与 buildWindowsMpvTextureOptions 都要配');
      expect(src, contains(expected));
    });

    test('鸿蒙 HimiMpvOhosPlugin.ets 创建期 options 配置重连', () {
      final src = read(
          'plugins/himi_mpv_ohos/ohos/src/main/ets/components/plugin/HimiMpvOhosPlugin.ets');
      expect(src, contains('stream-lavf-o'));
      expect(src, contains(expected));
    });

    test('不得开 reconnect_at_eof（真 EOF 会无限重连）', () {
      // 剔除注释后判定（实现注释里会提到该选项名来解释「为什么不开」）。
      String codeOnly(String s) => s
          .split('\n')
          .where((l) {
            final t = l.trimLeft();
            return !t.startsWith('//') && !t.startsWith('*');
          })
          .join('\n');
      for (final p in [
        'native/windows_qt_player/src/mpv_window.cpp',
        'plugins/himi_mpv_android/lib/himi_mpv_android.dart',
        'plugins/himi_mpv_windows/lib/himi_mpv_windows.dart',
        'plugins/himi_mpv_ohos/ohos/src/main/ets/components/plugin/HimiMpvOhosPlugin.ets',
      ]) {
        expect(codeOnly(read(p)), isNot(contains('reconnect_at_eof')), reason: p);
      }
    });
  });
}
