import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/services/player/room_panel_layout.dart';
import 'package:himi_syncwatch/services/platform/windows_window_style.dart';

/// 677：Windows Qt 播放器**房间模式**。
///
/// ## 本组测试覆盖什么
///
/// 房间模式的三条主干：
///   1. **播放态回传**：Qt 接管后 mpv 在 Qt 进程，Flutter 的 `_player`
///      是从未起播的空闲引擎 → 心跳/广播必须改读真实引擎（`_roomEngine`）
///   2. **观众权限**：对齐安卓/鸿蒙「隐藏但占位」（`canControl` /
///      `segmentEnabled`）
///   3. **全屏 × 并排互斥**：Esc 统一拦截、退全屏回并排矩形、摆位去重
///
/// 另外覆盖 Dart 侧的并排摆位纯函数（`RoomPanelLayout`）。
void main() {
  const dir = 'native/windows_qt_player';
  String read(String p) => File(p).readAsStringSync();

  late String mpvH;
  late String mpvCpp;
  late String mainCpp;
  late String pipeH;
  late String pipeCpp;
  late String stateH;
  late String stateCpp;
  late String pipeDart;
  late String adapterDart;
  late String playerScreen;
  late String bottomBar;
  late String topBar;
  late String overlayQml;
  late String mainQml;
  late String shortcutsQml;
  late String gesturesQml;
  late String sliderQml;

  setUpAll(() {
    mpvH = read('$dir/src/mpv_window.h');
    mpvCpp = read('$dir/src/mpv_window.cpp');
    mainCpp = read('$dir/src/main.cpp');
    pipeH = read('$dir/src/pipe_server.h');
    pipeCpp = read('$dir/src/pipe_server.cpp');
    stateH = read('$dir/src/player_state.h');
    stateCpp = read('$dir/src/player_state.cpp');
    pipeDart = read('lib/services/player/qt_player_pipe.dart');
    adapterDart = read('lib/services/player/qt_player_adapter.dart');
    playerScreen = read('lib/screens/player/player_screen.dart');
    bottomBar = read('$dir/src/qml/BottomBar.qml');
    topBar = read('$dir/src/qml/TopBar.qml');
    overlayQml = read('$dir/src/qml/Overlay.qml');
    mainQml = read('$dir/src/qml/Main.qml');
    shortcutsQml = read('$dir/src/qml/PlayerShortcuts.qml');
    gesturesQml = read('$dir/src/qml/VideoGestures.qml');
    sliderQml = read('$dir/src/qml/PlayerSlider.qml');
  });

  // ═══════════════════════════════════════════════════════════════
  // A. 播放态回传（Qt → Dart `playback` 帧）
  // ═══════════════════════════════════════════════════════════════

  group('A 播放态回传（Qt → Dart）', () {
    test('A1 协议新增 playback / windowState / splitLayout 三种出站帧', () {
      // Qt 侧发送端
      expect(pipeH, contains('sendPlayback'));
      expect(pipeH, contains('sendWindowState'));
      expect(pipeH, contains('sendSplitLayout'));
      expect(pipeCpp, contains('"playback"'));
      expect(pipeCpp, contains('"windowState"'));
      expect(pipeCpp, contains('"splitLayout"'));
      // Dart 侧接收端
      expect(pipeDart, contains("type == 'playback'"));
      expect(pipeDart, contains("type == 'windowState'"));
      expect(pipeDart, contains("type == 'splitLayout'"));
      expect(pipeDart, contains('Stream<Map<String, Object?>> get playback'));
      expect(pipeDart, contains('Stream<Map<String, Object?>> get windowStates'));
      expect(pipeDart, contains('Stream<Map<String, Object?>> get layouts'));
    });

    test('A2 playback 帧带全量播放态（位置/时长/暂停/倍速/缓冲）', () {
      for (final key in [
        'positionMs',
        'durationMs',
        'paused',
        'rate',
        'buffering',
      ]) {
        expect(mainCpp, contains('QStringLiteral("$key")'),
            reason: 'playback 帧缺 $key');
      }
    });

    test('A3 节流 200ms + 暂停边沿立即 flush', () {
      // 位置高频 → 节流；暂停是边沿 → 立刻发（否则观众最多等 200ms）
      expect(mainCpp, contains('setInterval(200)'));
      expect(mainCpp, contains('setSingleShot(true)'));
      // pausedChanged 直连 pipe（不经节流定时器）
      expect(
        mainCpp,
        contains('QObject::connect(&mpv, &MpvWindow::pausedChanged, &app'),
      );
    });

    test('A4 Dart 镜像播放态**绝不回发 IPC**（防自激）', () {
      // 必须直接写私有字段，不能走 setter（setter 会 sendCommandRaw）
      final applyBody = _extract(adapterDart, 'void _applyPlayback(');
      expect(applyBody, contains('_positionMs = pos'));
      expect(applyBody, contains('_durationMs = dur'));
      expect(applyBody, contains('_playbackRate = rate'));
      expect(applyBody, contains('_setState('));
      // 绝不能出现 setter 赋值（`state = ` / `playbackRate = `）——
      // 用「行首无下划线」精确判定（`_playbackRate = rate` 是合法镜像）
      expect(applyBody, isNot(contains(RegExp(r'(?<![_\w])state = '))));
      expect(
        applyBody,
        isNot(contains(RegExp(r'(?<![_\w])playbackRate = '))),
      );
      expect(applyBody, isNot(contains('sendCommandRaw')));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // B. 房间引擎门面（读真实引擎）
  // ═══════════════════════════════════════════════════════════════

  group('B 房间引擎门面', () {
    test('B1 _roomEngine 在 Qt 存活时返回 Qt 适配器', () {
      expect(playerScreen, contains('PlayerAdapter get _roomEngine'));
      final body = _extract(playerScreen, 'PlayerAdapter get _roomEngine');
      expect(body, contains('MpvSessionPlatform.activeQtAdapter'));
      expect(body, contains('qt.isAlive'));
      expect(body, contains('return _player'));
    });

    test('B2 心跳读真实引擎（房主 position 不再恒 0）', () {
      final body = _extract(playerScreen, 'void _startHeartbeat()');
      expect(body, contains('final engine = _roomEngine'));
      expect(body, contains('engine.position / 1000.0'));
      expect(body, contains('engine.state == AdapterPlaybackState.playing'));
      expect(body, contains('engine.playbackRate'));
    });

    test('B3 观众纠偏作用在真实引擎（seek/rate/state 全部）', () {
      final body = _extract(playerScreen, 'void _handleHeartbeat');
      expect(body, contains('final engine = _roomEngine'));
      expect(body, contains('engine.seek('));
      expect(body, contains('engine.playbackRate = 1.02'));
      expect(body, contains('engine.state = AdapterPlaybackState'));
    });

    test('B4 房间命令下发作用在真实引擎', () {
      final body = _extract(playerScreen, 'void _handleCommand');
      expect(body, contains('final engine = _roomEngine'));
      expect(body, contains('engine.seek('));
      expect(body, contains('engine.state = AdapterPlaybackState.playing'));
      expect(body, contains('engine.playbackRate = r'));
    });

    test('B5 房主广播/切集 syncPlay 读真实引擎', () {
      // _broadcastRoomInfo 的 paused
      final bcast = _extract(playerScreen, 'Future<void> _broadcastRoomInfo(');
      expect(bcast, contains('_roomEngine.state'));
      // _switchToEpisode 的 position
      final sw = _extract(playerScreen, 'Future<void> _switchToEpisode(');
      expect(sw, contains('_roomEngine.position / 1000.0'));
    });

    test('B6 _syncPlayState / _seekGuarded 走真实引擎（689 统一口径）', () {
      // 【结论反转】677 时用 `roomCode == null ? _player : _roomEngine`
      // 三元，只在**房间模式**读真实引擎；689 真机发现单人模式同样需要
      //（Windows Qt 接管时 `_player` 是空闲引擎，播放/暂停/跳转全失效），
      // 于是统一收敛到 `_reportEngine`（内部含同样的 Windows+Qt 判定）。
      final sync = _extract(playerScreen, 'void _syncPlayState()');
      expect(sync, contains('final engine = _reportEngine;'));
      final seek = _extract(playerScreen, 'Future<void> _seekGuarded');
      expect(seek, contains('_reportEngine'));
      // 旧三元写法必须绝迹（注释里提到是说明为什么改，剔除后判定）
      final codeOnly = playerScreen
          .split('\n')
          .where((l) {
            final t = l.trimLeft();
            return !t.startsWith('//') && !t.startsWith('*');
          })
          .join('\n');
      expect(codeOnly,
          isNot(contains('widget.roomCode == null ? _player : _roomEngine')));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // C. 用户意图转发（房主广播 / 观众丢弃）
  // ═══════════════════════════════════════════════════════════════

  group('C 用户意图转发', () {
    test('C1 适配器把 transport 命令改成「上报意图」而非就地消化', () {
      final body = _extract(adapterDart, 'void _handleCommand');
      // 四个 transport 类型合并到同一分支
      expect(body, contains("case 'togglePlay':"));
      expect(body, contains("case 'seekTo':"));
      expect(body, contains("case 'seekRelative':"));
      expect(body, contains("case 'setSpeed':"));
      expect(body, contains('_emitTransportIntent'));
      // 不能再出现「就地赋值 state =」（旧实现会回发 setPaused）
      expect(body, isNot(contains('state = _state ==')));
    });

    test('C2 观众意图在适配器层直接丢弃（622 兜底的 Qt 版）', () {
      final body = _extract(adapterDart, 'void _handleCommand');
      expect(body, contains('if (!canControlPlayback)'));
      expect(body, contains('观众无权执行播放控制'));
    });

    test('C3 意图类型齐全（playPause / seek / rate）', () {
      expect(adapterDart, contains('sealed class QtTransportIntent'));
      expect(adapterDart, contains('QtPlayPauseIntent'));
      expect(adapterDart, contains('QtSeekIntent'));
      expect(adapterDart, contains('QtRateIntent'));
    });

    test('C4 房主意图转成房间命令（play/pause/seek/rate 四类）', () {
      final body = _extract(playerScreen, 'void _handleQtTransportIntent');
      expect(body, contains('AppConstants.actionPlay'));
      expect(body, contains('AppConstants.actionPause'));
      expect(body, contains('AppConstants.actionSeek'));
      // 房间协议里 rate 此前是「只收不发」的死代码
      expect(body, contains('AppConstants.actionRate'));
      expect(body, contains('if (!_canControlPlayback) return'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // D. 观众权限（对齐安卓 / 鸿蒙）
  // ═══════════════════════════════════════════════════════════════

  group('D 观众权限（对齐安卓/鸿蒙）', () {
    test('D1 Qt PlayerState 补 canControl / segmentEnabled 字段', () {
      // Dart 早就在发，Qt 此前从未解析 → QML 无门可依
      expect(stateH, contains('Q_PROPERTY(bool canControl READ canControl'));
      expect(stateH, contains('Q_PROPERTY(bool segmentEnabled READ segmentEnabled'));
      expect(stateH, contains('bool canControl() const'));
      expect(stateH, contains('bool segmentEnabled() const'));
      expect(stateCpp, contains('readBool(json, "canControl"'));
      expect(stateCpp, contains('readBool(json, "segmentEnabled"'));
    });

    test('D2 底栏传输组隐藏占位（不塌、不位移）', () {
      // 对齐安卓 INVISIBLE / 鸿蒙 Visibility.Hidden：opacity 而非 visible
      expect(bottomBar, contains('opacity: playerState.canControl ? 1.0 : 0.0'));
      expect(bottomBar, contains('enabled: playerState.canControl'));
    });

    test('D3 进度条 interactive 门（不可点/不可拖）', () {
      expect(bottomBar, contains('interactive: playerState.canControl'));
      expect(sliderQml, contains('property bool interactive: true'));
      expect(sliderQml, contains('enabled: root.interactive'));
    });

    test('D4 双击/空格/方向键加 canControl 门', () {
      final dbl = _extract(gesturesQml, 'onDoubleClicked');
      expect(dbl, contains('if (!playerState.canControl) return'));
      expect(shortcutsQml, contains('if (!playerState.canControl) return'));
      // 695：空格门禁迁 C++ KeyRouter（QML Shortcut 对 Space 无效）；
      // QML 侧剩左右键两处门。
      final gates = RegExp(r'if \(!playerState\.canControl\) return')
          .allMatches(shortcutsQml)
          .length;
      expect(gates, greaterThanOrEqualTo(2));
      expect(
        File('native/windows_qt_player/src/key_router.cpp').readAsStringSync(),
        contains('state_->canControl()'),
        reason: '695：Space 观众禁用门禁在 C++ KeyRouter',
      );
    });

    test('D5 右键片头片尾走 segmentEnabled 门', () {
      expect(gesturesQml, contains('playerState.segmentEnabled'));
    });

    test('D6 选集面板点集 / 自动下一集 / 跳过胶囊加门', () {
      final panel = _extract(overlayQml, 'function handlePanelItem');
      expect(panel, contains('if (!playerState.canControl) return'));
      final ended = _extract(overlayQml, 'function onPlaybackEnded');
      expect(ended, contains('if (!playerState.canControl) return'));
      final skip = _extract(overlayQml, 'function skipSegmentLocal');
      expect(skip, contains('if (!playerState.canControl) return'));
    });

    test('D7 顶栏画面比例房间隐藏（对齐两端 !isRoom）', () {
      final fit = _extract(topBar, '// 画面比例（图标随模式）');
      expect(fit, contains('visible: !playerState.isRoom'));
    });

    test('D8 本地 UI 类控件**保留**（全屏/音量/弹幕/字幕/音轨/解码）', () {
      // 全屏按钮无 canControl 门（两端都保留）
      final full = _extract(bottomBar, '// 窗口全屏（仅底栏，用户明确）');
      expect(full, isNot(contains('canControl')));
      // 字幕/音轨/解码面板也不受限
      final panel = _extract(overlayQml, 'function handlePanelItem');
      final audioBranch = panel.substring(panel.indexOf('音轨'));
      expect(audioBranch, contains('selectAudio'));
      expect(panel.substring(panel.indexOf('解码方式')),
          contains('setDecodeMode'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // E. 全屏 × 房间并排互斥
  // ═══════════════════════════════════════════════════════════════

  group('E 全屏与并排互斥', () {
    test('E1 全屏态提升为 Q_PROPERTY（图标双向可绑定）', () {
      expect(mpvH, contains('Q_PROPERTY(bool hostFullscreen'));
      expect(mpvH, contains('hostFullscreenChanged'));
      // 按钮图标双向
      expect(bottomBar, contains('Icons.closeFullscreen'));
      expect(bottomBar, contains('mpvWindow.hostFullscreen'));
    });

    test('E2 695：Esc 恢复——C++ KeyRouter 统一转发，且不 Qt.quit()', () {
      // 【结论再反转】686 用户要求「Esc 不做任何动作」；695 用户要求
      // 「ESC 控制返回」：单人=Qt 返回控件同款（关 Qt 回详情页）、房间=
      // 解散/离开确认、全屏=先退全屏。
      //
      // 686 的真凶不是 Esc 本身，而是旧实现 `requestExit + Qt.quit()`
      //（本地立即关窗与 requestExit 竞态）——695 只发 requestExit
      //（Dart 侧 687 起已正确分流），不再 Qt.quit()。
      //
      // 判定前剔除注释（注释里会提到旧符号，说明为什么改）。
      String codeOnly(String s) => s
          .split('\n')
          .where((l) {
            final t = l.trimLeft();
            return !t.startsWith('//') && !t.startsWith('*');
          })
          .join('\n');

      // 仍不走 QML Shortcut（Space 同理：Shortcut 对焦点场景无效）
      expect(codeOnly(mainQml), isNot(contains('sequence: "Escape"')));
      expect(codeOnly(overlayQml), isNot(contains('sequence: "Escape"')));
      // C++ KeyRouter 恢复按键转发链
      expect(mpvH, contains('escapePressed'));
      expect(mainCpp, contains('installEventFilter'));
      // 686 真凶根治：全链路不得 Qt.quit()
      expect(codeOnly(overlayQml), isNot(contains('Qt.quit()')));
      expect(codeOnly(mainQml), isNot(contains('Qt.quit()')));
    });

    test('E3 695：Esc 三层阶梯在 Overlay（收面板 → 退全屏 → requestExit）', () {
      String codeOnly(String s) => s
          .split('\n')
          .where((l) {
            final t = l.trimLeft();
            return !t.startsWith('//') && !t.startsWith('*');
          })
          .join('\n');

      expect(codeOnly(overlayQml), contains('onEscapePressed'));
      final i = overlayQml.indexOf('function onEscapePressed()');
      final body = overlayQml.substring(i, overlayQml.indexOf('}', i) + 200);
      expect(body, contains('closePanels()'), reason: '第一层：收面板');
      expect(body, contains('toggleHostFullscreen()'), reason: '第二层：退全屏');
      expect(body, contains('"requestExit"'), reason: '第三层：返回');
    });

    test('E4 退全屏显式回并排矩形（不落回 Qt 记忆的旧位置）', () {
      final body = _extract(mpvCpp, 'void MpvWindow::setHostFullscreen');
      expect(body, contains('splitRect_'));
      expect(body, contains('host_->setGeometry(splitRect_)'));
      expect(body, contains('hasSplitRect_'));
    });

    test('E5 全屏中收到**不同**摆位 → 自动退全屏；相同则忽略', () {
      final body = _extract(mpvCpp, 'void MpvWindow::setWindowRect');
      // 去重（面板刷新重发不会误退）
      expect(body, contains('splitRect_ == next'));
      // 不同则先退全屏
      expect(body, contains('isHostFullscreen()'));
      expect(body, contains('showNormal()'));
    });

    test('E6 全屏切换后立即重贴悬浮层（控件不被视频盖住）', () {
      expect(mainCpp, contains('hostFullscreenChanged'));
      expect(mainCpp, contains('syncOverlayGeometry();'));
      expect(mainCpp, contains('overlay->raise()'));
    });

    test('E7 F11 与 F 并存', () {
      expect(shortcutsQml, contains('sequence: "F11"'));
      expect(shortcutsQml, contains('sequence: "F"'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // F. 房间并排跟随（Qt 自跟随）
  // ═══════════════════════════════════════════════════════════════

  group('F 房间并排跟随', () {
    test('F1 Qt 用 --parent-pid + 类名定位 Flutter 主窗', () {
      expect(mpvH, contains('HWND findParentWindow()'));
      expect(mpvCpp, contains('EnumWindows'));
      expect(mpvCpp, contains('FLUTTER_RUNNER_WIN32_WINDOW'));
      expect(mpvCpp, contains('GetWindowThreadProcessId'));
    });

    test('F2 跟随用 DwmGetWindowAttribute 取真实可见边界', () {
      // GetWindowRect 含 Win10/11 不可见边框 + 阴影 → 两窗重叠一条缝
      expect(mpvCpp, contains('DwmGetWindowAttribute'));
      expect(mpvCpp, contains('DWMWA_EXTENDED_FRAME_BOUNDS'));
    });

    test('F3 DPI 物理像素 → 逻辑像素换算', () {
      // Qt 6 的 QScreen 几何是逻辑像素，GetWindowRect 是物理像素
      expect(mpvCpp, contains('devicePixelRatio()'));
      expect(mpvCpp, contains('parentLogical'));
    });

    test('F4 跟随只在矩形变化时才动（零抖动）', () {
      final body = _extract(mpvCpp, 'void MpvWindow::followParentOnce');
      expect(body, contains('if (next == lastFollowRect_) return'));
    });

    test('F5 全屏时跳过跟随（覆盖 Flutter 窗，用户明确例外）', () {
      final body = _extract(mpvCpp, 'void MpvWindow::followParentOnce');
      expect(body, contains('if (isHostFullscreen()) return'));
    });

    test('F6 主窗最小化时保持上一有效矩形（不隐藏视频）', () {
      final body = _extract(mpvCpp, 'void MpvWindow::followParentOnce');
      expect(body, contains('IsIconic(parent)'));
    });

    test('F7 总宽不超屏：Qt 保底最小宽 + 主窗最大尺寸受限', () {
      final follow = _extract(mpvCpp, 'void MpvWindow::followParentOnce');
      expect(follow, contains('kMinWidth'));
      final split = _extract(mpvCpp, 'void MpvWindow::requestSplitLayout');
      expect(split, contains('minVideoWidth'));
      expect(split, contains('maxPanelW'));
    });

    test('F8 681：跟随改为事件驱动（50ms 轮询已删除）', () {
      // 旧实现 syncTimer 每 50ms 把 Qt 拽回 work.left()，用户拖走后
      // 立刻弹回（真机回归「拖了没跟随」）。681 改为：
      //   拖 Qt → windowMoved 帧 → Dart 移面板
      //   拖面板 → WindowListener → setWindowRect 驱动 Qt
      expect(mainCpp, isNot(contains('followParentOncePublic()')));
      expect(playerScreen, contains('_RoomSplitWindowListener'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // G. 房间面板态 + 切集广播 + 退房语义
  // ═══════════════════════════════════════════════════════════════

  group('G 房间面板态与退房', () {
    test('G1 房间模式不 attach QtPlayerSession（否则切集不广播）', () {
      // 真凶：Session 接管 onNativeUiCommand 后自己消化 SelectEpisode，
      // 不知道房间的存在 → 房主切集不广播 syncPlay/roomInfo
      final body = _extract(playerScreen, 'Future<bool> _startQtPlayer(');
      expect(body, contains('if (widget.roomCode != null)'));
      expect(body, contains('_wireRoomQtAdapter(adapter)'));
      // 房间分支必须在 attach 之前 return
      final roomIdx = body.indexOf('_wireRoomQtAdapter(adapter)');
      final attachIdx = body.indexOf('QtPlayerSession.attach');
      expect(roomIdx, greaterThan(0));
      expect(attachIdx, greaterThan(roomIdx));
    });

    test('G2 房间接线注入权限 + 意图 + 摆位', () {
      final body = _extract(playerScreen, 'void _wireRoomQtAdapter');
      expect(body, contains('adapter.canControlPlayback = _canControlPlayback'));
      expect(body, contains('adapter.onTransportIntent'));
      expect(body, contains('adapter.onSplitLayout'));
      expect(body, contains('_enterRoomSplitLayout'));
    });

    test('G3 面板态：全窗渲染房间面板，不渲染视频区', () {
      expect(playerScreen, contains('bool get _roomPanelMode'));
      expect(playerScreen, contains('Widget _buildRoomPanelOnly'));
      final body = _extract(playerScreen, 'Widget _buildRoomPanelOnly');
      expect(body, contains('_buildResourcePanel()'));
      // 实底（路由 opaque:false，详情页会透出）
      expect(body, contains('backgroundColor'));
    });

    test('G4 房间面板态在 _qtUiHidden 之后判定（单人仍隐身）', () {
      final build = _extract(playerScreen, 'Widget build(BuildContext context)');
      final hiddenIdx = build.indexOf('if (_qtUiHidden)');
      final roomIdx = build.indexOf('if (_roomPanelMode)');
      expect(hiddenIdx, greaterThan(0));
      expect(roomIdx, greaterThan(hiddenIdx));
    });

    test('G5 退房恢复主窗（并排摆位清理）', () {
      expect(playerScreen, contains('Future<void> _exitRoomSplitLayout'));
      expect(playerScreen, contains('_roomRestoreBounds'));
      final body = _extract(playerScreen, 'Future<void> _exitRoomSplitLayout');
      expect(body, contains('setFollowParent(false)'));
      expect(body, contains('setMaximumSize'));
      // 桌面断点保护（恢复值过窄会触发手机布局）
      expect(body, contains('kShellDesktopBreakpoint'));
    });

    test('G6 房间 RequestExit 走「解散/离开房间」确认', () {
      final body = _extract(playerScreen, 'Future<void> _handleNativeUiCommand');
      expect(body, contains('command is RequestExit'));
      expect(body, contains('_confirmLeaveRoom'));
      // 取消则把 Qt 窗拉回最前
      expect(body, contains('focus()'));
    });

    test('G7 房间资源面板点集加权限门', () {
      // 观众只读：面板点击不生效（命令层之外的第二道门）
      final body = _extract(playerScreen, 'Widget _buildEpisodeListItem');
      expect(body, contains('if (!_isHost) return'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // H. Dart 侧并排摆位纯函数
  // ═══════════════════════════════════════════════════════════════

  group('H 并排摆位纯函数', () {
    test('H1 标准屏：面板贴右、视频占左', () {
      final layout = RoomPanelLayout.compute(
        workArea: const Rect.fromLTWH(0, 0, 1920, 1040),
        currentBounds: const Rect.fromLTWH(100, 100, 1280, 720),
      );
      expect(layout, isNotNull);
      expect(layout!.panelBounds.width, RoomPanelLayout.panelWidth);
      expect(layout.panelBounds.right, 1920);
      expect(layout.videoRect.width, 1920 - RoomPanelLayout.panelWidth);
      expect(layout.videoRect.left, 0);
      // 退房恢复原 bounds
      expect(layout.restoreBounds, const Rect.fromLTWH(100, 100, 1280, 720));
    });

    test('H2 纵向占满工作区（房间面板是列表，越高越好用）', () {
      final layout = RoomPanelLayout.compute(
        workArea: const Rect.fromLTWH(0, 40, 1920, 1000),
        currentBounds: Rect.zero,
      );
      expect(layout!.panelBounds.top, 40);
      expect(layout.panelBounds.height, 1000);
      expect(layout.videoRect.height, 1000);
    });

    test('H3 窄屏放得下时保持标准面板宽（不无谓压缩）', () {
      final layout = RoomPanelLayout.compute(
        workArea: const Rect.fromLTWH(0, 0, 900, 700),
        currentBounds: Rect.zero,
      );
      // 380 + 480 = 860 ≤ 900 → 保持 380，视频区 520
      expect(layout!.panelBounds.width, RoomPanelLayout.panelWidth);
      expect(layout.videoRect.width, 520);
    });

    test('H3b 真正放不下时才压缩面板（不低于 300）', () {
      final layout = RoomPanelLayout.compute(
        workArea: const Rect.fromLTWH(0, 0, 820, 700),
        currentBounds: Rect.zero,
      );
      // 380 + 480 = 860 > 820 → 面板压到 340，视频区保底 480
      expect(layout!.panelBounds.width, 340);
      expect(layout.videoRect.width, RoomPanelLayout.minVideoWidth);
    });

    test('H4 超窄屏放不下双窗 → 返回 null（调用方退回单窗）', () {
      final layout = RoomPanelLayout.compute(
        workArea: const Rect.fromLTWH(0, 0, 700, 600),
        currentBounds: Rect.zero,
      );
      // 700 - 480 = 220 < 300 → 放弃
      expect(layout, isNull);
    });

    test('H5 工作区无效（0 尺寸）→ null，不崩', () {
      expect(
        RoomPanelLayout.compute(workArea: Rect.zero, currentBounds: Rect.zero),
        isNull,
      );
    });

    test('H6 主窗最大尺寸 = 工作区宽 - Qt 最小宽（连最大化一起受限）', () {
      final size = RoomPanelLayout.maxPanelWindowSize(
        const Rect.fromLTWH(0, 0, 1920, 1040),
      );
      expect(size.width, 1920 - RoomPanelLayout.minVideoWidth);
      expect(size.height, 1040);
    });

    test('H7 最大尺寸不低于面板宽（超宽屏不会小于 380）', () {
      final size = RoomPanelLayout.maxPanelWindowSize(
        const Rect.fromLTWH(0, 0, 800, 600),
      );
      // 800 - 480 = 320 < 380 → 取 380
      expect(size.width, RoomPanelLayout.panelWidth);
    });
  });
  // ═══════════════════════════════════════════════════════════════
  // I. 678：进房即摆位 / 高度跟随 / 不堆叠 / 标题栏
  // ═══════════════════════════════════════════════════════════════

  group('I 进房即摆位与缩放约束', () {
    test('I1 预启动成功即接线摆位（未选片也要摆好）', () {
      // 真机回归：只在 _startQtPlayer（有媒体起播）里接线 → 进房间未选片
      // 时两窗根本没摆好（Qt 默认 1280×720 出现在左上）
      final body = _extract(playerScreen, 'Future<void> _ensureQtPlayerProcess(');
      expect(body, contains('widget.roomCode != null'));
      expect(body, contains('_wireRoomQtAdapter(adapter)'));
      expect(body, contains('setState('));
    });

    test('I2 接线幂等（预启动 + 起播不重复摆位）', () {
      expect(playerScreen, contains('bool _roomQtWired'));
      final body = _extract(playerScreen, 'void _wireRoomQtAdapter');
      expect(body, contains('if (_roomQtWired) return'));
      expect(body, contains('_roomQtWired = true'));
    });

    test('I3 Qt 高度跟随 Flutter 窗（不再固定工作区全高）', () {
      final body = _extract(mpvCpp, 'void MpvWindow::followParentOnce');
      // 纵向取 Flutter 窗 top/bottom 并夹紧到工作区
      expect(body, contains('parentLogical.top()'));
      expect(body, contains('parentLogical.bottom()'));
      expect(body, contains('qMax(parentLogical.top(), work.top())'));
      expect(body, contains('qMin(parentLogical.bottom(), work.bottom())'));
      // 不能再用固定 work.top()/work.height() 作为窗口纵向
      expect(body, isNot(contains('const QRect next(left, work.top()')));
    });

    test('I4 宽度不足时**保持上一有效矩形**（不撑大 → 不堆叠）', () {
      final body = _extract(mpvCpp, 'void MpvWindow::followParentOnce');
      // 真机回归：旧实现会把 w 强行撑到最小宽，越过 Flutter 窗左缘
      // → 面板压在视频上（截图）。现在改为不足即 return（保持不动）。
      expect(body, contains('if (w < kMinWidth) return'));
      // 不得出现「赋值式撑大」（旧写法的特征）
      expect(
        body,
        isNot(contains(RegExp(r'if \(w < kMinWidth\)\s*w\s*='))),
        reason: '撑大 w 会越过 Flutter 窗左缘造成两窗堆叠',
      );
      expect(mpvCpp, contains('constexpr int kMinWidth = 480'));
    });

    test('I5 高度不足时同样保持不动（不闪不叠）', () {
      final body = _extract(mpvCpp, 'void MpvWindow::followParentOnce');
      expect(body, contains('if (h < kMinHeight) return'));
      expect(body, contains('kMinHeight'));
    });

    test('I6 面板窗最小尺寸注入（320×360）', () {
      final body = _extract(playerScreen, 'Future<void> _applyRoomSplitLayout');
      expect(body, contains('setMinimumSize'));
      expect(body, contains('RoomPanelLayout.minPanelWidth'));
      expect(body, contains('RoomPanelLayout.minPanelHeight'));
      // 常量值必须与 Qt 侧一致
      expect(RoomPanelLayout.minPanelWidth, 320);
      // 681：500 → 360（与 Qt kMinHeight 一致，用户能自由压矮）
      expect(RoomPanelLayout.minPanelHeight, 360);
      // Qt 侧 kMinPanelWidth 与 Dart 对齐
      expect(mpvCpp, contains('kMinPanelWidth = 320'));
    });

    test('I7 退房放开最小/最大尺寸限制', () {
      final body = _extract(playerScreen, 'Future<void> _exitRoomSplitLayout');
      expect(body, contains('setMaximumSize'));
      expect(body, contains('setMinimumSize'));
      expect(body, contains('_roomQtWired = false'));
    });

    test('I8 房间模式去掉最大化/最小化按钮', () {
      final body = _extract(playerScreen, 'Future<void> _applyRoomSplitLayout');
      expect(body, contains('WindowsWindowStyle.setRoomChrome(true)'));
      final exit = _extract(playerScreen, 'Future<void> _exitRoomSplitLayout');
      expect(exit, contains('WindowsWindowStyle.setRoomChrome(false)'));
    });

    test('I9 标题栏样式位运算正确（去/恢复 MAXIMIZEBOX+MINIMIZEBOX）', () {
      // WS_MAXIMIZEBOX = 0x10000, WS_MINIMIZEBOX = 0x20000
      const withBoxes = 0x00CF0000;  // 含两个按钮
      final stripped = WindowsWindowStyle.stripMaxMinBoxes(withBoxes);
      expect(stripped & 0x00010000, 0, reason: 'WS_MAXIMIZEBOX 未清除');
      expect(stripped & 0x00020000, 0, reason: 'WS_MINIMIZEBOX 未清除');
      // 其它位不动（WS_THICKFRAME 拖边缩放必须保留）
      expect(stripped & 0x00040000, isNot(0), reason: 'WS_THICKFRAME 被误删');
      // 恢复
      final restored = WindowsWindowStyle.restoreMaxMinBoxes(stripped);
      expect(restored, withBoxes);
      expect(WindowsWindowStyle.hasMaxMinBoxes(withBoxes), isTrue);
      expect(WindowsWindowStyle.hasMaxMinBoxes(stripped), isFalse);
    });

    test('I10 标题栏调整发 SWP_FRAMECHANGED（否则按钮不刷新）', () {
      final src = read('lib/services/platform/windows_window_style.dart');
      expect(src, contains('SWP_FRAMECHANGED'));
      expect(src, contains('SetWindowPos'));
      expect(src, contains('FLUTTER_RUNNER_WIN32_WINDOW'));
      // 保留关闭按钮：不得碰 WS_SYSMENU
      expect(src, isNot(contains('WS_SYSMENU')));
    });

    test('I11 找不到主窗时静默跳过（不影响房间功能）', () {
      final src = read('lib/services/platform/windows_window_style.dart');
      expect(src, contains('未找到主窗口'));
      expect(src, contains('catch (e)'));
    });
  });
  // ═══════════════════════════════════════════════════════════════
  // J. 678：房间分享控件 / Qt 播放窗内资源面板
  // ═══════════════════════════════════════════════════════════════

  group('J 房间分享与 Qt 资源面板', () {
    test('J1 资源面板头部含分享按钮（仅房主）', () {
      final body = _extract(playerScreen, 'Widget _buildResourcePanel()');
      expect(body, contains('Icons.share'));
      expect(body, contains('_showShareRoomDialog'));
      // 观众隐藏（对齐 Flutter 顶栏 showShare + 安卓/鸿蒙同款）
      expect(body, contains('_roomData != null && _isHost'));
    });

    test('J2 分享弹窗期间 Qt 播放窗让位（否则弹窗被顶层窗盖住）', () {
      final body = _extract(playerScreen, 'Future<void> _showShareRoomDialog()');
      expect(body, contains('_suspendQtForDialog'));
      expect(body, contains('_resumeQtAfterDialog'));
      final suspend = _extract(playerScreen, 'Future<bool> _suspendQtForDialog()');
      expect(suspend, contains('setWindowVisible(false)'));
      final resume = _extract(playerScreen, 'Future<void> _resumeQtAfterDialog');
      expect(resume, contains('setWindowVisible(true)'));
      expect(resume, contains('focus()'));
    });

    test('J3 Qt 适配器与 C++ 支持 setWindowVisible 命令', () {
      expect(adapterDart, contains('void setWindowVisible(bool visible)'));
      expect(adapterDart, contains("'type': 'setWindowVisible'"));
      expect(mpvH, contains('Q_INVOKABLE void setWindowVisible(bool visible)'));
      expect(mpvCpp, contains('void MpvWindow::setWindowVisible'));
      expect(mainCpp, contains('setWindowVisible'));
    });

    test('J4 679：Qt 资源面板已彻底移除（用户要求剔除）', () {
      // 真机回归：上一版按「参考 Flutter 房间模式」加了 Qt 窗内 320 宽
      // 资源侧栏，与 Flutter 面板窗重复 → 用户要求剔除。
      expect(File('$dir/src/qml/RoomPanel.qml').existsSync(), isFalse,
          reason: 'RoomPanel.qml 应已删除');
      expect(overlayQml, isNot(contains('RoomPanel {')));
      expect(bottomBar, isNot(contains('toggleResourcePanel')));
      final cmake = read('$dir/CMakeLists.txt');
      expect(cmake, isNot(contains('RoomPanel')));
      // PlayerState 不再解析面板字段（去注释后判定——注释里提到字段名
      // 是「说明为什么不需要」，不算解析）
      String codeOnly(String src) => src
          .split('\n')
          .where((l) {
            final t = l.trimLeft();
            return !t.startsWith('//') && !t.startsWith('///');
          })
          .join('\n');
      expect(codeOnly(stateH), isNot(contains('resourceGroups')));
      expect(codeOnly(stateH), isNot(contains('resourcePanelOpen')));
      expect(codeOnly(stateCpp), isNot(contains('setResourceGroups')));
    });

    test('J5 679：Flutter 资源面板保留（房间资源只在这一侧操作）', () {
      // Qt 侧删掉，但 Flutter 面板窗的资源列表必须还在
      final panel = _extract(playerScreen, 'Widget _buildResourcePanel()');
      expect(panel, contains('_resourceGroups'));
      expect(panel, contains('_buildGroupWidget'));
      expect(panel, contains('_buildBroadcastBoardInPanel'));
      // 分享入口保留（仅房主）
      expect(panel, contains('Icons.share'));
      expect(panel, contains('_showShareRoomDialog'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // K. 679：无边框 / 双向跟随 / 关窗退出确认
  // ═══════════════════════════════════════════════════════════════

  group('K 无边框与双向跟随', () {
    test('K1 687：Qt 窗边框按房间态切换（房间无边框 / 单人带三钮）', () {
      // 【结论反转】679 时这里是「全局无边框」；687 真机反馈单人播放
      // 也需要最小化/最大化/关闭三钮。
      //
      // 现在：QML 初始 `flags: Qt.Window`（带边框），进房时 C++ 的
      // `setRoomChrome(true)` 改 GWL_STYLE 去掉边框——**不能**用 QML 改
      // flags（会销毁重建窗口 → 播放中断、wid 绑定失效黑屏）。
      expect(mainQml, contains('flags: Qt.Window'));
      expect(mainQml, isNot(contains('FramelessWindowHint')));
      // 680：仍保留 Qt.Window 类型位（否则 WS_POPUP → 不进任务栏）
      expect(mpvH, contains('Q_INVOKABLE void setRoomChrome(bool room)'));
      expect(mpvCpp, contains('void MpvWindow::setRoomChrome(bool room)'));
    });

    test('K2 698 N81：返回按钮已移除', () {
      expect(topBar, isNot(contains('Icons.arrowBack')));
    });

    test('K3 顶栏拖拽区走 startSystemMove', () {
      expect(topBar, contains('startSystemMove'));
      expect(topBar, contains('MouseArea'));
      expect(mpvH, contains('Q_INVOKABLE void startSystemMove()'));
      expect(mpvCpp, contains('host_->startSystemMove()'));
    });

    test('K4 边缘拉伸走 startSystemResize（位掩码 1/2/4/8）', () {
      expect(mpvH, contains('Q_INVOKABLE void startSystemResize(int edges)'));
      expect(mpvCpp, contains('startSystemResize'));
      expect(mpvCpp, contains('Qt::LeftEdge'));
      expect(mpvCpp, contains('Qt::BottomEdge'));
      expect(mainCpp, contains('startSystemResize'));
    });

    test('K5 windowMoved 帧协议（Qt → Dart）', () {
      expect(pipeH, contains('sendWindowMoved'));
      expect(pipeCpp, contains('"windowMoved"'));
      expect(pipeDart, contains("type == 'windowMoved'"));
      expect(pipeDart, contains('get windowMoved'));
      expect(adapterDart, contains('onWindowMoved'));
      expect(playerScreen, contains('_followQtWindow'));
    });

    test('K6 防回环：程序性 setGeometry 不回传', () {
      expect(mpvH, contains('applyingProgrammaticGeometry_'));
      // 三处程序性移动都要置位
      final src = mpvCpp;
      final guards = RegExp(r'applyingProgrammaticGeometry_ = true')
          .allMatches(src)
          .length;
      expect(guards, greaterThanOrEqualTo(3),
          reason: '跟随/摆位/退全屏三处都必须屏蔽回传');
      // 几何变化回调里必须检查该标志
      expect(src, contains('if (applyingProgrammaticGeometry_'));
    });

    test('K7 用户移动回传有去重（拖动中不逐像素发帧）', () {
      expect(mpvCpp, contains('lastUserRect_'));
      expect(mainCpp, contains('setInterval(80)'));
    });
  });

  group('K8 关窗退出确认', () {
    test('K8 房间模式拦截主窗关闭', () {
      expect(playerScreen, contains('_setupRoomCloseInterception'));
      expect(playerScreen, contains('setPreventClose(true)'));
      expect(read('lib/services/room/room_exit_request.dart'),
          contains('class RoomExitRequest'));
      expect(read('lib/services/room/room_exit_request.dart'),
          contains('ValueNotifier<int> seq'));
    });

    test('K9 观众也弹确认框（旧实现观众直接退房）', () {
      final body = _extract(playerScreen, 'Future<bool> _confirmLeaveRoom()');
      expect(body, isNot(contains('if (!_isHost || widget.roomCode == null)')));
      expect(body, contains("isHost ? '解散房间' : '离开房间'"));
    });

    test('K10 解散广播只发一次（旧实现连发两次）', () {
      final raw = _extract(playerScreen, 'Future<bool> _confirmLeaveRoom()');
      // 去注释后统计——注释里提到旧实现「连发两次」不算代码
      final body = raw
          .split('\n')
          .where((l) {
            final t = l.trimLeft();
            return !t.startsWith('//') && !t.startsWith('///');
          })
          .join('\n');
      final count = RegExp(r'actionRoomDestroyed').allMatches(body).length;
      expect(count, 1, reason: 'actionRoomDestroyed 只能出现一次');
      // 观众走 leave
      expect(body, contains("action: 'leave'"));
    });

    test('K11 取消则不关 Qt 窗（只把播放窗拉回最前）', () {
      final body = _extract(playerScreen, 'Future<void> _handleRoomExitRequest');
      expect(body, contains('if (!shouldExit)'));
      expect(body, contains('focus()'));
      expect(body, contains('closeQtPlayer'));
    });

    test('K12 拦截释放（防应用永远关不掉）', () {
      expect(playerScreen, contains('_releasePreventClose'));
      expect(playerScreen, contains('setPreventClose(false)'));
      // dispose 里必须兜底释放 + 摘监听
      final dispose = _extract(playerScreen, 'void dispose()');
      expect(dispose, contains('_releasePreventClose'));
      expect(dispose, contains('removeListener(_onRoomExitRequested)'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // L. 679：房间面板液态玻璃化
  // ═══════════════════════════════════════════════════════════════

  group('L 房间面板玻璃化', () {
    test('L1 底层是近黑渐变而非实色（玻璃才有折射层次）', () {
      final body = _extract(playerScreen, 'Widget _buildRoomPanelOnly()');
      expect(body, isNot(contains('backgroundColor: const Color(0xFF12121C)')));
      expect(body, contains('Colors.transparent'));
      expect(body, contains('_RoomPanelBackdrop'));
      expect(body, contains('_GlowOrb'));
      // 渐变底色
      expect(playerScreen, contains('class _RoomPanelBackdrop'));
      expect(playerScreen, contains('Color(0xFF0B0B10)'));
    });

    test('L2 头部/列表/分组/行/播报板都是玻璃卡', () {
      final panel = _extract(playerScreen, 'Widget _buildResourcePanel()');
      expect(panel, contains('GlassContainer'));
      expect(panel, contains('popup: true'));
      final group = _extract(playerScreen, 'Widget _buildGroupWidget');
      expect(group, contains('GlassContainer'));
      final season = _extract(playerScreen, 'Widget _buildSeasonWidget');
      expect(season, contains('GlassContainer'));
      final item = _extract(playerScreen, 'Widget _buildEpisodeListItem');
      expect(item, contains('GlassContainer'));
      final bcast = _extract(playerScreen, 'Widget _buildBroadcastBoardInPanel');
      expect(bcast, contains('GlassContainer'));
    });

    test('L3 用播放器弹层深色磨砂变体（popup: true = 65%）', () {
      // popup:true → GlassConfig.playerPanelBase（0xA6 = 65%）
      expect(playerScreen, contains('popup: true'));
      expect(read('lib/widgets/glass/glass_config.dart'),
          contains('playerPanelBase = Color(0xA61A1D23)'));
    });

    test('L4 光斑透明度 ≤8%（磨砂感不要太重）', () {
      final body = _extract(playerScreen, 'Widget _buildRoomPanelOnly()');
      // 0x14 = 8%, 0x0F = 6%
      expect(body, contains('Color(0x146366F1)'));
      expect(body, contains('Color(0x0F8B5CF6)'));
      expect(playerScreen, contains('class _GlowOrb'));
    });

    test('L5 不改 GlassConfig 既有常量（保护其他页面）', () {
      // panelTint 被 test/native_player_layout_test.dart 锁死
      expect(read('lib/widgets/glass/glass_config.dart'),
          contains('panelTint = Color(0x1F1A1D23)'));
    });

    test('L6 选中集加主色描边', () {
      final item = _extract(playerScreen, 'Widget _buildEpisodeListItem');
      expect(item, contains('Border.all'));
      expect(item, contains('Color(0xFF6366F1)'));
      expect(item, contains('width: 2'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // M. 679：资源分组展开动画
  // ═══════════════════════════════════════════════════════════════

  group('M 展开动画', () {
    test('M1 分组用 AnimatedSize + AnimatedOpacity + AnimatedRotation', () {
      final body = _extract(playerScreen, 'Widget _buildGroupWidget');
      expect(body, contains('AnimatedSize'));
      expect(body, contains('AnimatedOpacity'));
      expect(body, contains('AnimatedRotation'));
      expect(body, contains('ClipRect'));
    });

    test('M2 箭头旋转 90°（turns 0 → 0.25，不换图标）', () {
      final body = _extract(playerScreen, 'Widget _buildGroupWidget');
      expect(body, contains('turns: group.collapsed ? 0.0 : 0.25'));
      // 固定 chevron_right，不再按状态换 expand_more
      expect(body, contains('Icons.chevron_right'));
      expect(body, isNot(contains('Icons.expand_more')));
    });

    test('M3 季分组同款动画', () {
      final body = _extract(playerScreen, 'Widget _buildSeasonWidget');
      expect(body, contains('AnimatedSize'));
      expect(body, contains('AnimatedOpacity'));
      expect(body, contains('AnimatedRotation'));
      expect(body, contains('turns: season.collapsed ? 0.0 : 0.25'));
    });

    test('M4 收起态宽度占满（防宽度抖动）', () {
      for (final sig in [
        'Widget _buildGroupWidget',
        'Widget _buildSeasonWidget',
      ]) {
        final body = _extract(playerScreen, sig);
        expect(body, contains('SizedBox(width: double.infinity)'),
            reason: '$sig 收起态必须占满宽度');
      }
    });

    test('M5 时长/曲线常量复用（不两处硬编码）', () {
      expect(playerScreen, contains('_kExpandDuration'));
      expect(playerScreen, contains('_kExpandCurve'));
      expect(playerScreen,
          contains('Duration(milliseconds: 220)'));
      expect(playerScreen, contains('Curves.easeOutCubic'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // N. 680：跟随挂起 / 8 向拉伸 / 任务栏 / 三端分享统一
  // ═══════════════════════════════════════════════════════════════

  group('N 跟随挂起与窗口拉伸', () {
    test('N1 拖动/拉伸时挂起跟随托管（否则被拽回原位）', () {
      expect(mpvH, contains('followParentSuspended_'));
      expect(mpvH, contains('suspendFollowForUserGesture'));
      final move = _extract(mpvCpp, 'void MpvWindow::startSystemMove()');
      expect(move, contains('suspendFollowForUserGesture()'));
      final resize = _extract(mpvCpp, 'void MpvWindow::startSystemResize');
      expect(resize, contains('suspendFollowForUserGesture()'));
      // followParentOnce 必须检查挂起标志
      final follow = _extract(mpvCpp, 'void MpvWindow::followParentOnce');
      expect(follow, contains('if (followParentSuspended_) return'));
    });

    test('N2 停手 400ms 后回传最终矩形（不是让 Qt 跟随 Flutter）', () {
      final body = _extract(mpvCpp, 'void MpvWindow::suspendFollowForUserGesture');
      expect(body, contains('setSingleShot(true)'));
      expect(body, contains('start(400)'));
      expect(body, contains('followParentSuspended_ = false'));
      // 【680 真机回归】恢复回调曾错调 followParentOnce()（让 Qt 跟随
      // Flutter，方向相反 → 用户拖走后立刻被拽回，"拖了没用"）。
      // 正确做法：回传当前几何，让 Dart 把面板贴过来。
      expect(body, isNot(contains('followParentOnce();')));
      expect(body, contains('emit userWindowMoved('));
    });

    test('N3 拖动中几何变化续期（不会中途恢复）', () {
      final count =
          RegExp(r'suspendResumeTimer_->start\(400\)').allMatches(mpvCpp).length;
      expect(count, greaterThanOrEqualTo(5),
          reason: '4 个几何回调 + 1 个入口都要续期');
    });

    test('N4 8 向拉伸热区（WindowResizeEdges.qml）', () {
      final edges = read('$dir/src/qml/WindowResizeEdges.qml');
      // 8 个 MouseArea：4 边 + 4 角
      expect(RegExp(r'MouseArea \{').allMatches(edges).length, 8);
      // 位掩码 1/2/4/8 及组合
      for (final m in ['1 | 2', '4 | 2', '1 | 8', '4 | 8']) {
        expect(edges, contains('startSystemResize($m)'));
      }
      expect(edges, contains('startSystemResize(1)'));
      expect(edges, contains('startSystemResize(4)'));
      expect(edges, contains('startSystemResize(2)'));
      expect(edges, contains('startSystemResize(8)'));
      // 光标形态
      expect(edges, contains('Qt.SizeHorCursor'));
      expect(edges, contains('Qt.SizeVerCursor'));
      expect(edges, contains('Qt.SizeFDiagCursor'));
      expect(edges, contains('Qt.SizeBDiagCursor'));
    });

    test('N5 WindowResizeEdges 装配 + CMake 双处注册', () {
      expect(overlayQml, contains('WindowResizeEdges {'));
      final cmake = read('$dir/CMakeLists.txt');
      final qmlFiles = cmake.substring(
        cmake.indexOf('QML_FILES'),
        cmake.indexOf('# ── EvolveUI 资产'),
      );
      expect(qmlFiles, contains('src/qml/WindowResizeEdges.qml'));
      final alias = cmake.substring(
        cmake.indexOf('foreach(_qml Main Overlay'),
        cmake.indexOf('# EvolveUI vendor'),
      );
      expect(alias, contains('WindowResizeEdges'));
    });
  });

  group('N6 任务栏与三端分享统一', () {
    test('N6 两个窗口都进任务栏（Qt 保留 Qt.Window + WS_EX_APPWINDOW）', () {
      // QML 层：类型位不能丢（687 起初始带边框，但仍必须是 Qt.Window）
      expect(mainQml, contains('flags: Qt.Window'));
      // C++ 层兜底：清 owner + 强制 APPWINDOW + FRAMECHANGED
      expect(mainCpp, contains('WS_EX_APPWINDOW'));
      expect(mainCpp, contains('GWLP_HWNDPARENT, 0'));
      expect(mainCpp, contains('SWP_FRAMECHANGED'));
      expect(mainCpp, contains('ensureTaskbarEntry'));
      // 必须在 showWindows 里、show() 之后调用
      final show = _extract(mainCpp, 'const auto showWindows');
      expect(show, contains('ensureTaskbarEntry()'));
      expect(show.indexOf('host->show()'),
          lessThan(show.indexOf('ensureTaskbarEntry()')));
    });

    test('N7 控件悬浮层仍是 Qt::Tool（不抢任务栏图标）', () {
      expect(mainCpp, contains('Qt::Tool | Qt::FramelessWindowHint'));
      expect(overlayQml, contains('Qt.Tool | Qt.FramelessWindowHint'));
    });

    test('N8 安卓分享移到房间面板头部（不在顶栏尾簇）', () {
      final kt = read('android/app/src/main/kotlin/com/himi/syncwatch/'
          'nativeplayer/NativePlayerScreenView.kt');
      // 面板头部有 share
      final header = kt.substring(
        kt.indexOf('roomPanelHeader.addView(roomPanelRole'),
        kt.indexOf('roomPanelHeader,'),
      );
      expect(header, contains('shareButton'));
      // 顶栏尾簇不再加 share（去注释后判定——注释里提到旧写法是说明用）
      final ktCode = kt
          .split('\n')
          .where((l) {
            final t = l.trimLeft();
            return !t.startsWith('//');
          })
          .join('\n');
      expect(ktCode, isNot(contains('topTail.addView(shareButton')));
      // 显隐：房间 + 房主
      expect(kt, contains('if (state.isRoom && state.isHost) VISIBLE else GONE'));
    });

    test('N9 鸿蒙分享移到房间面板头部（顶栏已移除）', () {
      final ets = read('plugins/himi_mpv_ohos/ohos/src/main/ets/components/'
          'native/HimiNativePlayerView.ets');
      // 面板头部有 share
      final panel = ets.substring(
        ets.indexOf('RoomPanel() {'),
        ets.indexOf('// ── 分组列表'),
      );
      expect(panel, contains('ICON_SHARE'));
      expect(panel, contains('shareRoom()'));
      expect(panel, contains('if (this.roomIsHost)'));
    });

    test('N16 CI 查 GitHub API 的 step 必须注入 token（防限流）', () {
      // 真机回归 43080826078：release.yml 的「编译 Qt 播放器」缺
      // `env: GITHUB_TOKEN` → 匿名 API 限额（60/h，共享 runner IP）
      // → "API rate limit exceeded" → build-windows 失败。
      final release = read('.github/workflows/release.yml');
      final steps = release.split('- name:');
      for (final step in steps) {
        if (!step.contains('Invoke-RestMethod') &&
            !step.contains('api.github.com')) {
          continue;
        }
        expect(step, contains('GITHUB_TOKEN'),
            reason: '查 GitHub API 的 step 必须注入 token（否则被限流）');
      }
    });

    test('O1 删除 50ms 跟随轮询（拖动不再被拽回原位）', () {
      // 真机回归：syncTimer 每 50ms 调 followParentOnce() → 用户拖走
      // Qt 窗 400ms 后就被拽回屏幕左缘（`left = work.left()` 写死）。
      final mainSrc = read('$dir/src/main.cpp');
      expect(mainSrc, isNot(contains('followParentOncePublic()')));
      // Dart 侧不再启用自动托管
      expect(playerScreen, isNot(contains('qt.setFollowParent(true)')));
    });

    test('O8 进房摆位时记录 Qt 宽度（否则拖面板时 Qt 不动）', () {
      // 真机回归：刚进房拖面板，Qt 窗纹丝不动、两窗堆叠。
      // 根因 `_lastQtWidth` 只在 onWindowMoved（用户拖 Qt 窗）时更新，
      // 进房首次摆位后它仍是 0 → `_pushPanelRectToQt` 里 `qtW <= 0`
      // 直接 return。
      final body = _extract(playerScreen, 'Future<void> _applyRoomSplitLayout');
      expect(body, contains('_lastQtWidth'));
      final vwIdx = body.indexOf('_lastQtWidth = vw');
      expect(vwIdx, greaterThan(0),
          reason: '进房摆位必须记录 Qt 宽度');
      // 必须在 setWindowRect 之前记录
      final rectIdx = body.indexOf('qt.setWindowRect(');
      expect(vwIdx, lessThan(rectIdx));
    });

    test('O2 面板窗 move/resize 监听（拖面板 → 驱动 Qt 跟随）', () {
      expect(playerScreen, contains('_RoomSplitWindowListener'));
      expect(playerScreen, contains('windowManager.addListener'));
      expect(playerScreen, contains('windowManager.removeListener'));
      expect(playerScreen, contains('void _attachSplitWindowListener()'));
      expect(playerScreen, contains('void _detachSplitWindowListener()'));
      // dispose 里必须注销
      final dispose = _extract(playerScreen, 'void dispose()');
      expect(dispose, contains('_detachSplitWindowListener()'));
      // 类实现 WindowListener
      final listener = _extract(playerScreen, 'class _RoomSplitWindowListener');
      expect(listener, contains('with WindowListener'));
      expect(listener, contains('onWindowMove'));
      expect(listener, contains('onWindowResized'));
    });

    test('O3 防回环：程序性 setBounds 期间不反向驱动 Qt', () {
      expect(playerScreen, contains('bool _applyingFollowBounds'));
      final follow = _extract(playerScreen, 'Future<void> _followQtWindow');
      expect(follow, contains('_applyingFollowBounds = true'));
      expect(follow, contains('_applyingFollowBounds = false'));
      final changed = _extract(playerScreen, 'void _onPanelWindowChanged()');
      expect(changed, contains('if (_applyingFollowBounds) return'));
    });

    test('O4 拖面板 → Qt 矩形：左侧平移 + 等高 + 宽度不变', () {
      final body = _extract(playerScreen, 'Future<void> _pushPanelRectToQt');
      // Qt 在面板左侧
      expect(body, contains('final qtX = b.left - qtW'));
      // 等高、同 y
      expect(body, contains('y: b.top.round()'));
      expect(body, contains('h: b.height.round()'));
      // 宽度保持
      expect(body, contains('w: qtW.round()'));
      expect(playerScreen, contains('double _lastQtWidth'));
    });

    test('O5 Qt 拖动 → 面板平移 + 等高（宽度保持）', () {
      final body = _extract(playerScreen, 'Future<void> _followQtWindow');
      expect(body, contains('final panelLeft = x + w'));
      expect(body, contains('Rect.fromLTWH(panelLeft, y, panelW, h)'));
      // 保持自身宽度（不再用 screenW - panelLeft 算）
      expect(body, contains('var panelW = cur.width'));
    });

    test('O6 面板高度可调（min 360 + max 留余量）', () {
      expect(RoomPanelLayout.minPanelHeight, 360);
      final apply = _extract(playerScreen, 'Future<void> _applyRoomSplitLayout');
      // maxH 必须留余量，否则初始即最大、无法调高
      expect(apply, contains('maxH + 200'));
    });

    test('O7 程序性 setGeometry 同步 lastUserRect_（防异步回传抖动）', () {
      final body = _extract(mpvCpp, 'void MpvWindow::setWindowRect');
      expect(body, contains('lastUserRect_ = next'));
    });

    test('N17 面板跟随 Qt：等高 + 位置贴右 + 保持自身宽度', () {
      final body = _extract(playerScreen, 'Future<void> _followQtWindow');
      // 位置 = Qt 右边缘
      expect(body, contains('final panelLeft = x + w'));
      // 高度 = Qt 高度（等高）
      expect(body, contains('Rect.fromLTWH(panelLeft, y, panelW, h)'));
      // 681：保持自身宽度（不再用 screenW - panelLeft 算 → 不会抽动）
      expect(body, contains('var panelW = cur.width'));
      // 防回环
      expect(body, contains('_applyingFollowBounds = true'));
    });

    test('N15 删除在播资源时 Qt 引擎也要卸载（真机回归「删了还在放」）', () {
      final body = _extract(playerScreen, 'void _removeEpisode(');
      // 两个引擎都要清：本页空闲引擎 + Qt 真实引擎
      expect(body, contains('unloadMedia()'));
      expect(body, contains('MpvSessionPlatform.activeQtAdapter'));
      expect(body, contains('qt.unloadMedia()'));
      // Qt 适配器必须有 unloadMedia
      expect(adapterDart, contains('Future<void> unloadMedia()'));
      expect(adapterDart, contains("'type': 'stop'"));
      // Qt 侧实现：stopPlayback（不是只 pause）
      expect(mpvH, contains('void stopPlayback()'));
      expect(mpvCpp, contains('void MpvWindow::stopPlayback()'));
      expect(mpvCpp, contains('mpv_command_string(mpv_, "stop")'));
      expect(mainCpp, contains('mpv.stopPlayback()'));
      // 删完后要重推状态（Qt 据此显示「请从资源面板选择」占位）
      expect(body, contains('_syncNativePanelData()'));
    });

    test('N14 房间被解散时关闭 Qt 窗 + 回首页（观众端真机回归）', () {
      // 房主解散 → 观众收到 actionRoomDestroyed → 弹提示 + 回首页。
      // 但 Qt 播放窗是独立顶层窗口，不显式关闭就会一直挂在桌面上。
      final body = _extract(playerScreen, 'void _showRoomDestroyedDialog()');
      // 【关键】不能依赖 _roomQtActive（它要求 isAlive，进程刚断时会漏）
      expect(body, isNot(contains('if (_roomQtActive)')));
      expect(body, contains('closeQtPlayer()'));
      // 回首页（popUntilFirst → popUntil(isFirst)）
      expect(body, contains('popUntilFirst: true'));
      // 解散中保持面板态（防页面闪跳）
      expect(body, contains('_roomDestroying = true'));
      expect(playerScreen, contains('bool _roomDestroying'));
      final mode = _extract(playerScreen, 'bool get _roomPanelMode');
      expect(mode, contains('_roomDestroying || _roomQtActive'));
    });

    test('N11 关窗分发：房间态只发请求、不关 Qt（真机回归「退出没生效」）', () {
      // 【根因】window_manager 的 WM_CLOSE 是「先发 close 事件、再检查
      // IsPreventClose()」——所以 onWindowClose 在拦截态也会触发。
      // 旧实现无条件 closeQtPlayer() → 点 X 直接关掉 Qt 窗、房间悬空。
      final mainSrc = read('lib/main.dart');
      // 708：main.dart 现有两个 onWindowClose（新增窗口几何保存 listener）
      // ——取 _QtPlayerWindowCloseListener 类之后的那份。
      final qtPart =
          mainSrc.substring(mainSrc.indexOf('class _QtPlayerWindowCloseListener'));
      final listener = _extract(qtPart, 'void onWindowClose()');
      expect(listener, contains('RoomExitRequest.hasRoomListener'));
      expect(listener, contains('RoomExitRequest.request()'));
      // 房间分支必须在 closeQtPlayer 之前 return
      final reqIdx = listener.indexOf('RoomExitRequest.request()');
      final closeIdx = listener.indexOf('closeQtPlayer()');
      expect(reqIdx, greaterThan(0));
      expect(closeIdx, greaterThan(reqIdx));
      expect(listener.indexOf('return;'), lessThan(closeIdx));
    });

    test('N12 房间监听者标记 attach/detach', () {
      final req = read('lib/services/room/room_exit_request.dart');
      expect(req, contains('static bool get hasRoomListener'));
      expect(req, contains('static void attach()'));
      expect(req, contains('static void detach()'));
      // 播放页：进房注册、dispose 注销
      expect(playerScreen, contains('RoomExitRequest.attach()'));
      final dispose = _extract(playerScreen, 'void dispose()');
      expect(dispose, contains('RoomExitRequest.detach()'));
    });

    test('N13 确认退出后先释放拦截再退页（否则主窗关不掉）', () {
      final body =
          _extract(playerScreen, 'Future<void> _handleRoomExitRequest');
      final releaseIdx = body.indexOf('_releasePreventClose()');
      final popIdx = body.indexOf('_safePopPlayerPage()');
      expect(releaseIdx, greaterThan(0));
      expect(popIdx, greaterThan(releaseIdx),
          reason: '必须先 setPreventClose(false) 再退页');
      expect(body, contains('RoomExitRequest.detach()'));
    });

    test('N18 安卓/鸿蒙房间资源面板只走原生层（防两层重影）', () {
      // 真机回归（安卓截图）：Flutter `_buildResourcePanel()` 与原生
      // `roomPanel` 同时渲染 → 文字两层错位重影。
      final body = _extract(playerScreen, 'Widget _buildResponsiveLayout()');
      expect(body, contains('roomNativePanel'));
      expect(body, contains('Platform.isAndroid'));
      expect(body, contains('_nativeUiActive'));
      expect(body, contains('_roomUiShouldBeNative'));
      // 面板显示条件必须排除原生接管的情况
      expect(body, contains('!roomNativePanel'));
    });

    test('N10 安卓/鸿蒙面板：不透明底 + 描边（防 SurfaceView 重影）', () {
      final kt = read('android/app/src/main/kotlin/com/himi/syncwatch/'
          'nativeplayer/NativePlayerScreenView.kt');
      // 【680 真机回归：面板文字两层重影】安卓视频层是 SurfaceView
      // （独立硬件合成层），半透明大面积容器压在它上面会被重复合成。
      // 面板底必须不透明（0xFF1A1D23），只保留描边/圆角/卡片化观感。
      expect(kt, contains('setColor(0xFF1A1D23.toInt())'));
      expect(kt, isNot(contains('setColor(0xA61A1D23.toInt())')));
      expect(kt, contains('0x33FFFFFF'));
      expect(kt, contains('cornerRadius = dp(16)'));
      final ets = read('plugins/himi_mpv_ohos/ohos/src/main/ets/components/'
          'native/HimiNativePlayerView.ets');
      // 鸿蒙 XComponent 与 SurfaceView 同构 → 同样用不透明底
      expect(ets, contains('ROOM_PANEL_SOLID_BG'));
      expect(ets, contains("'#FF1A1D23'"));
      expect(ets, contains('.backgroundColor(ROOM_PANEL_SOLID_BG)'));
      expect(ets, contains('ROOM_PANEL_GLASS_RIM'));
      expect(ets, contains('ROOM_GROUP_GLASS_BG'));
    });
  });

  group('766 空房视频窗显示（预热隐藏态解除）', () {
    test('Qt 侧：setWindowVisible(true) 首次显示走 showWindows 全套', () {
      // 预热窗口（670 隐藏待命）首次显示必须补 showWindows()（show +
      // 680 任务栏条目 + overlay）——空房进房永远没有 load，不补则
      // hostVisible 恒 false（真机回归：只剩面板窗）。
      final idx = mainCpp.indexOf('QLatin1String("setWindowVisible")');
      expect(idx, greaterThan(0), reason: 'setWindowVisible 命令分支缺失');
      final branch = mainCpp.substring(idx, idx + 900);
      expect(branch, contains('if (visible && !windowsShown)'));
      expect(branch, contains('showWindows();'));
    });

    test('Dart 侧：进房接线即发 setWindowVisible(true)', () {
      // _wireRoomQtAdapter 尾部必须发显示命令（幂等；与 load 弹出不冲突）。
      expect(playerScreen, contains('adapter.setWindowVisible(true);'));
    });
  });
}

/// 从源码里截取一个方法/函数的实现体（按大括号配平）。

///
/// 【必须跳过参数列表里的花括号】Dart 的命名参数写成 `({int? x})`，
/// 直接数 `{` 会在参数列表处误判（`_switchToEpisode` / `_startQtPlayer`
/// 都是这种签名）。这里先走到参数列表结束（括号配平），再开始数花括号。
String _extract(String source, String signature) {
  final idx = source.indexOf(signature);
  if (idx < 0) {
    fail('未找到: $signature');
  }
  // 1. 找到函数体的起始 `{`：括号配平后遇到的第一个 `{`
  var paren = 0;
  var bodyStart = -1;
  for (var i = idx; i < source.length; i++) {
    final ch = source[i];
    if (ch == '(') {
      paren++;
    } else if (ch == ')') {
      paren--;
    } else if (ch == '{' && paren == 0) {
      bodyStart = i;
      break;
    } else if (ch == ';' && paren == 0) {
      break; // 声明（无实现体）
    }
  }
  if (bodyStart < 0) return source.substring(idx);
  // 2. 从函数体起始花括号开始配平
  var depth = 0;
  for (var i = bodyStart; i < source.length; i++) {
    final ch = source[i];
    if (ch == '{') {
      depth++;
    } else if (ch == '}') {
      depth--;
      if (depth == 0) return source.substring(idx, i + 1);
    }
  }
  return source.substring(idx);
}
