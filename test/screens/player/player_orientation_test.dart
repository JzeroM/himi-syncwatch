import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/screens/player/player_orientation.dart';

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
