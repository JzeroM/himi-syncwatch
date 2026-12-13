import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 767：Windows 无边框自绘标题条的窗口控制服务。
///
/// Win32 侧（`windows/runner/flutter_window.cpp`）注册
/// `himi/window_controls` 通道：按钮/手势在 Flutter 画，动作全部回原生
/// 执行——`startDrag` 走 `WM_NCLBUTTONDOWN(HTCAPTION)` 伪造标题栏拖拽，
/// 进入**原生移动循环**（拖拽移动/拖到屏顶贴边/双击行为全套系统语义）。
///
/// 状态反向推送：原生在 `WM_SIZE` 时调 `onWindowStateChanged`
/// （最大化⇄还原图标同步；拖拽贴边最大化等 Flutter 之外的状态变化也能跟上）。
class WindowControls {
  WindowControls._();

  static const String channelName = 'himi/window_controls';

  /// 方法名（源码守卫与调用方共用，防拼写漂移）。
  static const String startDragMethod = 'startDrag';
  static const String toggleMaximizeMethod = 'toggleMaximize';

  /// 779：无边框开关（房间模式 false = 系统标题栏）。
  static const String setFramelessMethod = 'setFrameless';
  static const String minimizeMethod = 'minimize';
  static const String closeMethod = 'close';
  static const String systemMenuMethod = 'systemMenu';
  static const String stateChangedEvent = 'onWindowStateChanged';

  /// 768（C6）：焦点激活态事件（失焦玻璃减淡）。
  static const String focusChangedEvent = 'onFocusChanged';
  static MethodChannel _channel() =>
      const MethodChannel(channelName, StandardMethodCodec());

  /// 平台判定注入（测试用）；缺省仅 Windows 桌面可用。
  static bool Function()? supportedOverride;

  static bool get isSupported {
    final override = supportedOverride;
    if (override != null) return override();
    return !kIsWeb && Platform.isWindows;
  }

  /// 窗口当前是否最大化（标题条按钮图标 ⇄）。
  static final ValueNotifier<bool> isMaximized = ValueNotifier<bool>(false);

  /// 774：窗口当前是否最小化（双窗联动：Flutter 最小化 → Qt 跟随）。
  static final ValueNotifier<bool> isMinimized = ValueNotifier<bool>(false);

  /// 768（C6）：窗口是否处于激活态（失焦时玻璃/按钮整体减淡，macOS 语义）。
  /// 缺省 true——非 Windows/测试环境恒激活，零行为变化。
  ///
  /// 774：本值升级为**合并显示态** = [flutterActive] || [qtActive]——
  /// 双窗联动「选中其中一个窗口，两窗口都选中」：Qt 播放窗激活时本窗
  /// 不减淡（观感同亮），C6 消费方零改动。
  static final ValueNotifier<bool> isFocused = ValueNotifier<bool>(true);

  /// 774：Flutter 主窗自身的真实激活态（runner WM_ACTIVATE 原值）。
  static final ValueNotifier<bool> flutterActive = ValueNotifier<bool>(true);

  /// 774：Qt 播放窗的激活态（`activationChanged` 帧）。
  static final ValueNotifier<bool> qtActive = ValueNotifier<bool>(false);

  /// 774：合并焦点显示态（任一窗激活 = 两窗都「选中」观感）。
  static void recomputeFocus() {
    isFocused.value = flutterActive.value || qtActive.value;
  }

  /// 778：房间态三钮策略——房间并排双窗只留 ✕ 关闭（用户拍板
  /// 「房间模式还和以前一样只要关闭按钮」，等价 766 的 stripMaxMinBoxes）。
  ///
  /// 【为什么不再联动原生样式位】767 之后三钮是自绘的，摘
  /// `WS_MAXIMIZEBOX` 对它们无效；且摘掉 style 位会让 `IsZoomed` 失效。
  /// 这里纯 UI 层：房间态隐藏最小化 + 最大化，退房恢复三枚。
  static final ValueNotifier<bool> roomCloseOnly = ValueNotifier<bool>(false);

  /// 778：房间进出切换三钮策略。
  static void setRoomCloseOnly(bool room) {
    roomCloseOnly.value = room;
  }

  /// 779：**是否使用自绘无边框标题栏**——房间模式 false（回退到系统标题栏，
  /// 用户拍板「房间模式回到没改标题栏之前」）；其余场景 true。
  ///
  /// 三处消费：`ShellDesktopLayout.connected`（⌐ 玻璃/HIMI/内容下沉）、
  /// `WindowChromeInset`（内容不下沉）、`WindowControlsOverlay`（不画自绘
  /// 三钮）——房间态全部退场，交给系统标题栏。
  static final ValueNotifier<bool> frameless = ValueNotifier<bool>(true);

  /// 779：切换无边框（同步原生 `WM_NCCALCSIZE`/`WM_NCHITTEST` 是否介入）。
  static Future<void> setFrameless(bool value) async {
    frameless.value = value;
    if (!isSupported) return;
    try {
      await _channel().invokeMethod(
        setFramelessMethod,
        <String, Object?>{'frameless': value},
      );
    } on PlatformException catch (e) {
      debugPrint('[WindowControls] 无边框切换失败: ${e.message}');
    } on MissingPluginException {
      // 测试环境/通道未注册：静默。
    }
  }

  static bool _initialized = false;

  /// 挂接反向状态推送（启动期调一次；幂等）。
  static void ensureInitialized() {
    if (_initialized) return;
    _initialized = true;
    if (!isSupported) return;
    _channel().setMethodCallHandler((call) async {
      if (call.method == stateChangedEvent) {
        final args = call.arguments;
        if (args is Map) {
          isMaximized.value = args['maximized'] == true;
          // 774：最小化态（双窗联动：Flutter → Qt 跟随）。
          isMinimized.value = args['minimized'] == true;
        }
      } else if (call.method == focusChangedEvent) {
        final args = call.arguments;
        if (args is Map) {
          // 774：原值进 flutterActive，显示态取双窗合并（Qt 激活时
          // 本窗不减淡——「两窗都选中」）。
          flutterActive.value = args['focused'] != false;
          recomputeFocus();
        }
      }
      return null;
    });
  }

  static Future<void> _invoke(String method) async {
    if (!isSupported) return;
    try {
      await _channel().invokeMethod(method);
    } on PlatformException catch (e) {
      debugPrint('[WindowControls] $method 失败: ${e.message}');
    } on MissingPluginException {
      // 测试环境/通道未注册：静默（标题条仅 Windows 渲染）。
    }
  }

  /// 进入原生移动循环（标题条空白区拖拽）。
  static Future<void> startDrag() => _invoke(startDragMethod);

  /// 最大化⇄还原切换（双击标题条/最大化按钮）。
  static Future<void> toggleMaximize() => _invoke(toggleMaximizeMethod);

  static Future<void> minimize() => _invoke(minimizeMethod);

  /// 关闭窗口（与原生标题栏 ✕ 同语义：WM_CLOSE）。
  static Future<void> close() => _invoke(closeMethod);

  /// 原生系统菜单（右键标题条：移动/大小/最小化/最大化/关闭）。
  static Future<void> systemMenu() => _invoke(systemMenuMethod);
}
