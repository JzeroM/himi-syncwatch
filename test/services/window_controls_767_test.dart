import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/window_controls.dart';

/// 767：Windows 无边框自绘标题条守卫。
///
/// 背景：用户诉求「自绘玻璃标题条要和侧边栏连接」——系统标题栏与侧边栏
/// 玻璃柱之间有结构性割裂（平色条 + 8px 缝 + 圆角柱三段断开）。方案：
/// runner 裁掉原生标题栏（NCCALCSIZE 整窗客户区），Flutter 自绘标题条
/// 与侧边栏玻璃合成一块 ⌐ 形连体玻璃。
///
/// 本测试钉死：
/// 1. Win32 无边框命中方（NCCALCSIZE/NCHITTEST/GETMINMAXINFO 兜底 + 边缘
///    缩放带 + 最大化 rcWork 钳制）；
/// 2. window_manager 插件链分工（GETMINMAXINFO 两方叠加——setMinimumSize
///    的 ptMinTrackSize 不被 runner 短路掐掉）；
/// 3. `himi/window_controls` 通道与五个方法名（Dart/C++ 两侧一致）。
void main() {
  final runner = File('windows/runner/win32_window.cpp').readAsStringSync();
  final flutterWin =
      File('windows/runner/flutter_window.cpp').readAsStringSync();
  final dart = File('lib/services/window_controls.dart').readAsStringSync();

  group('767 Win32 无边框命中方', () {
    test('NCCALCSIZE：整窗客户区 + 最大化 rcWork 钳制（防盖任务栏）', () {
      expect(runner, contains('case WM_NCCALCSIZE:'));
      expect(runner, contains('mi.rcWork'),
          reason: '最大化必须按显示器工作区钳制（无边框经典坑）');
      expect(runner, contains('rgrc[0]'),
          reason: '客户区写入 rgrc[0]（入参=新窗口矩形）');
      // rgrc[1] 是动前旧矩形——绝不能拿它当新矩形（拖拽缩放会跳动）。
      expect(runner, isNot(contains('rgrc[0] = params->rgrc[1]')),
          reason: '禁止把客户区钉在旧矩形上（缩放跳动）');
    });

    test('NCHITTEST：边缘缩放带八向命中 + DPI 换算 + 全屏/最大化豁免', () {
      expect(runner, contains('case WM_NCHITTEST:'));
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
        expect(runner, contains(h), reason: '缺 $h 命中');
      }
      expect(runner, contains('FramelessHitTest'),
          reason: '命中测试抽成独立函数');
      // DPI 换算（Win32 物理像素 = 逻辑×dpr，694 教训）。
      expect(runner, contains('FlutterDesktopGetDpiForMonitor'),
          reason: '边缘带宽度必须按 DPI 换算');
      // 最大化禁用缩放（IsZoomed → HTCLIENT）。
      expect(RegExp(r'IsZoomed\(hwnd\)\)[\s\S]{0,80}HTCLIENT').hasMatch(runner),
          isTrue, reason: '最大化时边缘缩放让位');
    });

    test('flutter_window：命中方在插件链后兜底（全屏让 window_manager 认领）',
        () {
      // NCCALCSIZE/NCHITTEST 必须在 HandleTopLevelWindowProc 之后 return
      // 到基类——先于插件会掐掉 window_manager 的全屏分支。
      final pluginChain = flutterWin.indexOf('HandleTopLevelWindowProc');
      final nccIndex = flutterWin.indexOf('case WM_NCCALCSIZE:');
      final nchIndex = flutterWin.indexOf('case WM_NCHITTEST:');
      expect(pluginChain, greaterThan(0), reason: '缺插件链调用');
      expect(nccIndex, greaterThan(pluginChain),
          reason: 'NCCALCSIZE 兜底必须在插件链之后');
      expect(nchIndex, greaterThan(pluginChain),
          reason: 'NCHITTEST 兜底必须在插件链之后');
    });

    test('GETMINMAXINFO：runner 先灌工作区再放行插件（min/max track 叠加）',
        () {
      // window_manager 无条件消费此消息写 ptMinTrackSize/ptMaxTrackSize
      // （main.dart setMinimumSize 依赖）——runner 不得短路返回。
      expect(RegExp(
              r'case WM_GETMINMAXINFO:[\s\S]*?Win32Window::MessageHandler[\s\S]*?break;')
          .hasMatch(flutterWin),
          isTrue,
          reason: 'GETMINMAXINFO 必须放行插件链（两方写不同字段）');
      expect(flutterWin, contains('ptMaxSize'),
          reason: '最大化几何（工作区）由 runner 灌入');
    });

    test('WM_NCACTIVATE：无边框回 1 防原生标题条闪现', () {
      expect(
          RegExp(r'case WM_NCACTIVATE:[\s\S]{0,600}return 1;')
              .hasMatch(flutterWin),
          isTrue, reason: '激活态必须短路原生标题栏绘制');
    });
  });

  group('767 himi/window_controls 通道', () {
    test('Dart/C++ 两侧通道名一致', () {
      expect(dart, contains("'himi/window_controls'"));
      expect(flutterWin, contains('"himi/window_controls"'),
          reason: 'C++ 注册名必须一致');
    });

    test('五个方法 + 状态事件两侧一致', () {
      const methods = [
        'startDrag',
        'toggleMaximize',
        'minimize',
        'close',
        'systemMenu',
        'onWindowStateChanged',
        // 768（C6）：焦点激活态推送（失焦玻璃减淡）。
        'onFocusChanged',
      ];
      for (final m in methods) {
        expect(dart, contains("'$m'"), reason: 'Dart 缺方法 $m');
        expect(flutterWin, contains('"$m"'), reason: 'C++ 缺方法 $m');
      }
    });

    test('C6：WM_ACTIVATE 推 onFocusChanged（Dart 侧 isFocused）', () {
      expect(RegExp(r'case WM_ACTIVATE:[\s\S]{0,160}NotifyFocusState')
          .hasMatch(flutterWin),
          isTrue, reason: 'WM_ACTIVATE 必须推焦点事件');
      expect(flutterWin, contains('WA_INACTIVE'),
          reason: 'wParam 判激活/失活');
      expect(dart, contains('isFocused'), reason: 'Dart 侧焦点状态');
    });

    test('startDrag 走 HTCAPTION 原生移动循环（拖拽/贴边系统语义）', () {
      expect(flutterWin, contains('WM_NCLBUTTONDOWN'),
          reason: '必须伪造标题栏按下进入原生移动循环');
      expect(flutterWin, contains('HTCAPTION'));
    });

    test('close 走 WM_CLOSE（与原生 ✕ 同语义，setPreventClose 拦截保留）',
        () {
      expect(
          RegExp(r'method == "close"[\s\S]{0,80}WM_CLOSE').hasMatch(flutterWin),
          isTrue, reason: '关闭必须走 WM_CLOSE（房间退出确认链依赖）');
    });

    test('isSupported 仅 Windows（测试/手机端零占位）', () {
      expect(dart, contains('Platform.isWindows'));
      expect(dart, isNot(contains('Platform.isAndroid')),
          reason: '不得误判安卓');
    });
  });

  group('768 根因修复防回退（三现象同源：全局下沉拖低 shell）', () {
    test('app.dart 不得全局下沉 modeSubtree', () {
      final app = File('lib/core/app.dart').readAsStringSync();
      expect(
          app,
          isNot(contains(
              RegExp(r'EdgeInsets\.only\(\s*top: WindowTitleBar\.defaultHeight'))),
          reason: '全局 Padding 会把 ⌐ 玻璃/手势层拖低 44px（玻璃割裂 + '
              '手势层吞页面顶部点击）');
    });

    test('WindowChromeInset 仅 Windows 生效（其余平台零变化）', () {
      final inset =
          File('lib/widgets/window_chrome_inset.dart').readAsStringSync();
      expect(inset, contains('WindowControls.isSupported'));
      expect(inset, contains('WindowTitleBar.defaultHeight'));
    });

    test('overlay 拖拽带全宽 + Listener 穿透（原来只有右上 160px 可拖）', () {
      final bar = File('lib/widgets/window_title_bar.dart').readAsStringSync();
      expect(bar, contains('HitTestBehavior.translucent'),
          reason: '拖拽带必须穿透点击（Listener 零竞技场参与）');
      expect(bar, contains('WindowControls.startDrag()'));
      expect(bar, isNot(contains('dragStripWidth = 160')));
      // GestureDetector 的 pan/doubleTap 会吞下层点击（手势竞技场
      // 「先加入者赢」）——拖拽带禁止回到 GestureDetector 实现。
      expect(bar, isNot(contains('onPanStart:')),
          reason: '拖拽带不得用 GestureDetector（吞下层点击）');
    });
  });
}
