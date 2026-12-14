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
        if (!framelessOn) return child;
        return Padding(
          padding: const EdgeInsets.only(top: WindowTitleBar.defaultHeight),
          child: child,
        );
      },
    );
  }
}
