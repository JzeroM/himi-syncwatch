import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 727a：首页标题胶囊下拉的勾选图标跟主题色（原写死绿色）。
/// 用源码守卫：不得再出现 `Colors.green`，且两处勾选图标用 `accent`。
void main() {
  test('server_title_dropdown 勾选图标使用主题色 accent，无写死绿色', () {
    final src =
        File('lib/widgets/server_title_dropdown.dart').readAsStringSync();
    expect(src.contains('Colors.green'), isFalse,
        reason: '勾选图标颜色必须跟主题色，不能再写死 Colors.green');
    expect(src.contains('color: active ? accent'), isTrue,
        reason: 'TMDB 行勾选图标应使用 accent');
    expect(src.contains('Icon(Icons.check_circle, size: 18, color: accent)'),
        isTrue,
        reason: '服务器行勾选图标应使用 accent');
  });
}
