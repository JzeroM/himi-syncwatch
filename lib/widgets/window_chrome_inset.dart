import 'package:flutter/material.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/widgets/window_title_bar.dart';

/// 768：无边框窗口的内容下沉——页面内容让出自绘标题条区域（44px），
/// 顶栏/返回键不顶到窗口最上沿。
///
/// **796 红线**：只作用于「Windows + 自绘无边框（非房间）」——房间模式
/// 走系统标题栏（`frameless=false`），内容绝不下沉。
class WindowChromeInset extends StatelessWidget {
  const WindowChromeInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!WindowControls.isSupported) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: WindowControls.frameless,
      builder: (context, framelessOn, _) {
        // 781：**恒定子树**——始终 Padding，只有顶距随 frameless 变。
        //
        // 【真因】旧实现 `if (!framelessOn) return child;` 在翻转时换
        // 子树根（Padding ⇄ 页面），Flutter 判定不可复用 → **整棵页面
        // State 被销毁重建**：进房 setFrameless(false) 翻转一次、退房再
        // 翻一次，每次翻转房间资源列表被二次 initState 读空
        // （pendingRoomEpisodesProvider 一次性消费）、房间关闭拦截被旧
        // State 的 dispose 拆掉（✕ 直接关掉两窗）、详情页选集/滚动全丢。
        return Padding(
          padding: EdgeInsets.only(
              top: framelessOn ? WindowTitleBar.defaultHeight : 0),
          child: child,
        );
      },
    );
  }
}
