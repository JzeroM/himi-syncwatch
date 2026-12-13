import 'dart:async';

import 'package:window_manager/window_manager.dart';

import 'package:himi_syncwatch/services/log_service.dart';
import 'package:himi_syncwatch/services/player/mpv_session_platform.dart';
import 'package:himi_syncwatch/services/player/qt_player_adapter.dart';
import 'package:himi_syncwatch/services/window_controls.dart';

/// 774：房间双窗联动（Qt 播放窗 ↔ Flutter 主窗）。
///
/// 用户拍板：
/// - Flutter 窗口按钮**联动 Qt**：跟随最小化/最大化（双向——Qt 窗被
///   用户 min/max 时 Flutter 也跟随）；
/// - **选中联动**：选中其中一个窗口，两窗口都选中——Windows 只有一个
///   真前台窗，观感靠伪激活（Qt 侧 `WM_NCACTIVATE`）+ 合并焦点态
///   （[WindowControls.isFocused] = flutterActive || qtActive，C6 失焦
///   减淡因此两窗同亮）。
///
/// 【防环】两边都可能「程序性操作 → 状态事件回报 → 再联动对方」：
/// 统一用 [qtStateFor] 的**态比较**做幂等——回报的态与本侧最后发出/
/// 应用的态相同即跳过（事件是自己命令的回声）。
class QtWindowLink {
  QtWindowLink(this._adapter);

  final QtPlayerAdapter _adapter;

  /// 本侧最后发出/应用的窗口态（'minimized' | 'maximized' | 'normal'）。
  /// 回报与它相同 = 自己命令的回声 → 不再联动。
  String? _lastSyncedState;

  bool _attached = false;

  /// 最近一次下发给 Qt 的合并焦点态（去重，防 WM_NCACTIVATE 自激）。
  bool? _lastLinkedFocusSent;

  /// Flutter 窗口态 → Qt 跟随。
  void _onFlutterWindowState() {
    final state = qtStateFor(
      minimized: WindowControls.isMinimized.value,
      maximized: WindowControls.isMaximized.value,
    );
    if (state == _lastSyncedState) return;
    _lastSyncedState = state;
    _adapter.setLinkedWindowState(state);
  }

  /// Qt 窗口态 → Flutter 跟随（window_manager 驱动主窗）。
  void _onQtLinkedState({required bool minimized, required bool maximized}) {
    // 777：收到 Qt 态回报 = Qt 窗已显示过（进任务栏了）——后续收起走
    // 最小化而非隐藏，保证能再点任务栏打开。
    MpvSessionPlatform.markQtTaskbarEntered();
    final state = qtStateFor(minimized: minimized, maximized: maximized);
    if (state == _lastSyncedState) return; // 自己命令的回声
    _lastSyncedState = state;
    unawaited(_applyFlutterState(state));
  }

  Future<void> _applyFlutterState(String state) async {
    try {
      switch (state) {
        case 'minimized':
          await windowManager.minimize();
        case 'maximized':
          await windowManager.maximize();
        default:
          await windowManager.restore();
      }
    } catch (e) {
      // 测试环境/通道缺失：静默（联动只在 Windows 房间态挂接）。
      LogService().log('QtWindowLink', 'Flutter 窗口态应用失败: $e');
    }
  }

  /// 选中联动：任一窗激活 → 两窗都「选中」观感（合并焦点 + 伪激活）。
  ///
  /// 【防自激（776 真机：房间内激活 Qt，任务栏 Flutter 图标一直闪）】
  /// Qt 的 `WM_NCACTIVATE` 会触发它自己的 `activationChanged` 回报 →
  /// 又回到本函数再次下发 → 无限往返（任务栏反复刷新 = 闪）。
  /// 现在只在**合并态真的变化**时才下发；且从 Qt 回报进入时不再回发
  /// （`_suppressLinkedFocus`）。
  void _onFocusLink({bool fromQt = false}) {
    WindowControls.recomputeFocus();
    final combined = WindowControls.flutterActive.value ||
        WindowControls.qtActive.value;
    if (combined == _lastLinkedFocusSent) return; // 去重
    _lastLinkedFocusSent = combined;
    // 从 Qt 回报触发时，Qt 侧已是该观感（它自己发的），不必回发——否则
    // WM_NCACTIVATE ↔ activationChanged 自激。
    if (fromQt) return;
    _adapter.setLinkedFocus(combined);
  }

  /// Qt 激活观感回报。
  void _onQtActivation(bool active) {
    if (WindowControls.qtActive.value == active) return;
    WindowControls.qtActive.value = active;
    _onFocusLink(fromQt: true);
  }

  /// 挂接（房间态进入时调一次；幂等）。
  void attach() {
    if (_attached) return;
    _attached = true;
    WindowControls.isMinimized.addListener(_onFlutterWindowState);
    WindowControls.isMaximized.addListener(_onFlutterWindowState);
    WindowControls.flutterActive.addListener(_onFocusLink);
    _adapter.onLinkedStateChanged = _onQtLinkedState;
    _adapter.onActivationChanged = _onQtActivation;
    // 初始同步：以 Flutter 当前态为准推给 Qt（跟随从现在起）。
    _lastSyncedState = null;
    _lastLinkedFocusSent = null;
    _onFlutterWindowState();
    _onFocusLink();
  }

  /// 解挂（房间态退出时调）。
  void detach() {
    if (!_attached) return;
    _attached = false;
    WindowControls.isMinimized.removeListener(_onFlutterWindowState);
    WindowControls.isMaximized.removeListener(_onFlutterWindowState);
    WindowControls.flutterActive.removeListener(_onFocusLink);
    _adapter.onLinkedStateChanged = null;
    _adapter.onActivationChanged = null;
    // 焦点合并态复位（Qt 窗已不在）。
    WindowControls.qtActive.value = false;
    WindowControls.recomputeFocus();
    _lastSyncedState = null;
    _lastLinkedFocusSent = null;
  }

  /// Flutter 双布尔态 → Qt 命令态字符串（纯函数，可单测）。
  static String qtStateFor({
    required bool minimized,
    required bool maximized,
  }) {
    if (minimized) return 'minimized';
    if (maximized) return 'maximized';
    return 'normal';
  }
}
