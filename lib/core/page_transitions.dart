/// 707：页面转场。
///
/// 鸿蒙 SDK 把 `CupertinoPageTransitionsBuilder` 放在 `material.dart`，
/// stock Flutter 把它放在 `cupertino.dart`——两个都 import，两套 SDK 才能
/// 各自解析到同一个类名（现已不用 Cupertino，但保留双导入兼容注释惯例）。
// ignore: unused_import, unnecessary_import
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/transitions/liquid_wipe_transition.dart';

/// 707：**全平台统一**——前进液态擦除 / 返回玻璃融化（CRT 仅播放器）。
///
/// | 版本 | 方案 | 弃用原因 |
/// |---|---|---|
/// | 687 | 触屏 Cupertino 横滑 / 桌面 FadeUpwards | — |
/// | 706 | 景深推移 | 双层同平面/同时缩放 → 晃感、重叠感 |
/// | **707** | 液态擦除 + 玻璃融化 | 单层动、进退方向语义清晰 |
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
    builders[platform] = const LiquidWipePageTransitionsBuilder();
  }
  return PageTransitionsTheme(builders: builders);
}
