import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 775：Windows 边缘缩放修复守卫（FlutterView 子窗边缘穿透）。
///
/// 真因（767 无边框经典坑）：客户区=整窗后 FlutterView 子窗铺满窗口，
/// 鼠标命中全被子窗以 HTCLIENT 拿走——父窗 FramelessHitTest 的 7px
/// 八向缩放带**从未触发**（自 767 起边缘拉伸失效）。修法：子窗在边缘
/// 带返回 HTTRANSPARENT（命中链下行到父窗 → HTLEFT/HTTOP… → 原生缩放
/// 循环），其余区域照常 HTCLIENT（Flutter 输入零影响）。
void main() {
  final src = File('windows/runner/win32_window.cpp').readAsStringSync();

  group('775 子窗边缘穿透', () {
    test('边缘带内 HTTRANSPARENT，其余 HTCLIENT（原过程转发）', () {
      expect(src, contains('ChildEdgeResizeWndProc'),
          reason: '子窗命中过程（边缘穿透）');
      expect(src, contains('HTTRANSPARENT'),
          reason: '边缘带穿透给父窗命中测试');
      expect(src, contains('CallWindowProc'),
          reason: '其余消息原样转发（Flutter 输入零影响）');
    });

    test('挂接在 SetChildContent（只挂一次）', () {
      final fn = src.substring(src.indexOf('void Win32Window::SetChildContent'));
      expect(fn, contains('GWLP_WNDPROC'),
          reason: '子窗创建处挂接 GWLP_WNDPROC');
      expect(fn, contains('ChildEdgeResizeWndProc'));
    });

    test('边缘带判定与 FramelessHitTest 配对（同 7px/DPI 换算/早退）', () {
      expect(src, contains('InResizeEdgeBand'));
      // 两处都用同款 DPI 换算的 7px 带宽。
      final dpiUses = RegExp('MulDiv\\(7').allMatches(src).length;
      expect(dpiUses, greaterThanOrEqualTo(2),
          reason: '子窗穿透带与 FramelessHitTest 同宽（DPI 换算）');
      // 早退条件配对：最大化 / 无 WS_THICKFRAME（全屏）不穿透不缩放。
      final helper = src.substring(src.indexOf('bool InResizeEdgeBand'));
      expect(helper, contains('IsZoomed'), reason: '最大化禁用缩放带');
      expect(helper, contains('WS_THICKFRAME'),
          reason: '全屏（无 THICKFRAME）禁用缩放带');
    });

    test('FramelessHitTest 本体不回退（767 守卫语义仍在）', () {
      for (final h in [
        'HTTOPLEFT',
        'HTTOPRIGHT',
        'HTBOTTOMLEFT',
        'HTBOTTOMRIGHT',
        'HTLEFT',
        'HTRIGHT',
        'HTTOP',
        'HTBOTTOM',
      ]) {
        expect(src, contains(h), reason: '缺 $h 命中');
      }
    });
  });
}
