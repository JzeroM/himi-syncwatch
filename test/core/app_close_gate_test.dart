import 'package:flutter_test/flutter_test.dart';
import 'package:himi_syncwatch/core/app_close_gate.dart';

/// 713（H1）：关闭门闩语义——seal 幂等、reset 只归测试用。
void main() {
  tearDown(AppCloseGate.resetForTest);

  test('初始未落闩；seal 后恒真；seal 幂等', () {
    expect(AppCloseGate.isSealed, isFalse);
    AppCloseGate.seal();
    expect(AppCloseGate.isSealed, isTrue);
    AppCloseGate.seal();
    expect(AppCloseGate.isSealed, isTrue);
  });

  test('resetForTest 复位', () {
    AppCloseGate.seal();
    AppCloseGate.resetForTest();
    expect(AppCloseGate.isSealed, isFalse);
  });
}
