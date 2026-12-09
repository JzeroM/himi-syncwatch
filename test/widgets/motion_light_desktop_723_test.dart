import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/widgets/glass/motion_light_driver.dart';

/// 723 W3：桌面端关闭滚动光角（消除 Windows 首滚黑闪的全局副作用）。
void main() {
  tearDown(() => MotionLightDriver.motionEnabledOverride = null);

  test('桌面三端 motionEnabled=false，手机/TV=true', () {
    MotionLightDriver.motionEnabledOverride = null;
    final isDesktop = defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux;
    // 测试运行在 linux（CI）→ 桌面 → false。
    expect(MotionLightDriver.motionEnabled, !isDesktop);
  });

  test('可注入覆盖', () {
    MotionLightDriver.motionEnabledOverride = () => true;
    expect(MotionLightDriver.motionEnabled, isTrue);
    MotionLightDriver.motionEnabledOverride = () => false;
    expect(MotionLightDriver.motionEnabled, isFalse);
  });

  testWidgets('桌面端（关闭）滚动不崩溃、不重建异常', (tester) async {
    MotionLightDriver.motionEnabledOverride = () => false;
    await tester.pumpWidget(MaterialApp(
      home: MotionLightDriver(
        child: ListView.builder(
          itemCount: 40,
          itemBuilder: (_, i) => SizedBox(height: 40, child: Text('$i')),
        ),
      ),
    ));
    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
