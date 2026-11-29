import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 698 N79 回归守卫：
/// 1. 导出运行日志：桌面走 FilePicker 另存为（share_plus 桌面分享面板无
///    「存到磁盘」），Windows 并入 Qt 播放器日志（overlay-diag 诊断）。
/// 2. 安卓原生播放器：锁定态媒体徽章行随其他控件一起隐藏。
void main() {
  final logService =
      File('lib/services/log_service.dart').readAsStringSync();
  final nativePlayer = File(
      'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/NativePlayerScreenView.kt')
      .readAsStringSync();

  test('导出日志：桌面另存为 + Windows 并入 Qt 日志', () {
    expect(logService, contains('FilePicker.platform.saveFile'),
        reason: '桌面用另存为对话框，不再依赖 share_plus 分享面板');
    expect(logService, contains('himi_qt_player.log'),
        reason: 'Windows 导出并入 Qt 播放器日志（overlay-diag 在里面）');
    expect(logService, contains('showAppToast(context, \'日志已保存'),
        reason: '保存成功给用户可见路径提示');
  });

  test('安卓：锁定态隐藏媒体徽章行', () {
    expect(nativePlayer, contains('|| lastState.locked'),
        reason: 'updateMediaBadges 空徽章判空加 locked 条件');
    // 锁定分支内显式 GONE（即时隐藏，不等 5s 徽章刷新节拍）。
    final idx = nativePlayer.indexOf('if (!tv && state.locked)');
    expect(idx, greaterThan(0));
    final block =
        nativePlayer.substring(idx, (idx + 900).clamp(0, nativePlayer.length));
    expect(block, contains('mediaBadgeRow.visibility = GONE'));
  });
}