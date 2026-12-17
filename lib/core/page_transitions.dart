// 鸿蒙 SDK 把 `CupertinoPageTransitionsBuilder` 放在 `material.dart`，
// stock Flutter 把它放在 `cupertino.dart`——两个都 import，两套 SDK 才能
// 各自解析到同一个类名。
//
// 两套 SDK 会各报一个不同的「冗余导入」提示（stock 说 cupertino 没被用到，
// 鸿蒙说 material 已包含），都属于跨 SDK 兼容的必然产物，一并忽略。
// ignore: unused_import, unnecessary_import
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:himi_syncwatch/core/transitions/cover_slide_transition.dart';

/// 807：页面转场——**纯覆盖滑入**（[CoverSlidePageTransitionsBuilder]，
/// 常规页基座；新页不透明滑入盖住旧页，旧页零位移零淡出 → 不会两页叠加）；
/// 海报卡→详情走 **缩放铺满 + 渐隐揭示**（[CardExpandTransition] 路由级
/// 容器变换，见 `core/transitions/card_expand_transition.dart`）。
///
/// ## 分档历史
///
/// | 版本 | 方案 | 弃用原因 |
/// |---|---|---|
/// | 687 | 触屏 Cupertino 横滑 / 桌面 FadeUpwards | — |
/// | 706 | 全平台景深推移 | 横滑是「双层同平面反向位移」→ 新旧页重叠感（真机反馈） |
/// | 762 | 右向帘幕展开（+ M1 卡片展开） | 纯遮罩擦除、无方向纵深，用户反馈「转场不好看」 |
/// | 803 | iOS 式滑动推入（旧页 1/3 视差） | 用户反馈「两页内容叠在一起 / 不好看」 |
/// | **807** | 纯覆盖滑入 + 卡片放大揭示 | — |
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
    builders[platform] = const CoverSlidePageTransitionsBuilder();
  }
  return PageTransitionsTheme(builders: builders);
}
