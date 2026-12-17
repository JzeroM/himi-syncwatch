import 'dart:async';
import 'dart:io';
import 'dart:ui' show Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart';

import 'package:himi_syncwatch/services/log_service.dart';
import 'package:himi_syncwatch/services/player/mpv_session_platform.dart';
import 'package:himi_syncwatch/services/player/room_panel_layout.dart';
import 'package:himi_syncwatch/services/platform/windows_window_style.dart';
import 'package:himi_syncwatch/services/window_controls.dart';

/// 808：**进房前预摆位**——把房间并排的窗口几何/样式操作挪到
/// `push('/player')` 之前完成，房间页首帧就是最终几何。
///
/// 【为什么】旧实现等房间页首帧 + 250ms 后才搬窗口（`_applyRoomSplitLayout`）
/// ——那一刻正是用户准备点面板的时刻：缩面板窗（整树重布局 + surface
/// 重建）+ 换标题栏样式 + 摆 Qt 窗，叠加起来就是「首次进房卡几秒、之后
/// 开房正常」（首次更贵 = 首次还要付着色器/字体等一次性成本）。
///
/// 【流程】
/// 1. 标题栏换系统态（`setFrameless(false)`，幂等）
/// 2. 拿缓存的 Qt 适配器（启动已预热，毫秒级）
/// 3. 记录原 bounds（退房恢复用）——**必须在改窗口之前**
/// 4. 请 Qt 算并排矩形并等回复（500ms 超时 → 放弃预摆位，进房后走原路）
/// 5. 应用 max/min size + 面板 `setBounds` + 房间 chrome + 两窗同层 + Qt 摆位
///
/// 全程失败安全：任何一步失败都返回 false 且 [applied] 保持 false，
/// `PlayerScreen` 现有的进房后摆位链路原样兜底。
class RoomSplitPrewarm {
  RoomSplitPrewarm._();

  /// 预摆位是否完整成功（PlayerScreen 据此跳过重复窗口操作）。
  static bool applied = false;

  /// 改窗口**之前**的主窗 bounds（退房恢复用）。
  static Rect? restoreBounds;

  /// Qt 视频区宽度（PlayerScreen 记 `_lastQtWidth` 用，防拖动跟随丢起点）。
  static double? videoWidth;

  /// 进房前预摆位（仅 Windows 房间入口调用）。返回是否完整成功。
  static Future<bool> prepare() async {
    if (!Platform.isWindows) return false;
    final sw = Stopwatch()..start();
    void log(String step) =>
        LogService().log('Room', '[预摆位] $step（累计 ${sw.elapsedMilliseconds}ms）');
    try {
      // 1) 标题栏 → 系统态（幂等，见 WindowControls.setFrameless）。
      await WindowControls.setFrameless(false);

      // 2) Qt（启动预热的缓存适配器）。
      final qt = await MpvSessionPlatform.ensureQtPlayer();
      if (qt == null || !qt.isAlive) {
        log('Qt 不可用，放弃');
        return false;
      }
      log('Qt 就绪');

      // 3) 原 bounds（必须在改窗口之前记）。
      try {
        restoreBounds = await windowManager.getBounds();
      } catch (_) {
        restoreBounds = null;
      }

      // 4) 请 Qt 算并排矩形（一次性监听；500ms 超时放弃）。
      final reply = Completer<Map<String, Object?>?>();
      final prevCallback = qt.onSplitLayout;
      qt.onSplitLayout = (layout) {
        if (!reply.isCompleted) reply.complete(layout);
      };
      qt.requestSplitLayout(
        panelWidth: RoomPanelLayout.panelWidth.round(),
        minVideoWidth: RoomPanelLayout.minVideoWidth.round(),
      );
      Map<String, Object?>? layout;
      try {
        layout = await reply.future
            .timeout(const Duration(milliseconds: 500), onTimeout: () => null);
      } finally {
        qt.onSplitLayout = prevCallback;
      }
      if (layout == null || layout['ok'] != true) {
        log('Qt 未回复/放不下，放弃');
        return false;
      }
      final panel = (layout['panel'] as Map?)?.cast<String, Object?>();
      final video = (layout['video'] as Map?)?.cast<String, Object?>();
      if (panel == null || video == null) return false;
      final panelRect = Rect.fromLTWH(
        (panel['x'] as num).toDouble(),
        (panel['y'] as num).toDouble(),
        (panel['w'] as num).toDouble(),
        (panel['h'] as num).toDouble(),
      );

      // 5) 应用几何/样式（与 PlayerScreen._applyRoomSplitLayout 同一组操作）。
      final maxW = (layout['maxPanelW'] as num?)?.toDouble();
      final maxH = (layout['maxPanelH'] as num?)?.toDouble();
      if (maxW != null && maxH != null && maxW > 0 && maxH > 0) {
        await windowManager.setMaximumSize(Size(maxW, maxH + 200));
      }
      await windowManager.setMinimumSize(
        const Size(RoomPanelLayout.minPanelWidth, RoomPanelLayout.minPanelHeight),
      );
      await windowManager.setBounds(panelRect);
      await WindowsWindowStyle.setRoomChrome(true);
      // 两窗同层（不置顶）：与 _applyRoomTopmost(true) 同语义。
      qt.setTopmost(true);
      try {
        await windowManager.setAlwaysOnTop(false);
      } catch (_) {}
      qt.setRoomChrome(true);
      qt.setWindowRect(
        x: (video['x'] as num).round(),
        y: (video['y'] as num).round(),
        w: (video['w'] as num).round(),
        h: (video['h'] as num).round(),
      );
      final vw = (video['w'] as num?)?.toDouble();
      videoWidth = (vw != null && vw > 0) ? vw : null;

      applied = true;
      log('完成 panel=$panelRect');
      return true;
    } catch (e) {
      applied = false;
      LogService().log('Room', '[预摆位] 失败（进房后走原摆位）: $e');
      return false;
    }
  }

  /// 预摆位完成后未能进房（context 失效等）——恢复窗口，别把资源页
  /// 永久留在 380 宽的面板态。
  static Future<void> abort() async {
    if (!applied) return;
    final bounds = restoreBounds;
    debugReset();
    if (bounds != null) {
      try {
        await windowManager.setBounds(bounds);
      } catch (_) {}
    }
    try {
      await windowManager.setMinimumSize(Size.zero);
    } catch (_) {}
    LogService().log('Room', '[预摆位] 未进房，已恢复窗口');
  }

  /// 测试/退房复位。
  @visibleForTesting
  static void debugReset() {
    applied = false;
    restoreBounds = null;
    videoWidth = null;
  }
}
