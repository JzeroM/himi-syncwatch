import 'package:flutter/material.dart';
import 'package:himi_syncwatch/services/window_controls.dart';
import 'package:himi_syncwatch/widgets/window_title_bar.dart';

/// 768：无边框窗口的内容下沉——页面内容让出自绘标题条区域（44px），
/// 顶栏/返回键不顶到窗口最上沿。
///
/// 【为什么不在 app 根全局下沉】767 曾用 `Padding(top: 44)` 包整棵
/// shell——shell 的 ⌐ 形玻璃与手势层跟着被拖低 44px（玻璃柱不贴顶、
/// 手势层压住页面顶部控件吞点击）。下沉必须**只作用于页面内容**：
/// shell 在自己内容区下沉，顶级 push 路由（无 shell）由本组件下沉。
///
/// 仅 Windows（[WindowControls.isSupported]）生效，其余平台零变化。
class WindowChromeInset extends StatelessWidget {
  const WindowChromeInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!WindowControls.isSupported) return child;
    // 779：房间模式（frameless=false）走系统标题栏 → 内容不下沉。
    return ValueListenableBuilder<bool>(
      valueListenable: WindowControls.frameless,
      builder: (context, on, _) {
        if (!on) return child;
        return Padding(
          padding: const EdgeInsets.only(top: WindowTitleBar.defaultHeight),
          child: child,
        );
      },
    );
  }
}
