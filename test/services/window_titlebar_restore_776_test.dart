import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 776：Windows 原生标题栏复活修复守卫（真机：悬停窗口按钮时标题带变灰）。
///
/// 取证：y0..43 平灰 183 + 左 46px 深条（= 窗口标题 "HIMI" 的文字位）
/// ——DWM 标准标题栏被画了出来。三个根因链：
/// 1. `WM_NCCALCSIZE` 的 wParam 可能是 FALSE(0)（超时/延迟初始化）——
///    767 只处理 TRUE 分支，0 分支客户区未强制整窗；
/// 2. 微软文档：WM_NCCALCSIZE 效果**直到重算才可见**，否则初始视图
///    仍是「标准框 + 扩展边」；
/// 3. `DwmExtendFrameIntoClientArea{-1}` 会把标准标题画进窗口边缘。
void main() {
  final win32 = File('windows/runner/win32_window.cpp').readAsStringSync();
  final flutterWin =
      File('windows/runner/flutter_window.cpp').readAsStringSync();

  group('776 标题栏复活修复', () {
    test('WM_NCCALCSIZE 两种 wParam 都强制整窗客户区', () {
      // wParam==TRUE 分支（NCCALCSIZE_PARAMS）。
      expect(win32, contains('NCCALCSIZE_PARAMS'));
      // wParam==FALSE 分支（RECT*，客户区坐标）也必须整窗。
      final seg = win32.substring(
          win32.indexOf('case WM_NCCALCSIZE:'),
          win32.indexOf('case WM_NCHITTEST:'));
      expect(seg, contains('reinterpret_cast<RECT*>(lparam)'),
          reason: 'wParam=0 分支必须显式整窗（否则标题栏复活）');
      expect(seg, contains('rect->left = 0'));
      expect(seg, contains('rect->top = 0'));
    });

    test('OnCreate 一次性 FRAMECHANGED（文档「直到重算才生效」正解）', () {
      expect(
          RegExp(r'776[\s\S]{0,900}SWP_FRAMECHANGED').hasMatch(flutterWin),
          isTrue,
          reason: '创建后必须强制重算一次非客户区');
    });

    test('WM_NCACTIVATE 保持短路（不得逐次激活重算）', () {
      expect(
          RegExp(r'case WM_NCACTIVATE:[\s\S]{0,400}return 1;')
              .hasMatch(flutterWin),
          isTrue);
      final seg = flutterWin.substring(
          flutterWin.indexOf('case WM_NCACTIVATE:'),
          flutterWin.indexOf('case WM_TIMER:'));
      expect(seg, isNot(contains('SetWindowPos')),
          reason: '激活链不做重算（防抖动）');
    });

    test('767 既有守卫语义不回退', () {
      expect(win32, contains('FramelessHitTest'));
      expect(win32, contains('mi.rcWork'));
      expect(win32, contains(r'rgrc[0]'));
    });
  });
}
