import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 713（R3）：启动着色器编译轻量档守卫——progressive_blur 的 kMaxTaps 是
/// 全包最大的 FXC 展开块（每迭代 2 次 texture() 内联），128 时真机冷启动
/// 首帧光栅化编译拖了 ~13s。此测试把 64 钉死：liquid_glass_widgets 重同步
/// 官方包时若把补丁冲掉，测试直接红。
void main() {
  test('progressive_blur.frag 保持 kMaxTaps=64 轻量档（[PATCH himi 713]）', () {
    final file = File(
        'third_party/liquid_glass_widgets/shaders/progressive_blur.frag');
    expect(file.existsSync(), isTrue, reason: 'vendored 包缺失？');
    final src = file.readAsStringSync();
    expect(src, contains('const int kMaxTaps = 64;'),
        reason: '轻量档补丁丢失——重同步后需重打 [PATCH himi 713]');
    expect(src, isNot(contains('const int kMaxTaps = 128;')));
    // 补丁注释必须在（供重同步者发现）。
    expect(src, contains('[PATCH himi 713]'));
  });

  test('glass_text_magnifier 保持 [PATCH himi 766]（鸿蒙枚举兼容）', () {
    // flutter_ohos 的 TargetPlatform 枚举含 ohos——穷举 switch 编译失败。
    final file = File(
        'third_party/liquid_glass_widgets/lib/widgets/overlays/glass_text_magnifier.dart');
    expect(file.existsSync(), isTrue, reason: 'vendored 包缺失？');
    final src = file.readAsStringSync();
    expect(src, contains('[PATCH himi 766]'),
        reason: '鸿蒙枚举兼容补丁丢失——重同步后需重打');
    expect(src, isNot(contains('switch (defaultTargetPlatform)')),
        reason: '不得回退穷举 switch（鸿蒙 SDK 下 exhaustive 编译失败）');
  });
}
