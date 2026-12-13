import 'dart:async';

import 'package:window_manager/window_manager.dart';

import 'package:himi_syncwatch/services/log_service.dart';
import 'package:himi_syncwatch/services/player/qt_player_adapter.dart';
import 'package:himi_syncwatch/services/window_controls.dart';

/// 774：房间双窗联动（Qt 播放窗 ↔ Flutter 主窗）——**只做最小化/最大化**。
///
/// 778 回退（用户拍板「房间模式退回到没改标题栏之前，只退镜像联动」）：
/// 删掉焦点合并（「两窗都选中」）与任务栏归位（`markQtTaskbarEntered` /
/// 联动最小化）——它们是标题栏改造后的后加件，引发了任务栏图标闪烁、
/// 最小化后点任务栏打不开 Qt 窗等连锁问题。
///
/// 保留：Flutter 窗口按钮 ↔ Qt 窗口的最小化/最大化双向跟随。
///
/// 【防环】两边都可能「程序性操作 → 状态事件回报 → 再联动对方」：用
/// [_lastSyncedState] 态比较做幂等——回报与本侧最后发出/应用的态相同即
/// 跳过（事件是自己命令的回声）。
class QtWindowLink {
  QtWindowLink(this._adapter);

  final QtPlayerAdapter _adapter;

  /// 本侧最后发出/应用的窗口态（'minimized' | 'maximized' | 'normal'）。
  String? _lastSyncedState;

  bool _attached = false;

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

  /// 挂接（房间态进入时调一次；幂等）。778：只接 min/max。
  void attach() {
    if (_attached) return;
    _attached = true;
    WindowControls.isMinimized.addListener(_onFlutterWindowState);
    WindowControls.isMaximized.addListener(_onFlutterWindowState);
    _adapter.onLinkedStateChanged = _onQtLinkedState;
    // 初始同步：以 Flutter 当前态为准推给 Qt（跟随从现在起）。
    _lastSyncedState = null;
    _onFlutterWindowState();
  }

  /// 解挂（房间态退出时调）。
  void detach() {
    if (!_attached) return;
    _attached = false;
    WindowControls.isMinimized.removeListener(_onFlutterWindowState);
    WindowControls.isMaximized.removeListener(_onFlutterWindowState);
    _adapter.onLinkedStateChanged = null;
    _lastSyncedState = null;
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
