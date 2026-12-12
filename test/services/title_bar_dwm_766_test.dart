import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 766：标题栏 HIMI 化守卫。
///
/// 背景：Windows 系统标题栏（灰白/跟系统浅色）压在深色玻璃 UI 上「太违和」
/// （用户反馈）。拍板方案 A：保留系统三钮/拖拽/贴靠布局，用 DWM 调色把
/// 标题栏融入 HIMI——恒深色 immersive + Win11 DWMWA_CAPTION/TEXT/BORDER
/// 三色（近黑底/白字/深灰边框）。
///
/// 两个窗口都要调（Flutter 主窗 runner + Qt 播放窗），**色值必须一致**，
/// 否则双窗并排两种标题栏色。本测试钉死：
/// 1. 两文件都含三色属性调用 + 恒深色（不再跟随系统浅色）；
/// 2. 三个 COLORREF 常量两文件同值。
void main() {
  final runner =
      File('windows/runner/win32_window.cpp').readAsStringSync();
  final qt = File('native/windows_qt_player/src/mpv_window.cpp')
      .readAsStringSync();

  Map<String, String> colorConsts(String src) {
    final out = <String, String>{};
    for (final name in [
      'kHimiCaptionColor',
      'kHimiCaptionTextColor',
      'kHimiCaptionBorderColor',
    ]) {
      final m = RegExp('constexpr DWORD $name = (0x[0-9A-Fa-f]+);')
          .firstMatch(src);
      if (m == null) fail('$name 常量缺失');
      out[name] = m.group(1)!.toLowerCase();
    }
    return out;
  }

  test('两窗口标题栏三色属性 + 恒深色 immersive', () {
    for (final e in {'runner(win32_window)': runner, 'qt(mpv_window)': qt}
        .entries) {
      final src = e.value;
      expect(src, contains('DWMWA_CAPTION_COLOR'),
          reason: '${e.key} 缺标题栏底色调用');
      expect(src, contains('DWMWA_TEXT_COLOR'),
          reason: '${e.key} 缺标题栏文字色调用');
      expect(src, contains('DWMWA_BORDER_COLOR'),
          reason: '${e.key} 缺窗口边框色调用');
      // 恒深色：TRUE 字面量设 immersive（跟随系统浅色 = 违和根因）。
      expect(src, contains('DWMWA_USE_IMMERSIVE_DARK_MODE'),
          reason: '${e.key} 缺深色 immersive');
      expect(RegExp(r'(enable_dark_mode|dark)\s*=\s*TRUE').hasMatch(src),
          isTrue, reason: '${e.key} 必须恒开深色（不跟系统浅色）');
    }
  });

  test('runner 与 Qt 播放窗三色 COLORREF 同值（双窗并排不许两色）', () {
    expect(colorConsts(runner), equals(colorConsts(qt)));
  });

  test('色值 = 近黑底/白字/深灰边框（#121216 / #FFFFFF / #2A2A32）', () {
    final c = colorConsts(runner);
    expect(c['kHimiCaptionColor'], '0x00161212');
    expect(c['kHimiCaptionTextColor'], '0x00ffffff');
    expect(c['kHimiCaptionBorderColor'], '0x00322a2a');
  });

  test('Qt 侧 attach 后调用 applyHimiTitleBar（挂点不丢）', () {
    expect(qt, contains('applyHimiTitleBar(host_hwnd_)'));
  });
}
