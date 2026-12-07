import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:himi_syncwatch/widgets/tintable_icon.dart';

/// 705：`find.byIcon` 的 PNG 版——按 Material **兜底图标**定位 [TintableIcon]。
///
/// 图标换装（Material Icon → 自绘 PNG）后 `find.byIcon(IconData)` 失效；
/// 每个 TintableIcon 都带 [TintableIcon.fallback]（= 原 Material 图标），
/// 据此定位等价于旧 finder 语义。
Finder findTintableIcon(IconData fallback) => find.byWidgetPredicate(
      (widget) => widget is TintableIcon && widget.fallback == fallback,
    );
