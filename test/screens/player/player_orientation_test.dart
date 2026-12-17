import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/screens/player/player_orientation.dart';
import 'package:himi_syncwatch/screens/player/player_platform.dart';

/// 横屏方向请求必须是**单方向**列表。
///
/// 引擎 PlatformChannel.decodeOrientations 把 [landscapeLeft,
/// landscapeRight] 双方向解码为 SCREEN_ORIENTATION_USER_LANDSCAPE
/// （尊重系统旋转锁 → 系统关转屏时无法 180° 翻转）；单方向解码为
/// 固定 LANDSCAPE / REVERSE_LANDSCAPE，锁转屏下也强制旋转。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> calls;

  setUp(() {
    calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
  });

  List<Object?> orientationArgs() => calls
      .where((c) => c.method == 'SystemChrome.setPreferredOrientations')
      .map((c) => c.arguments as List<Object?>)
      .toList();

  test('向左横屏：单方向 DeviceOrientation.landscapeLeft', () async {
    await requestPlayerLandscape(PlayerLandscapeSide.left);
    expect(orientationArgs(), [
      ['DeviceOrientation.landscapeLeft'],
    ]);
  });

  test('向右横屏（180° 翻转目标）：单方向 DeviceOrientation.landscapeRight', () async {
    await requestPlayerLandscape(PlayerLandscapeSide.right);
    expect(orientationArgs(), [
      ['DeviceOrientation.landscapeRight'],
    ]);
  });

  test('连续翻转：每次都是单方向列表，绝不出现双方向（USER_LANDSCAPE）', () async {
    await requestPlayerLandscape(PlayerLandscapeSide.left);
    await requestPlayerLandscape(PlayerLandscapeSide.right);
    await requestPlayerLandscape(PlayerLandscapeSide.left);
    final args = orientationArgs();
    expect(args, hasLength(3));
    for (final a in args) {
      expect(a, hasLength(1), reason: '双方向列表会被引擎解码为 USER_LANDSCAPE，系统关转屏失效');
    }
  });

  group('809 退出回竖屏只作用于手机（TV 版退出被转竖的真机回归）', () {
    final originalPlatform = debugDefaultTargetPlatformOverride;
    final originalOhos = PlayerPlatform.debugIsOhosOverride;
    tearDown(() {
      debugDefaultTargetPlatformOverride = originalPlatform;
      PlayerPlatform.debugIsOhosOverride = originalOhos;
    });

    test('矩阵：手机形态且非 TV 才恢复竖屏', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(
        PlayerPlatform.shouldRestorePortraitAfterPlayer(tvMode: false), isTrue,
        reason: '安卓手机（765 场景）必须保留强制回竖屏');

      expect(
        PlayerPlatform.shouldRestorePortraitAfterPlayer(tvMode: true), isFalse,
        reason: 'TV 版退出被转竖（真机回归）——不得发竖屏请求');

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(
        PlayerPlatform.shouldRestorePortraitAfterPlayer(tvMode: false), isFalse,
        reason: '桌面无方向概念');

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(
        PlayerPlatform.shouldRestorePortraitAfterPlayer(tvMode: false), isTrue);

      PlayerPlatform.debugIsOhosOverride = true;
      expect(
        PlayerPlatform.shouldRestorePortraitAfterPlayer(tvMode: false), isTrue,
        reason: '鸿蒙手机保留 765 修复');
      expect(
        PlayerPlatform.shouldRestorePortraitAfterPlayer(tvMode: true), isFalse);
    });
  });

  group('dispose 调用处契约（809 门控）', () {
    test('restorePortraitAfterPlayer 必须经 shouldRestorePortraitAfterPlayer 门控', () {
      final src = File('lib/screens/player/player_screen.dart').readAsStringSync();
      final idx = src.indexOf('shouldRestorePortraitAfterPlayer(');
      expect(idx, greaterThan(0), reason: 'dispose 必须按形态门控');
      final seg = src.substring(idx - 400, idx + 400);
      expect(seg, contains('restorePortraitAfterPlayer()'),
          reason: '门控通过才恢复竖屏');
      // 门控失败（ref 失效）时回退旧行为 = 恢复竖屏
      expect(seg, contains('var restorePortrait = true'));
    });
  });

  group('PlayerOrientation.effectiveSide（iOS left/right 互换）', () {
    test('非 iOS：原样返回', () {
      expect(
        PlayerOrientation.effectiveSide(PlayerLandscapeSide.left, isIOS: false),
        PlayerLandscapeSide.left,
      );
      expect(
        PlayerOrientation.effectiveSide(PlayerLandscapeSide.right, isIOS: false),
        PlayerLandscapeSide.right,
      );
    });

    test('iOS：left/right 互换', () {
      expect(
        PlayerOrientation.effectiveSide(PlayerLandscapeSide.left, isIOS: true),
        PlayerLandscapeSide.right,
      );
      expect(
        PlayerOrientation.effectiveSide(PlayerLandscapeSide.right, isIOS: true),
        PlayerLandscapeSide.left,
      );
    });
  });

  group('765 退出播放器强制回竖屏', () {
    test('restorePortraitAfterPlayer：单方向 portraitUp（宽容列表 = 停横屏真因）',
        () async {
      await restorePortraitAfterPlayer();
      expect(orientationArgs(), [
        ['DeviceOrientation.portraitUp'],
      ]);
      expect(
          orientationArgs().last,
          isNot(contains('DeviceOrientation.landscapeLeft')),
          reason: '不得回宽容三方向列表——Android USER 系锁转屏停横屏、'
              'iOS 近全向 mask 停横屏');
    });
  });
}
