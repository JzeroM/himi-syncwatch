import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 767：Windows 自绘标题栏的窗口控制服务（**仅非房间模式**）。
///
/// Win32 侧（`windows/runner/flutter_window.cpp`）注册
/// `himi/window_controls` 通道：按钮/手势在 Flutter 画，动作全部回原生
/// 执行——`startDrag` 走 `WM_NCLBUTTONDOWN(HTCAPTION)` 伪造标题栏拖拽，
/// 进入**原生移动循环**（拖拽移动/拖到屏顶贴边/双击行为全套系统语义）。
///
/// ## 【796 重做红线】房间模式一律不启用
///
/// 房间模式（并排双窗）**保持 766 原生的系统标题栏**——用户拍板「重做时
/// 不要动房间模式的标题栏」。所以 [frameless] 默认 **false**，只有确认
/// 「非房间 / 无 Qt 会话」时才由 shell 置 true；房间态整个自绘链（无边框
/// 裁剪、⌐ 玻璃、HIMI、内容下沉、自绘三钮）全部退场。
class WindowControls {
  WindowControls._();

  static const String channelName = 'himi/window_controls';

  /// 方法名（源码守卫与调用方共用，防拼写漂移）。
  static const String startDragMethod = 'startDrag';
  static const String toggleMaximizeMethod = 'toggleMaximize';
  static const String minimizeMethod = 'minimize';
  static const String closeMethod = 'close';
  static const String systemMenuMethod = 'systemMenu';
  static const String stateChangedEvent = 'onWindowStateChanged';
  static const String focusChangedEvent = 'onFocusChanged';
  static const String setFramelessMethod = 'setFrameless';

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

  /// 窗口是否处于激活态（失焦玻璃/按钮减淡）。
  static final ValueNotifier<bool> isFocused = ValueNotifier<bool>(true);

  /// 原生侧最近一次成功应用的无边框态（幂等判据；null = 尚未应用过）。
  static bool? _nativeApplied;

  /// **是否启用自绘无边框标题栏**——默认 false（= 系统标题栏，房间安全）。
  ///
  /// 只有「Windows + 非房间」时才置 true：那时 runner 才接管
  /// `WM_NCCALCSIZE`（整窗客户区）与 `WM_NCHITTEST`（边缘缩放带），
  /// shell 才画 ⌐ 玻璃 / HIMI / 自绘三钮 / 内容下沉。
  static final ValueNotifier<bool> frameless = ValueNotifier<bool>(false);

  /// 切换无边框（同步原生；房间态必须 false）。
  static Future<void> setFrameless(bool value) async {
    // 808：幂等——状态一致时不再发原生调用（native 侧会发 SWP_FRAMECHANGED
    // 触发非客户区重绘/帧重建；进房前预摆位与进房链路各调一次时，重复调用
    // = 白付一次窗口帧重建）。
    if (frameless.value == value && _nativeApplied == value) return;
    frameless.value = value;
    if (!isSupported) return;
    try {
      await _channel().invokeMethod(
        setFramelessMethod,
        <String, Object?>{'frameless': value},
      );
      _nativeApplied = value;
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
        }
      } else if (call.method == focusChangedEvent) {
        final args = call.arguments;
        if (args is Map) {
          isFocused.value = args['focused'] != false;
        }
      }
      return null;
    });
  }

  /// 780：房间态关闭拦截钩子——房间播放页注册
  /// `RoomExitRequest.request`（弹「退出房间」确认框）。
  ///
  /// 【为什么需要】房间态理论上不渲染自绘三钮（frameless=false），但
  /// 进房时序竞态/回退路径下自绘 ✕ 可能仍在；直发 `WM_CLOSE` 要赌
  /// `setPreventClose` 已异步生效——赌输 = 窗口整个关掉（真机回归
  /// 「房间点 X 退出了整个应用」）。注册本钩子后，自绘 ✕ **确定性**走
  /// 退出确认链路，不发 WM_CLOSE。
  ///
  /// 系统标题栏 ✕ / Alt+F4 走 window_manager 的 close 事件链（另一条路，
  /// `setPreventClose` 负责拦窗口），两路都收敛到同一个确认框。
  /// 退房/播放页销毁时必须清空（null = 恢复普通 WM_CLOSE 语义）。
  static VoidCallback? onCloseTap;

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
  ///
  /// 780：若 [onCloseTap] 已注册（房间态）→ 只走钩子（弹退出确认），
  /// **不发 WM_CLOSE**——见 [onCloseTap] 注释。
  static Future<void> close() async {
    final hook = onCloseTap;
    if (hook != null) {
      hook();
      return;
    }
    return _invoke(closeMethod);
  }

  /// 原生系统菜单（右键标题条：移动/大小/最小化/最大化/关闭）。
  static Future<void> systemMenu() => _invoke(systemMenuMethod);
}
