import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 692：Windows 自动下一集（对齐安卓/鸿蒙）+ 跳过胶囊样式。
///
/// ## 自动下一集此前完全无效的根因
///
/// 项目开了 `keep-open=yes`（与安卓/鸿蒙一致，播完停在最后一帧）——
/// **该选项会让 mpv 不发送 `MPV_EVENT_END_FILE`**，所以我 691 加的
/// `playbackEnded` 链路是死的。
///
/// ## 安卓/鸿蒙的实际做法（已核实）
///
/// | 平台 | keep-open | 播完判定 |
/// |---|---|---|
/// | 鸿蒙 | `yes` | 观察 `eof-reached` 属性 |
/// | 安卓 | `yes`（media_kit 默认） | `player.stream.completed` → `eof-reached` |
///
/// 两者都**保留最后一帧**，靠 `eof-reached` 触发切集——切集瞬间画面
/// 自然换掉，用户看不到「停在最后一帧」。
///
/// ## 修复
///
/// - Qt：观察 `eof-reached` 属性（去重），不再依赖 `END_FILE`
/// - Dart（699 起）：防抖 + seek 冷却延后采信 + EofRecoveryPolicy
///   真假 EOF 分流（假 EOF 自动重载恢复，「卡住不动」根治）
/// - 胶囊：圆角矩形（`radius: 8`）+ 底栏内底部（`bottomMargin: 8`）
void main() {
  String read(String p) => File(p).readAsStringSync();

  late String mpvCpp;
  late String mpvH;
  late String overlayQml;
  late String playerScreen;

  setUpAll(() {
    const dir = 'native/windows_qt_player/src';
    mpvCpp = read('$dir/mpv_window.cpp');
    mpvH = read('$dir/mpv_window.h');
    overlayQml = read('$dir/qml/Overlay.qml');
    playerScreen = read('lib/screens/player/player_screen.dart');
  });

  String codeOnly(String s) => s
      .split('\n')
      .where((l) {
        final t = l.trimLeft();
        return !t.startsWith('//') && !t.startsWith('*');
      })
      .join('\n');

  String extract(String src, String signature) {
    final start = src.indexOf(signature);
    expect(start, greaterThanOrEqualTo(0), reason: '未找到 $signature');
    var i = start;
    while (i < src.length && src[i] != '(') {
      i++;
    }
    var paren = 0;
    for (; i < src.length; i++) {
      if (src[i] == '(') paren++;
      if (src[i] == ')') {
        paren--;
        if (paren == 0) {
          i++;
          break;
        }
      }
    }
    while (i < src.length && src[i] != '{') {
      i++;
    }
    var depth = 0;
    for (; i < src.length; i++) {
      if (src[i] == '{') depth++;
      if (src[i] == '}') {
        depth--;
        if (depth == 0) return src.substring(start, i + 1);
      }
    }
    return src.substring(start);
  }

  // ═══════════════════════════════════════════════════════════════
  // A. Qt 侧：eof-reached 属性驱动
  // ═══════════════════════════════════════════════════════════════

  group('A Qt 播完判定', () {
    test('A1 观察 eof-reached 属性', () {
      expect(mpvCpp,
          contains('mpv_observe_property(mpv_, 0, "eof-reached", MPV_FORMAT_FLAG)'));
    });

    test('A2 属性变化时去重并 emit playbackEnded', () {
      // 定位 PROPERTY_CHANGE 分支里的那处（不是 observe_property）
      final start = mpvCpp.indexOf('QLatin1String("eof-reached") &&');
      expect(start, greaterThan(0));
      final block =
          mpvCpp.substring(start, (start + 900).clamp(0, mpvCpp.length));
      // 剔除注释后判定（注释里提到 emit 是说明为什么改）
      expect(codeOnly(block), contains('emit playbackEnded()'));
      // 去重：同值不重复通知
      expect(block, contains('if (reached != eofReached_)'));
    });

    test('A3 eofReached_ 成员存在', () {
      expect(mpvH, contains('bool eofReached_ = false'));
    });

    test('A4 load/stop 时重置 eofReached_（防跨集污染）', () {
      final loadBody = extract(mpvCpp, 'void MpvWindow::load(');
      expect(loadBody, contains('eofReached_ = false'));
      final stopBody = extract(mpvCpp, 'void MpvWindow::stopPlayback()');
      expect(stopBody, contains('eofReached_ = false'));
    });

    test('A5 END_FILE 不再 emit（keep-open 下非自然播完）', () {
      final start = mpvCpp.indexOf('case MPV_EVENT_END_FILE:');
      expect(start, greaterThan(0));
      final block = mpvCpp.substring(start, start + 700);
      // 保留错误日志，但不再 emit playbackEnded
      expect(codeOnly(block), isNot(contains('emit playbackEnded()')));
      expect(block, contains('MPV_END_FILE_REASON_ERROR'));
    });

    test('A6 keep-open 仍为 yes（与安卓/鸿蒙一致，保留最后一帧）', () {
      expect(mpvCpp, contains('mpv_set_option_string(mpv_, "keep-open", "yes")'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // B. Dart 侧：699 起走 EofRecoveryPolicy（真播完/假 EOF 分流）
  //
  // 【契约变更（699）】旧「双守卫」（时长未知忽略 + seek 冷却忽略）防住了
  // seek 误切集，但把**假 EOF（流中断）也吞了** → 画面永久定格（真机日志
  // 16:37:44 现场，「视频卡住不动，重新播放才可以」）。现改为：
  // 防抖 + seek 冷却**延后采信** + 真假 EOF 分流 + 自动重载恢复。
  // ═══════════════════════════════════════════════════════════════

  group('B Dart EOF 分流与恢复', () {
    test('B1 防抖后采信：位置仍在推进 = 假尖峰忽略', () {
      final body = extract(playerScreen, 'void _handleEngineEof(');
      expect(body, contains('_eofEdgePosMs'));
      // 边沿入口负责置基准并武装防抖
      final edge = extract(playerScreen, 'void _onEngineEofEdge(');
      expect(edge, contains('_eofEdgePosMs = _reportPosition'));
      expect(edge, contains('_eofDebounceTimer = Timer('));
    });

    test('B2 seek 冷却期不丢事件：延后再采信（防真 eof 被吞）', () {
      final body = extract(playerScreen, 'void _handleEngineEof(');
      expect(body, contains('autoNextSeekCooldown'));
      expect(body, contains('_lastSeekCompletedAt'));
      // 冷却期分支必须重排防抖定时器（而不是 return 丢弃）
      expect(body, contains('_eofDebounceTimer = Timer('));
    });

    test('B3 Qt 入口只做转发（不再按「时长未知」吞 eof）', () {
      final body = extract(playerScreen, 'void _handleQtPlaybackEnded()');
      expect(body, contains('_onEngineEofEdge('));
      final code = codeOnly(body);
      expect(code, isNot(contains('时长未知')));
    });

    test('B4 分流后走 EofRecoveryPolicy（三态全覆盖）', () {
      final body = extract(playerScreen, 'void _handleEngineEof(');
      expect(body, contains('_eofPolicy.onEof('));
      expect(body, contains('EofAction.finish'));
      expect(body, contains('EofAction.recover'));
      expect(body, contains('EofAction.interrupt'));
    });

    test('B5 真播完仍调 _handleEpisodeFinished（自动下一集不变）', () {
      final body = extract(playerScreen, 'void _handleEngineEof(');
      expect(body, contains('_handleEpisodeFinished('));
      expect(body, contains('completedAtMs:'));
    });

    test('B6 假 EOF 走同线路自动重载（复用退避调度）', () {
      final body = extract(playerScreen, 'void _handleEngineEof(');
      expect(body, contains('_maybeStreamReload('));
    });

    test('B7 与安卓 MpvPlayerAdapter 一致：适配器层不吞 eof', () {
      final adapter = read('lib/services/player/mpv_player_adapter.dart');
      final body = extract(adapter, 'void _handleEofReached(');
      final code = codeOnly(body);
      // 旧守卫（时长未知 / seek 冷却）不得留在适配器层——否则假 EOF
      // 永远到不了上层的恢复策略（真机回归根因）。
      expect(code, isNot(contains('_durationMs <= 0')));
      expect(code, isNot(contains('_lastSeekCommandAt')));
      expect(code, contains('_setStatus(_mediaStatus | AdapterMediaStatus.end)'));
    });

    test('B8 防抖后按 eofActive 复核（seek 瞬态假 eof 不误触发重载）', () {
      final body = extract(playerScreen, 'void _handleEngineEof(');
      expect(body, contains('eofActive'));
      // Qt 播放帧必须携带 eof 活跃位（否则 Qt 侧无从复核）
      final cpp = read('native/windows_qt_player/src/main.cpp');
      expect(cpp, contains('QStringLiteral("eof"), mpv.eofReached()'));
      // 两个适配器都实现 eofActive
      final mpv = read('lib/services/player/mpv_player_adapter.dart');
      expect(mpv, contains('bool get eofActive => _eofReached'));
      final qt = read('lib/services/player/qt_player_adapter.dart');
      expect(qt, contains('bool get eofActive => _eofReached'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // C. 跳过胶囊样式
  // ═══════════════════════════════════════════════════════════════

  group('C 胶囊样式与位置', () {
    test('C1 两个独立胶囊（片头贴左、片尾贴右）', () {
      expect(overlayQml, contains('id: skipIntroCapsule'));
      expect(overlayQml, contains('id: skipOutroCapsule'));
      expect(overlayQml, contains('"跳过片头"'));
      expect(overlayQml, contains('"跳过片尾"'));
    });

    test('C2 圆角矩形（radius 8，不是椭圆 16/17）', () {
      for (final id in ['skipIntroCapsule', 'skipOutroCapsule']) {
        final start = overlayQml.indexOf('id: $id');
        expect(start, greaterThan(0));
        // 697：片头胶囊注释变长，窗口放宽到 1200 才覆盖到 radius。
        final block = overlayQml.substring(
            start, (start + 1200).clamp(0, overlayQml.length));
        expect(block, contains('radius: 8'));
        expect(block, isNot(contains('radius: 16')));
        expect(block, isNot(contains('radius: 17')));
      }
    });

    test('C3 左右纵轴中心（N78，不再贴底栏）', () {
      expect(overlayQml, contains('y: (parent.height - height) / 2'));
      expect(overlayQml,
          isNot(contains('y: parent.height - Theme.bottomBarHeight - height - 8')));
    });

    test('C4 片头左侧、片尾右侧（N78，不再依赖 Logo/进度条）', () {
      expect(overlayQml, contains('x: Theme.barPadH'));
      expect(overlayQml, contains('x: parent.width - Theme.barPadH - width'));
      expect(overlayQml, isNot(contains('episodeLogo.x + episodeLogo.width + 16')));
    });

    test('C5 不受 controlsVisible 控制（独立倒计时）', () {
      for (final id in ['skipIntroCapsule', 'skipOutroCapsule']) {
        final start = overlayQml.indexOf('id: $id');
        final block =
            overlayQml.substring(start, (start + 700).clamp(0, overlayQml.length));
        expect(block, isNot(contains('controlsVisible')));
        expect(block, contains('playerState.skipPrompt'));
      }
    });

    test('C6 BottomBar 暴露 seekSliderRef（供精确定位时用）', () {
      final bottomBar =
          read('native/windows_qt_player/src/qml/BottomBar.qml');
      expect(bottomBar, contains('readonly property Item seekSliderRef'));
      expect(bottomBar, contains('id: seekSlider'));
    });

    test('C8 胶囊只依赖 skipPrompt（不再依赖坐标绑定）', () {
      // 695：坐标绑定曾是「永不显示」的根因——现在 visible 只绑 skipPrompt。
      for (final id in ['skipIntroCapsule', 'skipOutroCapsule']) {
        final idx = overlayQml.indexOf('id: $id');
        final block = overlayQml.substring(
            idx, (idx + 400).clamp(0, overlayQml.length));
        expect(block, contains('visible: playerState.skipPrompt'));
        expect(block, isNot(contains('sliderRect.width > 0')));
      }
    });

    test('C7 点击回传 skipSegment（观众门控）', () {
      expect(overlayQml, contains('"type": "skipSegment"'));
      expect(overlayQml, contains('playerState.canControl'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // D. 693：skipPrompt 必须置 dirty（否则 QML 绑定永不刷新）
  // ═══════════════════════════════════════════════════════════════

  group('D skipPrompt 信号发射', () {
    test('D1 skipPrompt 走 assign 置 dirty', () {
      final src = read('native/windows_qt_player/src/player_state.cpp');
      // 【真机根因】裸赋值 `skipPrompt_ = sp` 不置 dirty →
      // `if (dirty) emit changed()` 不发射 → QML 的
      // `playerState.skipPrompt` 绑定永不重新求值 → 胶囊不显示。
      expect(src, contains('dirty |= assign(skipPrompt_, sp)'));
    });

    test('D2 不得有裸赋值 skipPrompt_ = sp', () {
      final src = read('native/windows_qt_player/src/player_state.cpp');
      // 剔除注释后判定
      final code = src
          .split('\n')
          .where((l) {
            final t = l.trimLeft();
            return !t.startsWith('//') && !t.startsWith('*');
          })
          .join('\n');
      expect(code, isNot(contains('skipPrompt_ = sp')));
    });

    test('D3 applyJson 末尾按 dirty 发射 changed', () {
      final src = read('native/windows_qt_player/src/player_state.cpp');
      final idx = src.indexOf('dirty |= assign(skipPrompt_, sp)');
      expect(idx, greaterThan(0));
      final after = src.substring(idx, idx + 500);
      // P1：dirty 时先同步弹幕时钟再发信号。
      // 696：定向 emit（posDirty→positionTick / mediaDirty→mediaInfoChanged /
      // dirty→changed）；skipPrompt 属 dirty 组，changed 仍照发。
      expect(after, contains('if (dirty) emit changed();'));
    });

    test('D4 QML 绑定依赖 skipPrompt 属性通知', () {
      final stateH = read('native/windows_qt_player/src/player_state.h');
      expect(stateH, contains('Q_PROPERTY(QString skipPrompt READ skipPrompt NOTIFY changed)'));
      // 胶囊 visible 直接绑该属性
      expect(overlayQml, contains('playerState.skipPrompt === "intro"'));
      expect(overlayQml, contains('playerState.skipPrompt === "outro"'));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // E. 694：第四道门禁 _videoFrameReady（Qt 接管时恒 false）
  // ═══════════════════════════════════════════════════════════════

  group('E 画面就绪门禁', () {
    test('E1 Qt 接管时 _videoFrameReady 读 Qt 的 hasMedia', () {
      // 【真机根因】旧实现读 `_player.firstFrameReady`——Windows Qt 接管
      // 时 `_player` 是空闲引擎，`firstFramePending` 恒 true →
      // `firstFrameReady` 恒 false → `_evaluateSkipPrompt` 在这里 return。
      final start = playerScreen.indexOf('bool get _videoFrameReady');
      expect(start, greaterThan(0));
      final block = playerScreen.substring(start, start + 900);
      expect(block, contains('MpvSessionPlatform.activeQtAdapter'));
      expect(block, contains('qt.hasMedia'));
      expect(block, contains('TargetPlatform.windows'));
    });

    test('E2 非 Windows 仍用 firstFrameReady（行为不变）', () {
      final start = playerScreen.indexOf('bool get _videoFrameReady');
      final block = playerScreen.substring(start, start + 900);
      expect(block, contains('player is MpvPlayerAdapter ? player.firstFrameReady'));
    });

    test('E3 _evaluateSkipPrompt 仍保留该门禁', () {
      final start = playerScreen.indexOf('void _evaluateSkipPrompt(');
      final block = playerScreen.substring(start, start + 1500);
      // 694：门禁保留，但加了诊断日志（`_logSkipGate`）
      expect(block, contains('if (!_videoFrameReady)'));
      expect(block, contains("_logSkipGate('frame not ready'"));
    });
  });
}
