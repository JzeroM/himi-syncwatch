import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/screens/player/player_screen.dart';

/// 707：播放页加载指示器**单一来源**守卫。
///
/// 真机回归：起播瞬间「主遮罩（靛蓝 + 起播中…）」与「视频内容占位
/// （灰白 spinner，texture/size 未就绪）」同时成立 → 两个转圈叠加。
/// 修法：`_buildVideoArea` 顶部算一次 `showLoading`，内容层在它为真时
/// 不画自己的 spinner。
void main() {
  final src = File('lib/screens/player/player_screen.dart').readAsStringSync();

  test('_buildVideoArea 只算一次 showLoading（单一来源）', () {
    // 顶部声明（带 707 注释）。
    expect(src, contains('707：加载指示器**单一来源**'));
    expect(src, contains('final showLoading = PlayerScreen.shouldShowLoadingSpinner('),
        reason: '顶部算一次，供内容层与主遮罩共用');
  });

  test('主遮罩复用 showLoading（不再原地重算）', () {
    final maskIdx = src.indexOf('if (showLoading)\n            Center(');
    expect(maskIdx, greaterThan(0),
        reason: '主遮罩条件 = 顶部算出的 showLoading');
    // 主遮罩里不再出现完整的 shouldShowLoadingSpinner 调用块。
    final maskBlock = src.substring(maskIdx, maskIdx + 400);
    expect(maskBlock.contains('shouldShowLoadingSpinner('), isFalse,
        reason: '主遮罩不应再算第二遍');
  });

  test('内容层 spinner 在 showLoading 时让位', () {
    expect(src, contains('suppressSpinner: showLoading'),
        reason: 'SurfaceView 档让位');
    expect(src, contains('return showLoading\n                                            ? const SizedBox.shrink()'),
        reason: 'texture 未就绪档让位');
  });

  test('_buildSurfaceViewVideo 支持 suppressSpinner', () {
    expect(src, contains('Widget _buildSurfaceViewVideo({bool suppressSpinner = false})'));
  });

  test('语义守卫：shouldShowLoadingSpinner 仍是三端统一谓词', () {
    expect(PlayerScreen.shouldShowLoadingSpinner(
      durationMs: 0,
      positionMs: 0,
      playerReady: true,
      startedOnce: false,
      playing: false,
      buffering: false,
    ), isTrue, reason: '首帧未出 → 显示加载');
    expect(PlayerScreen.shouldShowLoadingSpinner(
      durationMs: 10000,
      positionMs: 3000,
      playerReady: true,
      startedOnce: true,
      playing: true,
      buffering: false,
    ), isFalse, reason: '正常播放 → 不显示');
  });
}