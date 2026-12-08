import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 710：Windows 播放器左下角剧集 Logo 要**跟随控件一起自动隐藏**。
///
/// ## 现象（用户真机反馈）
///
/// 控件 5s 自动隐藏后，左下角的剧集标识图（Logo）仍然挂在画面上。
///
/// ## 根因
///
/// Flutter 侧 logo 在底部控制条的 Column 内，天然随控件显隐；Qt 侧
/// `EpisodeLogo.qml` 是独立悬浮 Item，`visible` 只看 `logoUrl`/`isRoom`，
/// 与 `playerState.controlsVisible` 无关 → 控件隐藏后 logo 不消失。
///
/// ## 修法（对齐 BottomBar/TopBar 模式）
///
/// - `opacity: playerState.controlsVisible ? 1 : 0` + `Behavior` 200ms
///   淡入淡出（`Theme.controlsFadeMs`）；
/// - `visible: logoReady && opacity > 0`（对齐 BottomBar 的
///   `visible: opacity > 0`）；
/// - `source` 绑 `logoReady` 而非 `visible`——隐藏期图片不卸载，恢复
///   显示即刻呈现（无重新解码闪烁）。
void main() {
  String read(String p) => File(p).readAsStringSync();

  String codeOnly(String s) => s
      .split('\n')
      .where((l) {
        final t = l.trimLeft();
        return !t.startsWith('//') && !t.startsWith('*');
      })
      .join('\n');

  late String logo;

  setUpAll(() {
    logo = codeOnly(read('native/windows_qt_player/src/qml/EpisodeLogo.qml'));
  });

  group('EpisodeLogo 跟随控件显隐（710）', () {
    test('1.1 opacity 绑定 controlsVisible', () {
      expect(logo, contains('opacity: playerState.controlsVisible ? 1 : 0'));
    });

    test('1.2 有 Behavior 淡入淡出（与 BottomBar/TopBar 同节奏）', () {
      expect(logo, contains('Behavior on opacity'));
      expect(logo, contains('Theme.controlsFadeMs'));
    });

    test('1.3 visible = 数据条件 && opacity > 0', () {
      expect(logo, contains('visible: logoReady && opacity > 0'));
      // 数据条件（logoUrl + 非房间）保留。
      expect(logo, contains('playerState.logoUrl'));
      expect(logo, contains('!playerState.isRoom'));
    });

    test('1.4 source 绑数据条件而非 visible（隐藏期不卸载图片）', () {
      expect(logo, contains('source: root.logoReady ? playerState.logoUrl : ""'));
      expect(logo, isNot(contains('source: root.visible')));
    });

    test('1.5 Overlay 仍挂载 EpisodeLogo（锚点不动）', () {
      final overlay =
          codeOnly(read('native/windows_qt_player/src/qml/Overlay.qml'));
      expect(overlay, contains('EpisodeLogo {'));
      expect(overlay, contains('anchors.bottom: bottomBar.top'));
    });
  });
}
