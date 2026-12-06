import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// 703e B2：玻璃主题固定默认（拍板「固定现默认参数」）——调参滑杆已移除，
/// 恒定 iOS 27 原厂校准（GlassThemeData.ios27()），滑杆改值不再影响。
void main() {
  test('玻璃主题恒定 iOS 27 原厂校准（固定默认，无调参入口）', () {
    const theme = GlassThemeData.ios27();
    expect(theme.style, GlassStyle.ios27);

    // 固定 = 两次取值恒等（无任何随设置变化的分支）。
    const again = GlassThemeData.ios27();
    expect(again.style, theme.style);
  });

  test('调参入口已移除：glass_tuning.dart 不复存在（源码守卫）', () {
    // 防回归：若有人重建调参滑杆体系，须显式更新本守卫与固定默认拍板。
    final file = File('lib/widgets/glass/glass_tuning.dart');
    expect(file.existsSync(), isFalse,
        reason: '玻璃参数已固定默认，调参体系（glass_tuning）应保持删除');
  });
}
