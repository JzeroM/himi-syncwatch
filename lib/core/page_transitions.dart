// 鸿蒙 SDK 把 `CupertinoPageTransitionsBuilder` 放在 `material.dart`，
// stock Flutter 把它放在 `cupertino.dart`——两个都 import，两套 SDK 才能
// 各自解析到同一个类名。
//
// 两套 SDK 会各报一个不同的「冗余导入」提示（stock 说 cupertino 没被用到，
// 鸿蒙说 material 已包含），都属于跨 SDK 兼容的必然产物，一并忽略。
// ignore: unused_import, unnecessary_import
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/transitions/depth_push_transition.dart';

/// 706：页面转场——**全平台统一景深推移**（[DepthPushPageTransitionsBuilder]）。
///
/// ## 分档历史
///
/// | 版本 | 方案 | 弃用原因 |
/// |---|---|---|
/// | 687 | 触屏 Cupertino 横滑 / 桌面 FadeUpwards | — |
/// | **706** | 全平台景深推移 | 横滑是「双层同平面反向位移」→ 新旧页重叠感（真机反馈） |
///
/// 景深推移：新页 `0.94→1.0` 浮到前景、旧页 `1.0→1.06` 推远压暗且**不位移**
/// ——两层只在 Z 轴分层，没有平面重叠。详见
/// `lib/core/transitions/depth_push_transition.dart`。
///
/// ## 为什么必须运行时构建（697 修复点，勿回退）
///
/// 项目用两套 SDK 构建：鸿蒙用 `flutter_ohos`（`TargetPlatform` 有 `ohos`），
/// 其它平台用 stock Flutter（枚举里**没有** `ohos`）。写常量 map 里的
/// `TargetPlatform.ohos` 会让 stock SDK 编译失败，故按
/// `TargetPlatform.values` 运行时遍历构建。
PageTransitionsTheme buildHimiPageTransitions() {
  final builders = <TargetPlatform, PageTransitionsBuilder>{};
  for (final platform in TargetPlatform.values) {
    builders[platform] = const DepthPushPageTransitionsBuilder();
  }
  return PageTransitionsTheme(builders: builders);
}
