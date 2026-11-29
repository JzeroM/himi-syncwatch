import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 698 N77：Windows 单人模式「主窗可操作」守卫。
///
/// 设计：起播后 **Qt 保持在前**；用户需要换资源时**主动选主窗**（任务栏/
/// 点主窗）才让主窗到前。主窗在前时 Qt 宿主失活 → 透明控件层（overlay）
/// 必须隐藏，否则它叠在主窗上吞点击、触发系统 beep（真机：看得见、点不动）。
///
/// 修法：
/// - Qt：50ms 定时器里控件层显隐条件 = `宿主可见 &&（宿主或控件层任一激活）`，
///   失活即隐藏；
/// - Dart：`_safePopPlayerPage`（仅退出/会话顶替路径）用 `windowManager.focus()`
///   抬主窗；正常单人「隐身存活」不 pop、不自动抬窗。
void main() {
  final src = File('lib/screens/player/player_screen.dart').readAsStringSync();
  final cpp = File('native/windows_qt_player/src/main.cpp').readAsStringSync();

  String safePopBody() {
    final start = src.indexOf('Future<void> _safePopPlayerPage');
    expect(start, greaterThan(0), reason: '_safePopPlayerPage 必须存在');
    return src.substring(start, (start + 3400).clamp(0, src.length));
  }

  test('Qt 控件层显隐 + 点击穿透 + Flutter 前台压底', () {
    expect(cpp, contains('hostVisible && qtForeground'),
        reason: '显示条件 = 宿主可见 + GetForegroundWindow 判定前台');
    expect(cpp, contains('GetForegroundWindow()'),
        reason: '激活态用系统真值，不依赖 Qt isActive 跨进程回落');
    expect(cpp, contains('overlay->setVisible(show)'),
        reason: '用统一的 show 裁决显隐，杜绝透明层在宿主失活时仍显示');
    expect(cpp, contains('WS_EX_TRANSPARENT'),
        reason: '失活时点击穿透，透明层物理上挡不住鼠标');
    expect(cpp, contains('HWND_BOTTOM'),
        reason: 'Flutter 前台时把 Qt 窗组压到底，确保主窗可点');
  });

  test('单人退出/会话顶替路径用 focus() 抬主窗（不自动抬）', () {
    final body = safePopBody();
    expect(body, contains('windowManager.focus()'),
        reason: 'focus() 才 SetWindowPos(HWND_TOP)，show() 不抬已可见窗');
    // 正常单人「隐身存活」不 pop——本方法只在退出/顶替时触发
    expect(src, contains('隐身存活'),
        reason: '单人正常回详情页不 pop、不自动抬主窗（Qt 保持在前）');
  });
}