import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 771：解码模式 / 显示调节「去玻璃胶囊」全播放器壳守卫（用户拍板：
/// 除 Windows Qt 外全部，**包括安卓原生 Kotlin 与鸿蒙 ArkTS 壳**）。
///
/// 播放内核胶囊**保留**玻璃（用户只点名两个控件）。
void main() {
  final kotlin = File(
          'android/app/src/main/kotlin/com/himi/syncwatch/nativeplayer/NativePlayerScreenView.kt')
      .readAsStringSync();
  final arkts = File(
          'plugins/himi_mpv_ohos/ohos/src/main/ets/components/native/HimiNativePlayerView.ets')
      .readAsStringSync();
  final topBar =
      File('lib/screens/player/widgets/player_top_bar.dart').readAsStringSync();
  final screen =
      File('lib/screens/player/player_screen.dart').readAsStringSync();

  group('771 安卓原生 Kotlin（NativePlayerScreenView）', () {
    test('解码/显示调节芯片无玻璃胶囊，内核保留', () {
      expect(kotlin, isNot(contains('decodeChip.background = chipBackground')),
          reason: '解码芯片不得再上胶囊');
      expect(
          kotlin,
          isNot(contains(
              'subtitleStyleChip.background = chipBackground')),
          reason: '显示调节芯片不得再上胶囊');
      expect(kotlin, isNot(contains('chip.background = chipBackground')),
          reason: 'configureIconChip（字幕样式）不得再上胶囊');
      expect(kotlin, contains('kernelChip.background = chipBackground'),
          reason: '内核胶囊保留玻璃（用户只点名两个控件）');
    });

    test('打开态以文字/图标变色表达（同内核文字变色语言）', () {
      expect(
          kotlin,
          contains(
              'subtitleStyleChip.setTextColor(if (panel == PANEL_DISPLAY)'));
      expect(
          kotlin, contains('decodeChip.setTextColor(if (panel == PANEL_DECODE)'));
    });
  });

  group('771 鸿蒙 ArkTS（HimiNativePlayerView）', () {
    test('解码 Chip plain 化 / 顶栏显示调节 IconChip glass=false', () {
      expect(arkts, contains("this.Chip('', this.decodeModeLabel(), 0, true,"),
          reason: '解码芯片 plain（无玻璃胶囊）');
      expect(
          arkts,
          contains(
              "this.IconChip(this.subtitleStyleGlyph(), 18, 6, false,"),
          reason: '顶栏显示调节裸图标（无玻璃胶囊）');
    });

    test('772：鸿蒙播放内核控件已去除（对齐安卓原生单引擎隐藏）', () {
      expect(arkts, isNot(contains("'kernel'")),
          reason: '内核芯片入口不得存在（用户拍板去掉，和安卓原生一样）');
      expect(arkts, isNot(contains('NativePlayerPanelType.kernel')),
          reason: '内核面板入口连带移除');
    });
  });

  group('771 Flutter 两壳（顶栏 + TV 底栏）', () {
    test('顶栏玻璃胶囊仅剩内核一处', () {
      // 定义 1 + 内核调用 1 = 2。
      expect(RegExp(r'_decodeChipDecoration\(').allMatches(topBar).length, 2);
    });

    test('TV 底栏解码芯片无装饰（去胶囊）', () {
      final i = screen.indexOf("ValueKey('playerDecodeButton')");
      expect(i, greaterThan(0), reason: '缺 TV 底栏解码芯片');
      final j = screen.indexOf("ValueKey('playerKernelTextChip')", i);
      expect(j, greaterThan(i), reason: '缺内核文字芯片（解码区块右界）');
      final seg = screen.substring(i, j);
      expect(seg, isNot(contains('decoration:')),
          reason: 'TV 底栏解码芯片 771 去胶囊');
    });
  });
}
